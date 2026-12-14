"""Emit a release tag only for a new, upgrade-compatible stable build."""
import os
import re
import subprocess
import sys
from pathlib import Path


def version(spec):
    match = re.search(r"^version: (\d+\.\d+\.\d+)\+(\d+)[ \t]*$", spec, re.M)
    if not match:
        raise ValueError("Expected version: major.minor.patch+build in pubspec.yaml")
    return match[1], int(match[2])


def release_tag(current, previous, latest, ref):
    name, build = version(current)
    old, old_build = version(previous)
    tag = "v" + name
    if latest != "v" + old:
        raise ValueError("Latest release does not match its pubspec.yaml")
    if ref != "refs/heads/main" and ref != "refs/tags/" + tag:
        raise ValueError("Release ref does not match the current version")
    if tuple(map(int, name.split("."))) <= tuple(map(int, old.split("."))):
        return ""
    if build <= old_build:
        raise ValueError("Increase the Android build number before publishing")
    return tag


def main(latest):
    if not re.fullmatch(r"v\d+\.\d+\.\d+", latest):
        raise ValueError("Unexpected latest release tag")
    previous = subprocess.check_output(
        ["git", "show", f"refs/tags/{latest}:pubspec.yaml"], encoding="utf-8"
    )
    tag = release_tag(Path("pubspec.yaml").read_text(encoding="utf-8"),
                      previous, latest, os.environ["GITHUB_REF"])
    if tag:
        existing = subprocess.check_output(
            ["git", "tag", "--list", tag], text=True
        ).strip()
        if existing:
            commit = subprocess.check_output(
                ["git", "rev-list", "-1", f"refs/tags/{tag}"], text=True
            ).strip()
            if commit != os.environ["GITHUB_SHA"]:
                raise ValueError("Existing tag points to a different commit")
    print(f"tag={tag}")


if __name__ == "__main__":
    main(sys.argv[1])
