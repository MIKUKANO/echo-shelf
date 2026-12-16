package com.echoshelf.echo_shelf;

import android.app.Activity;
import android.content.ContentResolver;
import android.content.ContentValues;
import android.content.Intent;
import android.database.Cursor;
import android.net.Uri;
import android.os.Build;
import android.os.Environment;
import android.provider.MediaStore;
import android.provider.DocumentsContract;
import android.provider.DocumentsContract.Document;
import android.webkit.MimeTypeMap;
import androidx.annotation.RequiresApi;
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
            Intent picker = new Intent(Intent.ACTION_OPEN_DOCUMENT_TREE)
                    .addFlags(ACCESS | Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION |
                            Intent.FLAG_GRANT_PREFIX_URI_PERMISSION);
            if (Build.VERSION.SDK_INT >= 26) {
                // The volume root and Download itself cannot be granted on recent Android.
                picker.putExtra(DocumentsContract.EXTRA_INITIAL_URI,
                        DocumentsContract.buildDocumentUri("com.android.externalstorage.documents",
                                "primary:Documents"));
            }
            try {
                activity.startActivityForResult(picker, PICK);
            } catch (RuntimeException e) {
                try {
                    activity.startActivityForResult(new Intent(Intent.ACTION_OPEN_DOCUMENT_TREE), PICK);
                } catch (RuntimeException ignored) {
                    pending = null;
                    result.error("picker", "无法打开系统文件管理器，请启用系统「文件」或选择其他存储位置", null);
                }
            }
        } else {
            worker.execute(() -> {
                try {
                    Object value = run(call);
                    activity.runOnUiThread(() -> result.success(value));
                } catch (Exception e) {
                    String tree = call.argument("tree");
                    boolean denied = e instanceof SecurityException &&
                            (tree == null || !hasWriteGrant(Uri.parse(tree)));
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
        if (code != Activity.RESULT_OK) {
            result.success(null);
            return;
        }
        if (data == null || data.getData() == null) {
            result.error("picker", "文件管理器未返回目录，请使用系统「文件」重新选择", null);
            return;
        }
        Uri tree = data.getData();
        try {
            if (!"content".equals(tree.getScheme()) || DocumentsContract.getTreeDocumentId(tree) == null) {
                throw new IllegalArgumentException();
            }
            int flags = data.getFlags() & ACCESS;
            if (flags == ACCESS) resolver.takePersistableUriPermission(tree, flags);
            if (!hasWriteGrant(tree)) throw new SecurityException();
            result.success(tree.toString());
        } catch (RuntimeException e) {
            result.error("access", "未获得持久读写权限，请新建子文件夹并点「使用此文件夹」和「允许」", null);
        }
    }

    private boolean hasWriteGrant(Uri tree) {
        for (android.content.UriPermission grant : resolver.getPersistedUriPermissions()) {
            if (tree.equals(grant.getUri()) && grant.isReadPermission() && grant.isWritePermission()) {
                return true;
            }
        }
        return false;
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
                if (Build.VERSION.SDK_INT >= 29 && source.startsWith(MediaStore.Downloads.EXTERNAL_CONTENT_URI + "/")) {
                    resolver.delete(Uri.parse(source), null, null);
                } else if (!DocumentsContract.deleteDocument(resolver, Uri.parse(source))) throw new IOException();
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
        if (Build.VERSION.SDK_INT >= 29 && MediaStore.Downloads.EXTERNAL_CONTENT_URI.equals(tree)) {
            return saveToDownloads(call, source);
        }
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
        String ext = name.substring(name.lastIndexOf('.') + 1).toLowerCase(Locale.ROOT);
        String mime = MimeTypeMap.getSingleton().getMimeTypeFromExtension(ext);
        if (mime == null) mime = "application/octet-stream";
        Number size = call.argument("size");
        try {
            Uri dir = childFolder(root, folder);
            return writeDocument(dir, name, mime, source, size);
        } catch (IOException | RuntimeException childError) {
            // Some providers allow direct files but reject listing, creating
            // or opening children of the selected directory. Keep the grant.
            if (!hasWriteGrant(tree)) throw new SecurityException(childError);
            String flatName = folder + " - " + name;
            if (flatName.getBytes(java.nio.charset.StandardCharsets.UTF_8).length > 240) {
                flatName = name;
            }
            return writeDocument(root, flatName, mime, source, size);
        }
    }

    private String writeDocument(Uri dir, String name, String mime, String source, Number size)
            throws IOException {
        Uri dest = DocumentsContract.createDocument(resolver, dir, mime, name);
        if (dest == null) throw new IOException();
        try {
            copy(source, resolver.openOutputStream(dest, "w"), size);
            return dest.toString();
        } catch (IOException | RuntimeException e) {
            try {
                DocumentsContract.deleteDocument(resolver, dest);
            } catch (IOException | RuntimeException cleanup) {
                e.addSuppressed(cleanup);
            }
            throw e;
        }
    }

    @RequiresApi(29)
    private String saveToDownloads(MethodCall call, String source) throws IOException {
        if ("check".equals(call.method)) return null;
        String folder = call.argument("folder"), name = call.argument("name");
        if (!"store".equals(call.method) || !valid(folder) || !valid(name)) throw new IOException();
        ContentValues values = new ContentValues();
        values.put(MediaStore.MediaColumns.DISPLAY_NAME, name);
        values.put(MediaStore.MediaColumns.RELATIVE_PATH,
                Environment.DIRECTORY_DOWNLOADS + "/听屿缓存/" + folder);
        String ext = name.substring(name.lastIndexOf('.') + 1).toLowerCase(Locale.ROOT);
        String mime = MimeTypeMap.getSingleton().getMimeTypeFromExtension(ext);
        values.put(MediaStore.MediaColumns.MIME_TYPE, mime == null ? "application/octet-stream" : mime);
        values.put(MediaStore.MediaColumns.IS_PENDING, 1);
        Uri item = resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values);
        if (item == null) throw new IOException();
        try {
            copy(source, resolver.openOutputStream(item, "w"), (Number) call.argument("size"));
            values.clear();
            values.put(MediaStore.MediaColumns.IS_PENDING, 0);
            if (resolver.update(item, values, null, null) != 1) throw new IOException();
            return item.toString();
        } catch (IOException | RuntimeException e) {
            resolver.delete(item, null, null);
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
