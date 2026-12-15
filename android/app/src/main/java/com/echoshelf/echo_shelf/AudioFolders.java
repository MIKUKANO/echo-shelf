package com.echoshelf.echo_shelf;

import android.app.Activity;
import android.content.ContentResolver;
import android.content.Intent;
import android.database.Cursor;
import android.net.Uri;
import android.os.Build;
import android.provider.DocumentsContract;
import android.provider.DocumentsContract.Document;
import android.webkit.MimeTypeMap;
import io.flutter.plugin.common.MethodCall;
import io.flutter.plugin.common.MethodChannel;
import java.io.*;
import java.util.Locale;
import java.util.UUID;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

final class AudioFolders implements MethodChannel.MethodCallHandler {
    private static final int PICK = 3732;
    private static final int ACCESS = Intent.FLAG_GRANT_READ_URI_PERMISSION |
            Intent.FLAG_GRANT_WRITE_URI_PERMISSION;
    private final Activity activity;
    private final ContentResolver resolver;
    private final ExecutorService worker = Executors.newSingleThreadExecutor();
    private MethodChannel.Result pending;

    AudioFolders(Activity activity) {
        this.activity = activity;
        resolver = activity.getContentResolver();
    }

    void close() {
        if (pending != null) pending.success(null);
        pending = null;
        worker.shutdown();
    }

    @Override public void onMethodCall(MethodCall call, MethodChannel.Result result) {
        if ("sdk".equals(call.method)) {
            result.success(Build.VERSION.SDK_INT);
        } else if ("pick".equals(call.method)) {
            if (pending != null) {
                result.error("busy", "正在选择目录", null);
                return;
            }
            pending = result;
            try {
                activity.startActivityForResult(new Intent(Intent.ACTION_OPEN_DOCUMENT_TREE)
                        .addFlags(ACCESS | Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION |
                                Intent.FLAG_GRANT_PREFIX_URI_PERMISSION), PICK);
            } catch (RuntimeException e) {
                pending = null;
                result.error("picker", "无法打开系统文件管理器", null);
            }
        } else {
            worker.execute(() -> {
                try {
                    Object value = run(call);
                    activity.runOnUiThread(() -> result.success(value));
                } catch (Exception e) {
                    boolean denied = e instanceof SecurityException;
                    activity.runOnUiThread(() -> result.error(denied ? "access" : "io",
                            denied ? "请重新授权缓存目录" : "无法读写所选目录，请检查空间或更换目录", null));
                }
            });
        }
    }

    void onResult(int request, int code, Intent data) {
        if (request != PICK || pending == null) return;
        MethodChannel.Result result = pending;
        pending = null;
        if (code != Activity.RESULT_OK || data == null || data.getData() == null) {
            result.success(null);
            return;
        }
        Uri tree = data.getData();
        try {
            int flags = data.getFlags() & ACCESS;
            if (flags != ACCESS) throw new SecurityException();
            resolver.takePersistableUriPermission(tree, flags);
            result.success(tree.toString());
        } catch (SecurityException e) {
            result.error("access", "请选择允许读写的文件夹", null);
        }
    }

    static InputStream open(ContentResolver resolver, String path) throws IOException {
        if (!path.startsWith("content://")) return new FileInputStream(path);
        InputStream stream = resolver.openInputStream(Uri.parse(path));
        if (stream == null) throw new FileNotFoundException();
        return stream;
    }

    private Object run(MethodCall call) throws Exception {
        String source = call.argument("source");
        if ("delete".equals(call.method)) {
            try {
                if (!DocumentsContract.deleteDocument(resolver, Uri.parse(source))) throw new IOException();
            } catch (FileNotFoundException ignored) { }
            return null;
        }
        if ("restore".equals(call.method)) {
            File file = new File((String) call.argument("target"));
            if (!file.createNewFile()) throw new IOException();
            try {
                copy(source, new FileOutputStream(file), (Number) call.argument("size"));
            } catch (Exception e) {
                file.delete();
                throw e;
            }
            return null;
        }
        Uri tree = Uri.parse((String) call.argument("tree"));
        Uri root = DocumentsContract.buildDocumentUriUsingTree(tree, DocumentsContract.getTreeDocumentId(tree));
        if ("check".equals(call.method)) {
            Uri probe = DocumentsContract.createDocument(resolver, root, "application/octet-stream",
                    "听屿写入检测-" + UUID.randomUUID() + ".tmp");
            if (probe == null) throw new IOException();
            try (OutputStream stream = resolver.openOutputStream(probe, "w")) {
                if (stream == null) throw new IOException();
                stream.write(0);
            } finally {
                DocumentsContract.deleteDocument(resolver, probe);
            }
            return null;
        }
        if (!"store".equals(call.method)) throw new IllegalArgumentException();
        String folder = call.argument("folder"), name = call.argument("name");
        if (!valid(folder) || !valid(name)) throw new IllegalArgumentException();
        Uri dir = childFolder(root, folder);
        String ext = name.substring(name.lastIndexOf('.') + 1).toLowerCase(Locale.ROOT);
        String mime = MimeTypeMap.getSingleton().getMimeTypeFromExtension(ext);
        Uri dest = DocumentsContract.createDocument(resolver, dir,
                mime == null ? "application/octet-stream" : mime, name);
        if (dest == null) throw new IOException();
        try {
            copy(source, resolver.openOutputStream(dest, "w"), (Number) call.argument("size"));
            return dest.toString();
        } catch (Exception e) {
            DocumentsContract.deleteDocument(resolver, dest);
            throw e;
        }
    }

    private void copy(String source, OutputStream output, Number size) throws IOException {
        if (output == null) throw new IOException();
        try (OutputStream out = output; InputStream in = open(resolver, source)) {
            byte[] buffer = new byte[65536];
            long bytes = 0;
            int count;
            while ((count = in.read(buffer)) != -1) {
                out.write(buffer, 0, count);
                bytes += count;
            }
            if (bytes == 0 || (size.longValue() > 0 && bytes != size.longValue())) throw new IOException();
        }
    }

    private Uri childFolder(Uri root, String name) throws IOException {
        Uri list = DocumentsContract.buildChildDocumentsUriUsingTree(root, DocumentsContract.getDocumentId(root));
        String[] columns = {Document.COLUMN_DOCUMENT_ID, Document.COLUMN_DISPLAY_NAME, Document.COLUMN_MIME_TYPE};
        try (Cursor cursor = resolver.query(list, columns, null, null, null)) {
            if (cursor == null) throw new IOException();
            while (cursor.moveToNext()) {
                if (name.equals(cursor.getString(1)) && Document.MIME_TYPE_DIR.equals(cursor.getString(2))) {
                    return DocumentsContract.buildDocumentUriUsingTree(root, cursor.getString(0));
                }
            }
        }
        Uri created = DocumentsContract.createDocument(resolver, root, Document.MIME_TYPE_DIR, name);
        if (created == null) throw new IOException();
        return created;
    }

    private static boolean valid(String name) {
        return name != null && !name.isEmpty() && !name.equals(".") && !name.equals("..")
                && !name.contains("/") && !name.contains("\\");
    }
}
