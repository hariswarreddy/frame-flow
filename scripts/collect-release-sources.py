#!/usr/bin/env python3
"""Collect a review archive from the exact recipes bundled with a Frameflow release."""

import argparse
from concurrent.futures import ThreadPoolExecutor
import hashlib
import json
from pathlib import Path
import plistlib
import re
import shutil
import subprocess
import tarfile
from urllib.parse import urlsplit


def sha256(path):
    with path.open("rb") as stream:
        digest = hashlib.sha256()
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(block)
    return digest.hexdigest()


def inputs(recipe):
    # Read literal source declarations without executing third-party Ruby.
    text = recipe.read_text().split("\n__END__", 1)[0].split("\n  head do", 1)[0]
    urls = re.compile(
        r'^\s*url "(https://[^"{}]+)"(?:,\s*\n\s*revision: "([a-f0-9]{40})"|((?:\n[ \t]*(?:mirror "[^"]+"|version "[^"]+"|#[^\n]*))*)\n[ \t]*sha256 "([a-f0-9]{64})")',
        re.M,
    )
    for url, revision, mirrors, expected in urls.findall(text):
        yield url, revision, expected, re.findall(r'mirror "(https://[^"]+)"', mirrors)


def urls_for(url, revision):
    if revision:
        lead = url.removesuffix(".git")
        if url.startswith("https://github.com/"):
            yield lead + "/archive/" + revision + ".tar.gz"
        elif url.startswith("https://code.videolan.org/"):
            name = lead.rsplit("/", 1)[1]
            yield f"{lead}/-/archive/{revision}/{name}-{revision}.tar.gz"
            if name == "x264":
                yield f"https://github.com/mirror/x264/archive/{revision}.tar.gz"
        return
    yield url
    if url.startswith("https://downloads.sourceforge.net/project/"):
        yield url.replace("downloads.sourceforge.net", "netix.dl.sourceforge.net", 1)
    if url.startswith("https://ftpmirror.gnu.org/"):
        yield url.replace("ftpmirror.gnu.org", "ftp.gnu.org", 1).replace("/gnu/gnu/", "/gnu/", 1)


def collect(job):
    directory, url, revision, expected, mirrors = job
    result = {"recipe_url": url, "expected_sha256": expected or None, "revision": revision or None}
    errors = []
    for candidate in dict.fromkeys([*urls_for(url, revision), *mirrors]):
        name = Path(urlsplit(candidate).path).name
        dest = directory / name
        temp = dest.with_name("." + dest.name + ".download")
        process = subprocess.run(
            ["curl", "-q", "--proto", "=https", "--proto-redir", "=https", "-fsSL",
             "--connect-timeout", "8", "--max-time", "65", "-o", temp, candidate],
            text=True, capture_output=True,
        )
        try:
            if process.returncode:
                errors.append(process.stderr.strip())
                continue
            actual = sha256(temp)
            if expected and actual != expected:
                errors.append(f"SHA-256 mismatch from {candidate}, received {actual}")
                continue
            notices, submodules = [], []
            if tarfile.is_tarfile(temp):
                with tarfile.open(temp) as tar:
                    root = None
                    for member in tar:
                        if root is None:
                            root = member.name.split("/")[0]
                        path = Path(member.name)
                        if re.match(r"^(copying|copyright|licen[cs]e|notice)([._-]|$)", path.name, re.I):
                            notices.append(member.name)
                        if path.name == ".gitmodules":
                            submodules.append(member.name)
                    if revision and (root is None or revision not in root):
                        errors.append(f"Archive root from {candidate} does not identify {revision}")
                        continue
            elif revision:
                errors.append(f"No Git revision archive from {candidate}")
                continue
            temp.replace(dest)
            result.update(url=candidate, file=name, sha256=actual, upstream_notice_count=len(notices),
                          submodule_declarations=submodules, status="collected")
            return result
        finally:
            temp.unlink(missing_ok=True)
    result.update(status="missing", errors=errors)
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("app", type=Path)
    parser.add_argument("release_commit", help="Full commit SHA from the release tag")
    parser.add_argument("output", type=Path, help="New directory for the review assets")
    args = parser.parse_args()
    if not re.fullmatch(r"[a-f0-9]{40}", args.release_commit):
        parser.error("A full release commit SHA is required")

    out = args.output.resolve()
    review = out / "review"
    info = plistlib.loads((args.app / "Contents/Info.plist").read_bytes())
    version = info["CFBundleShortVersionString"]
    if not re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+", version):
        parser.error("A packaged application with a semantic release version is required")
    legal = args.app / "Contents/Resources/Licenses"
    inventory = json.loads((legal / "dependencies.json").read_text())
    out.mkdir(parents=True)
    shutil.copytree(legal, review / "release-notices")
    subprocess.run(
        ["git", "archive", "--format=tar.gz", "--prefix=Frameflow/", "-o",
         review / "Frameflow-tagged-source.tar.gz", args.release_commit], check=True,
        cwd=Path(__file__).resolve().parent.parent,
    )
    report = {"release_commit": args.release_commit, "publication_ready": False, "packages": {}}
    jobs, packages = [], []
    for package, record in sorted(inventory["packages"].items()):
        report["packages"][package] = []
        directory = review / "upstream" / package
        directory.mkdir(parents=True)
        for name, expected in record["recipe_sha256"].items():
            recipe = legal / package / name
            if sha256(recipe) != expected:
                raise ValueError(f"Recipe does not match the release inventory: {package}/{name}")
            for url, revision, digest, mirrors in inputs(recipe):
                jobs.append((directory, url, revision, digest, mirrors))
                packages.append(package)
        if package not in packages:
            report["packages"][package].append({"status": "missing", "errors": ["No literal source declaration"]})
        for name, expected in record["installed_notice_sha256"].items():
            if sha256(legal / package / name) != expected:
                raise ValueError(f"Installed notice does not match the release inventory: {package}/{name}")

    with ThreadPoolExecutor(max_workers=8) as pool:
        for package, record in zip(packages, pool.map(collect, jobs)):
            report["packages"][package].append(record)
            print(package, record["status"], record.get("file", record.get("recipe_url")), flush=True)

    (review / "source-collection.json").write_text(json.dumps(report, indent=2) + "\n")
    (review / "README.txt").write_text(
        "REVIEW ONLY. This archive is not a complete corresponding-source offer.\n"
        "See source-collection.json for failures and unresolved submodules.\n"
        "Recipes include build options and inline patches. Review build inputs, native bottle\n"
        "provenance, license notices, downstream patches and relinking before publication.\n"
    )
    subprocess.run(
        ["tar", "-czf", out / f"Frameflow-v{version}-source-review.tar.gz", "-C", out, "review"], check=True,
    )


if __name__ == "__main__":
    main()
