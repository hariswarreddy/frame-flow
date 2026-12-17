#!/usr/bin/env python3
"""Prepare a cask update from a published, notarized Frameflow release."""

import argparse
import hashlib
import json
from pathlib import Path
import plistlib
import re
import subprocess
import sys
from tempfile import TemporaryDirectory


REPO = "hariswarreddy/frame-flow"
TAP = "hariswarreddy/homebrew-tap"


def run(*args, cwd=None):
    return subprocess.check_output(args, cwd=cwd, text=True).strip()


def describe_release(release):
    tag = release["tagName"]
    match = re.fullmatch(r"v((?:0|[1-9]\d*)\.(?:0|[1-9]\d*)\.(?:0|[1-9]\d*))", tag)
    if not match or release["isDraft"] or release["isPrerelease"] or not release["publishedAt"]:
        raise ValueError(f"{tag} must be a published stable release with a vMAJOR.MINOR.PATCH tag")
    version = match[1]
    image = f"Frameflow-{version}-arm64.dmg"
    source = f"Frameflow-{version}-corresponding-source.tar.gz"
    assets = {item["name"]: item for item in release["assets"] if item["state"] == "uploaded"}
    for name in (image, image + ".sha256", source):
        if name not in assets or assets[name]["size"] <= 0:
            raise ValueError(f"{tag} is missing {name}")
    for name in (image, image + ".sha256", source):
        if assets[name]["url"] != f"https://github.com/{REPO}/releases/download/{tag}/{name}":
            raise ValueError(f"Unexpected release URL for {name}")
    return version, image, assets[image].get("digest"), assets[source]["url"]


def verify_checksum(image, github_digest):
    sidecar = image.with_suffix(".dmg.sha256").read_text()
    match = re.fullmatch(r"([0-9a-f]{64}) [ *]" + re.escape(image.name) + r"\n?", sidecar)
    actual = hashlib.sha256()
    with image.open("rb") as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            actual.update(block)
    digest = actual.hexdigest()
    if not match or match[1] != digest or (github_digest and github_digest != f"sha256:{digest}"):
        raise ValueError("DMG SHA-256 differs from the published checksum or GitHub digest")
    return digest


def verify_app(image, version, declared_minimum):
    run("xcrun", "stapler", "validate", image)
    mount = image.parent / "volume"
    mount.mkdir()
    run("hdiutil", "attach", "-readonly", "-nobrowse", "-mountpoint", mount, image)
    try:
        app = mount / "Frameflow.app"
        info = plistlib.loads((app / "Contents/Info.plist").read_bytes())
        executable = app / "Contents/MacOS/Frameflow"
        if (info.get("CFBundleIdentifier"), info.get("CFBundleShortVersionString"),
            info.get("CFBundleExecutable")) != ("app.frameflow.player", version, "Frameflow"):
            raise ValueError("Unexpected application identity, version or executable")
        if run("lipo", "-archs", executable) != "arm64":
            raise ValueError("Expected a thin arm64 executable")
        minimum = info.get("LSMinimumSystemVersion")
        if minimum != declared_minimum:
            raise ValueError(f"Artifact requires macOS {minimum}; review the cask requirements manually")
        run("codesign", "--verify", "--deep", "--strict", app)
    finally:
        run("hdiutil", "detach", mount)


def update_contents(old, version, digest):
    version_pattern = r'(?m)^  version "([0-9]+\.[0-9]+\.[0-9]+)"$'
    previous = re.findall(version_pattern, old)
    if len(previous) != 1:
        raise ValueError("Expected one semantic version stanza")
    if tuple(map(int, version.split("."))) <= tuple(map(int, previous[0].split("."))):
        raise ValueError(f"Cask already has version {previous[0]} or newer; publish new bytes under a new tag")
    result = re.sub(version_pattern, f'  version "{version}"', old)
    result, count = re.subn(r'(?m)^  sha256 "[0-9a-f]{64}"$', f'  sha256 "{digest}"', result)
    if count != 1:
        raise ValueError("Expected one literal SHA-256 stanza")
    return result


def validate_tap(tap):
    if run("git", "status", "--porcelain", cwd=tap):
        raise ValueError("Use a clean tap checkout for --open-pr")
    origin = run("git", "remote", "get-url", "origin", cwd=tap).removesuffix(".git")
    if origin not in {f"https://github.com/{TAP}", f"git@github.com:{TAP}", f"ssh://git@github.com/{TAP}"}:
        raise ValueError(f"The tap checkout must have {TAP} as its origin")
    base = run("gh", "repo", "view", TAP, "--json", "defaultBranchRef", "--jq", ".defaultBranchRef.name")
    if run("git", "branch", "--show-current", cwd=tap) != base:
        raise ValueError(f"Check out the tap's default branch {base} before opening a PR")
    run("git", "fetch", "origin", base, cwd=tap)
    if run("git", "rev-parse", "HEAD", cwd=tap) != run("git", "rev-parse", "FETCH_HEAD", cwd=tap):
        raise ValueError(f"Update your local {base} to match origin/{base}")
    return base


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("tap_checkout", type=Path)
    parser.add_argument("--tag", help="Use a specific published stable tag")
    parser.add_argument("--open-pr", action="store_true", help="Commit, push and open a draft tap PR")
    args = parser.parse_args()
    tap = args.tap_checkout.resolve()
    cask = tap / "Casks/frameflow.rb"
    old = cask.read_text()
    minimum = re.findall(r'(?m)^  caveats "Frameflow requires macOS ([0-9.]+) or later\."$', old)
    if len(minimum) != 1:
        raise ValueError("Expected one exact minimum macOS version in the cask caveat")

    tag_arg = [args.tag] if args.tag else []
    release = json.loads(run("gh", "release", "view", *tag_arg, "--repo", REPO,
                             "--json", "tagName,isDraft,isPrerelease,publishedAt,assets,url"))
    version, asset, github_digest, source_url = describe_release(release)
    with TemporaryDirectory(prefix="frameflow-cask-") as tmp:
        run("gh", "release", "download", release["tagName"], "--repo", REPO,
            "--pattern", asset, "--pattern", asset + ".sha256", "--dir", tmp)
        image = Path(tmp) / asset
        digest = verify_checksum(image, github_digest)
        verify_app(image, version, minimum[0])
        updated = update_contents(old, version, digest)
        draft = Path(tmp) / "frameflow.rb"
        draft.write_text(updated)
        run("ruby", "-c", draft)

        if args.open_pr:
            base = validate_tap(tap)
            branch = f"codex/frameflow-v{version}"
            run("git", "switch", "-c", branch, cwd=tap)
        cask.write_text(updated)
        if args.open_pr:
            title = f"Update Frameflow to {version}"
            body = Path(tmp) / "pr.md"
            body.write_text(f"Updates the ARM64 cask to [v{version}]({release['url']}).\n\n"
                            f"Verified DMG SHA-256 `{digest}`, notarization and macOS {minimum[0]} minimum.\n\n"
                            f"[Corresponding-source asset]({source_url}). Review it before merging.\n")
            run("git", "add", "Casks/frameflow.rb", cwd=tap)
            run("git", "commit", "-m", title, cwd=tap)
            run("git", "push", "--set-upstream", "origin", branch, cwd=tap)
            print(run("gh", "pr", "create", "--repo", TAP, "--head", branch, "--base", base,
                      "--draft", "--title", title, "--body-file", body, cwd=tap))
        else:
            print(f"Updated {cask} locally to {version}. Review the diff before committing.")


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, KeyError, subprocess.CalledProcessError) as error:
        print(f"Cask update stopped: {error}", file=sys.stderr)
        sys.exit(1)
