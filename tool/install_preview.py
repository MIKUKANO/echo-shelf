"""Install the local Android preview in place, without touching stable installs."""
import argparse
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile

DEFAULT_APK = Path(__file__).resolve().parents[1] / "build/reference-ui/tingyu-preview.apk"
PACKAGE = "com.echoshelf.echo_shelf.preview"


def sdk_tools():
    for root in (os.getenv("ANDROID_HOME"), os.getenv("ANDROID_SDK_ROOT"),
                 Path.home() / "AppData/Local/Android/Sdk", "C:/android-sdk",
                 Path.home() / "Android/Sdk", Path.home() / "Library/Android/sdk"):
        if not root:
            continue
        root = Path(root)
        adb = shutil.which("adb", path=str(root / "platform-tools"))
        versions = sorted(root.glob("build-tools/*"),
                          key=lambda p: tuple(map(int, re.findall(r"\d+", p.name))),
                          reverse=True)
        for folder in versions:
            aapt = shutil.which("aapt", path=str(folder))
            if adb and aapt:
                return adb, aapt
    raise SystemExit("找不到 Android SDK，请设置 ANDROID_HOME。")


def run(*args, cwd=None):
    result = subprocess.run(args, cwd=cwd, capture_output=True, text=True,
                            encoding="utf-8", errors="replace", timeout=180)
    if result.returncode:
        raise SystemExit(result.stderr.strip() or result.stdout.strip() or "执行失败")
    return result.stdout


def main():
    parser = argparse.ArgumentParser(description="保留数据覆盖安装听屿体验版")
    parser.add_argument("--apk", type=Path, default=DEFAULT_APK)
    parser.add_argument("--serial", help="指定 adb 设备序列号")
    parser.add_argument("--check", action="store_true", help="只核对安装包和设备")
    options = parser.parse_args()
    if not options.apk.is_file():
        raise SystemExit(f"未找到体验包 {options.apk}")
    adb, aapt = sdk_tools()
    # Some Windows SDK versions cannot open non-ASCII APK paths.
    with tempfile.TemporaryDirectory(prefix="tingyu-") as folder:
        local = Path(folder) / "preview.apk"
        try:
            os.link(options.apk, local)
        except OSError:
            shutil.copyfile(options.apk, local)
        info = run(aapt, "dump", "badging", local.name, cwd=folder)
    if not info.startswith(f"package: name='{PACKAGE}' "):
        raise SystemExit("请使用独立体验包，正式版不会被覆盖。")
    print(info.splitlines()[0].split("platformBuildVersion")[0].strip())
    devices = re.findall(r"^(\S+)\s+device\s*$", run(adb, "devices"), re.M)
    print("在线设备", "、".join(devices) or "无")
    if options.check:
        return
    if not devices:
        raise SystemExit("请连接手机并允许 USB 调试，或先连接无线调试。")
    serial = options.serial
    if not serial and len(devices) == 1:
        serial = devices[0]
    if not serial:
        serial = input("输入要更新的设备序列号：").strip()
    if serial not in devices:
        raise SystemExit("未选中在线设备。")
    result = run(adb, "-s", serial, "install", "-r", str(options.apk))
    if "Success" not in result.splitlines():
        raise SystemExit(result)
    print("听屿体验版安装完成。")


if __name__ == "__main__":
    try:
        main()
    except (OSError, subprocess.TimeoutExpired) as error:
        sys.exit(str(error))
