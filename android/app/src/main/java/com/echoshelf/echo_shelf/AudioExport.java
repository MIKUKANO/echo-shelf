package com.echoshelf.echo_shelf;

import android.app.Activity;
import android.content.ContentResolver;
import android.content.ContentValues;
import android.net.Uri;
import android.os.Environment;
import android.provider.MediaStore;
import android.webkit.MimeTypeMap;
import androidx.annotation.RequiresApi;
import io.flutter.plugin.common.MethodChannel;
import java.io.File;
import java.io.InputStream;
import java.io.IOException;
import java.io.OutputStream;
import java.util.Locale;

@RequiresApi(29)
final class AudioExport {
    private AudioExport() {}

    static void save(Activity activity, String path, String folder, String name,
                     MethodChannel.Result result) {
        new Thread(() -> {
            ContentResolver resolver = activity.getContentResolver();
            Uri item = null;
            try {
                if (!valid(folder) || !valid(name) || (!path.startsWith("content://") && !new File(path).isFile())) {
                    throw new IOException();
                }
                String relative = Environment.DIRECTORY_DOWNLOADS + "/听屿/" + folder;
                String ext = name.substring(name.lastIndexOf('.') + 1).toLowerCase(Locale.ROOT);
                String mime = MimeTypeMap.getSingleton().getMimeTypeFromExtension(ext);
                ContentValues values = new ContentValues();
                values.put(MediaStore.MediaColumns.DISPLAY_NAME, name);
                values.put(MediaStore.MediaColumns.MIME_TYPE,
                        mime == null ? "application/octet-stream" : mime);
                values.put(MediaStore.MediaColumns.RELATIVE_PATH, relative);
                values.put(MediaStore.MediaColumns.IS_PENDING, 1);
                item = resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values);
                if (item == null) throw new IOException();
                try (InputStream in = AudioFolders.open(resolver, path);
                     OutputStream out = resolver.openOutputStream(item, "w")) {
                    if (out == null) throw new IOException();
                    byte[] buffer = new byte[65536];
                    int n;
                    while ((n = in.read(buffer)) != -1) out.write(buffer, 0, n);
                }
                values.clear();
                values.put(MediaStore.MediaColumns.IS_PENDING, 0);
                if (resolver.update(item, values, null, null) != 1) throw new IOException();
                activity.runOnUiThread(() -> result.success(relative));
            } catch (Exception e) {
                if (item != null) {
                    try { resolver.delete(item, null, null); } catch (RuntimeException ignored) {}
                }
                activity.runOnUiThread(() -> result.error("export", "导出失败，请检查文件与可用空间", null));
            }
        }, "audio-export").start();
    }

    private static boolean valid(String name) {
        return name != null && !name.isEmpty() && !name.equals(".") && !name.equals("..")
                && !name.contains("/") && !name.contains("\\");
    }
}
