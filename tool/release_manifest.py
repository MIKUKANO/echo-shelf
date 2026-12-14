"""Build the rate-limit fallback from the exact APK files being published."""
import hashlib
import json
import os
from pathlib import Path


def main():
    tag = os.environ.get("RELEASE_TAG") or os.environ["GITHUB_REF_NAME"]
    version = next(line for line in Path("pubspec.yaml").read_text(encoding="utf-8").splitlines()
                   if line.startswith("version: ")).split()[1].split("+")[0]
    if tag != f"v{version}":
        raise SystemExit("Tag and pubspec version disagree")
    base = f"https://github.com/{os.environ['GITHUB_REPOSITORY']}/releases"
    folder = Path("build/app/outputs/flutter-apk")
    assets = []
    for abi in ("arm64-v8a", "armeabi-v7a", "x86_64"):
        apk = folder / f"app-{abi}-release.apk"
        assets.append({
            "name": apk.name,
            "size": apk.stat().st_size,
            "digest": "sha256:" + hashlib.sha256(apk.read_bytes()).hexdigest(),
            "browser_download_url": f"{base}/download/{tag}/{apk.name}",
        })
    release = {"tag_name": tag, "name": f"听屿 {tag}", "html_url": f"{base}/tag/{tag}", "assets": assets}
    target = folder / "tingyu-update.json"
    temp = target.with_suffix(".tmp")
    temp.write_text(json.dumps(release, ensure_ascii=False), encoding="utf-8")
    temp.replace(target)


if __name__ == "__main__":
    main()
