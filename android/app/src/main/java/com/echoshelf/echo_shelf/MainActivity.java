package com.echoshelf.echo_shelf;

import android.content.Intent;
import android.content.pm.PackageInfo;
import android.content.pm.PackageManager;
import android.content.pm.Signature;
import android.net.Uri;
import android.os.Build;
import android.provider.Settings;
import androidx.annotation.NonNull;
import androidx.core.content.FileProvider;
import com.ryanheise.audioservice.AudioServiceActivity;
import io.flutter.embedding.engine.FlutterEngine;
import io.flutter.plugin.common.MethodChannel;
import java.io.File;
import java.util.Arrays;

public class MainActivity extends AudioServiceActivity {
    private static final int INSTALL_PERMISSION = 3731;
    private MethodChannel updates;
    private MethodChannel exports;
    private MethodChannel folders;
    private MethodChannel login;
    private AudioFolders audioFolders;
    private MethodChannel.Result pending;

    @Override public void configureFlutterEngine(@NonNull FlutterEngine engine) {
        super.configureFlutterEngine(engine);
        if (!engine.getPlugins().has(DownloadNetwork.class)) {
            engine.getPlugins().add(new DownloadNetwork());
        }
        login = new MethodChannel(engine.getDartExecutor().getBinaryMessenger(),
                "com.echoshelf.echo_shelf/login");
        login.setMethodCallHandler((call, result) -> {
            if (!"openPartner".equals(call.method)) {
                result.notImplemented();
                return;
            }
            result.success(openPartner(call.argument("partner"), call.argument("url")));
        });
        folders = new MethodChannel(engine.getDartExecutor().getBinaryMessenger(),
                "com.echoshelf.echo_shelf/folders");
        audioFolders = new AudioFolders(this);
        folders.setMethodCallHandler(audioFolders);
        exports = new MethodChannel(engine.getDartExecutor().getBinaryMessenger(),
                "com.echoshelf.echo_shelf/downloads");
        exports.setMethodCallHandler((call, result) -> {
            if (!call.method.equals("export")) {
                result.notImplemented();
            } else if (Build.VERSION.SDK_INT < 29) {
                result.success(null);
            } else {
                AudioExport.save(this, call.argument("path"), call.argument("folder"),
                        call.argument("name"), result);
            }
        });
        updates = new MethodChannel(engine.getDartExecutor().getBinaryMessenger(),
                "com.echoshelf.echo_shelf/update");
        updates.setMethodCallHandler((call, result) -> {
            if (!call.method.equals("install")) {
                result.notImplemented();
            } else if (pending != null) {
                result.error("busy", "安装请求处理中", null);
            } else {
                pending = result;
                checkAndInstall();
            }
        });
    }

    // The login page supplies a validated authorization URI. Never dispatch
    // it to an arbitrary handler registered for the same scheme.
    private boolean openPartner(String partner, String url) {
        if (partner == null || url == null) return false;
        Uri uri = Uri.parse(url);
        String scheme = uri.getScheme();
        if (scheme == null || uri.getHost() == null || uri.getUserInfo() != null) return false;
        String[] packages;
        switch (partner) {
            case "qq":
                if (!Arrays.asList("qq", "mqqapi", "mqq", "mqqopensdkapi", "wtloginmqq2", "tim").contains(scheme)) return false;
                packages = scheme.equals("tim")
                        ? new String[]{"com.tencent.tim"}
                        : new String[]{"com.tencent.mobileqq", "com.tencent.tim"};
                break;
            case "wechat":
                if (!scheme.equals("weixin") && !scheme.equals("wechat")) return false;
                packages = new String[]{"com.tencent.mm"};
                break;
            case "weibo":
                if (!scheme.equals("sinaweibo")) return false;
                packages = new String[]{"com.sina.weibo"};
                break;
            default:
                return false;
        }
        for (String target : packages) {
            try {
                startActivity(new Intent(Intent.ACTION_VIEW, uri)
                        .addCategory(Intent.CATEGORY_BROWSABLE).setPackage(target));
                return true;
            } catch (android.content.ActivityNotFoundException | SecurityException ignored) {
                // No installed partner handles this link. Keep the login page open.
            }
        }
        return false;
    }

    @Override public void cleanUpFlutterEngine(@NonNull FlutterEngine engine) {
        if (login != null) login.setMethodCallHandler(null);
        if (folders != null) folders.setMethodCallHandler(null);
        if (audioFolders != null) audioFolders.close();
        if (exports != null) exports.setMethodCallHandler(null);
        if (updates != null) updates.setMethodCallHandler(null);
        if (pending != null) finishRequest("安装已中断");
        super.cleanUpFlutterEngine(engine);
    }

    private void finishRequest(String message) {
        MethodChannel.Result result = pending;
        pending = null;
        if (result == null) return;
        if (message == null) result.success(null);
        else result.error("install", message, null);
    }

    @SuppressWarnings("deprecation")
    private static Signature[] signers(PackageInfo info) {
        if (Build.VERSION.SDK_INT < 28) return info.signatures;
        return info.signingInfo == null ? null : info.signingInfo.getApkContentsSigners();
    }

    @SuppressWarnings("deprecation")
    private String validate(File file) throws PackageManager.NameNotFoundException {
        int flags = Build.VERSION.SDK_INT >= 28
                ? PackageManager.GET_SIGNING_CERTIFICATES : PackageManager.GET_SIGNATURES;
        PackageManager pm = getPackageManager();
        PackageInfo candidate = pm.getPackageArchiveInfo(file.getPath(), flags);
        if (candidate == null || !getPackageName().equals(candidate.packageName)) {
            return "安装包无效或包名不匹配";
        }
        PackageInfo installed = pm.getPackageInfo(getPackageName(), flags);
        Signature[] actual = signers(candidate);
        if (actual == null || actual.length == 0 || !Arrays.equals(actual, signers(installed))) {
            return "签名不一致，已停止安装";
        }
        boolean newer = Build.VERSION.SDK_INT >= 28
                ? candidate.getLongVersionCode() > installed.getLongVersionCode()
                : candidate.versionCode > installed.versionCode;
        return newer ? null : "安装包版本未高于当前版本";
    }

    private void checkAndInstall() {
        File file = new File(getCacheDir(), "updates/release.apk");
        new Thread(() -> {
            try {
                String error = validate(file);
                runOnUiThread(() -> {
                    if (pending == null) return;
                    if (error != null) finishRequest(error);
                    else openInstaller(file);
                });
            } catch (Exception e) {
                runOnUiThread(() -> finishRequest("安装包校验失败"));
            }
        }, "apk-validation").start();
    }

    private void openInstaller(File file) {
        try {
            if (Build.VERSION.SDK_INT >= 26 && !getPackageManager().canRequestPackageInstalls()) {
                startActivityForResult(new Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                        Uri.parse("package:" + getPackageName())), INSTALL_PERMISSION);
                return;
            }
            Uri uri = FileProvider.getUriForFile(this, getPackageName() + ".updates", file);
            Intent install = new Intent(Intent.ACTION_VIEW)
                    .setDataAndType(uri, "application/vnd.android.package-archive")
                    .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);
            startActivity(install);
            finishRequest(null);
        } catch (RuntimeException e) {
            finishRequest("无法打开系统安装器");
        }
    }

    @Override protected void onActivityResult(int requestCode, int resultCode, Intent data) {
        super.onActivityResult(requestCode, resultCode, data);
        if (audioFolders != null) audioFolders.onResult(requestCode, resultCode, data);
        if (requestCode != INSTALL_PERMISSION || pending == null) return;
        if (Build.VERSION.SDK_INT >= 26 && !getPackageManager().canRequestPackageInstalls()) {
            finishRequest("未允许安装应用");
        } else {
            checkAndInstall();
        }
    }
}
