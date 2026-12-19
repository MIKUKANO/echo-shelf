package com.echoshelf.echo_shelf;

import android.content.Context;
import android.net.ConnectivityManager;
import android.net.Network;
import android.net.NetworkCapabilities;
import android.os.Build;
import android.os.Handler;
import android.os.Looper;
import androidx.annotation.NonNull;
import io.flutter.embedding.engine.plugins.FlutterPlugin;
import io.flutter.plugin.common.EventChannel;

/** Owned by the playback engine so activity recreation doesn't lose the listener. */
public final class DownloadNetwork implements FlutterPlugin, EventChannel.StreamHandler {
    private final Handler main = new Handler(Looper.getMainLooper());
    private ConnectivityManager manager;
    private ConnectivityManager.NetworkCallback callback;
    private EventChannel channel;

    @Override public void onAttachedToEngine(@NonNull FlutterPluginBinding binding) {
        manager = (ConnectivityManager) binding.getApplicationContext()
                .getSystemService(Context.CONNECTIVITY_SERVICE);
        channel = new EventChannel(binding.getBinaryMessenger(), "com.echoshelf.echo_shelf/network");
        channel.setStreamHandler(this);
    }

    @Override public void onListen(Object args, EventChannel.EventSink sink) {
        if (manager == null || Build.VERSION.SDK_INT < 24) {
            sink.endOfStream();
            return;
        }
        callback = new ConnectivityManager.NetworkCallback() {
            private void changed() {
                main.post(() -> {
                    if (callback == this) publish(sink);
                });
            }
            @Override public void onAvailable(@NonNull Network network) { changed(); }
            @Override public void onLost(@NonNull Network network) { changed(); }
            @Override public void onCapabilitiesChanged(@NonNull Network network,
                    @NonNull NetworkCapabilities caps) { changed(); }
        };
        try {
            manager.registerDefaultNetworkCallback(callback);
            publish(sink);
        } catch (RuntimeException unavailable) {
            onCancel(null);
            sink.endOfStream();
        }
    }

    private void publish(EventChannel.EventSink sink) {
        // Keep LAN sources usable even on Wi-Fi without public Internet.
        if (manager.getActiveNetwork() == null) sink.success("offline");
        else sink.success(manager.isActiveNetworkMetered() ? "metered" : "online");
    }

    @Override public void onCancel(Object args) {
        ConnectivityManager.NetworkCallback old = callback;
        callback = null;
        if (old != null) {
            try { manager.unregisterNetworkCallback(old); }
            catch (RuntimeException ignored) { /* Already detached. */ }
        }
    }

    @Override public void onDetachedFromEngine(@NonNull FlutterPluginBinding binding) {
        onCancel(null);
        channel.setStreamHandler(null);
    }
}
