"""Stage and audit the arm64 Mach-O dependency closure of a Release app."""

import argparse
from functools import lru_cache
import hashlib
import json
import os
from pathlib import Path
import plistlib
import re
import shutil
import subprocess
import sys


REPO = Path(__file__).resolve().parent.parent
SYSTEM = ("/usr/lib/", "/System/Library/")
LOAD_COMMANDS = {
    "LC_LOAD_DYLIB", "LC_LOAD_WEAK_DYLIB", "LC_REEXPORT_DYLIB",
    "LC_LOAD_UPWARD_DYLIB", "LC_LAZY_LOAD_DYLIB",
}


def run(*args):
    return subprocess.check_output(args, text=True).strip()


def sha256(path):
    with path.open("rb") as stream:
        digest = hashlib.sha256()
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(block)
    return digest.hexdigest()


@lru_cache(maxsize=None)
def architectures(path):
    return run("lipo", "-archs", path).split()


@lru_cache(maxsize=None)
def inspect(path):
    if "arm64" not in architectures(path):
        raise ValueError(f"Missing arm64 slice in {path}")
    commands = re.split(r"(?m)^Load command \d+\s*$", run("otool", "-arch", "arm64", "-l", path))
    loads, rpaths, install_id, minimum = [], [], None, None
    for block in commands[1:]:
        fields = dict(parts for line in block.splitlines() if len(parts := line.split(maxsplit=1)) == 2)
        command = fields["cmd"]
        if command in LOAD_COMMANDS:
            loads.append(fields["name"].rsplit(" (offset ", 1)[0])
        elif command == "LC_RPATH":
            rpaths.append(fields["path"].rsplit(" (offset ", 1)[0])
        elif command == "LC_ID_DYLIB":
            install_id = fields["name"].rsplit(" (offset ", 1)[0]
        elif command == "LC_BUILD_VERSION" and fields["platform"] in ("1", "MACOS", "macOS"):
            minimum = fields["minos"]
        elif command == "LC_VERSION_MIN_MACOSX":
            minimum = fields["version"]
    if minimum is None:
        raise ValueError(f"No macOS deployment target in {path}")
    return loads, rpaths, install_id, minimum


def expand(path, owner, executable):
    for marker, directory in (("@loader_path", owner.parent), ("@executable_path", executable.parent)):
        if path.startswith(marker + "/"):
            return str(directory / path[len(marker) + 1:])
    return path


def resolve(name, owner, executable, runpaths):
    if name.startswith("@rpath/"):
        candidates = [str(Path(base) / name[len("@rpath/"):]) for base in runpaths]
    else:
        candidates = [expand(name, owner, executable)]
    for candidate in candidates:
        if candidate.startswith(SYSTEM):
            return None
        path = Path(candidate)
        if path.is_absolute() and path.is_file():
            return path.resolve()
    raise ValueError(f"Cannot resolve {name} from {owner}; tried {candidates}")


def closure(executable, allowed):
    files, names = {}, {}

    def walk(owner, inherited=()):
        if owner in files:
            return
        loads, rpaths, _, _ = inspect(owner)
        paths = tuple(expand(item, owner, executable) for item in rpaths) + inherited
        edges = files[owner] = {}
        for name in loads:
            target = resolve(name, owner, executable, paths)
            if target is None:
                if not name.startswith(SYSTEM):
                    raise ValueError(f"Unexpected indirect system dependency {name} in {owner}")
                continue
            if not any(target.is_relative_to(root) for root in allowed) or target.suffix != ".dylib":
                raise ValueError(f"Dependency outside approved dylib roots: {target}")
            # Use the real, versioned filename for all references to the same binary.
            if names.setdefault(target.name, target) != target:
                raise ValueError(f"Two dependencies need the name {target.name}")
            edges[name] = target
            walk(target, paths)

    walk(executable)
    return files


def version(value):
    return tuple(map(int, value.split("."))) + (0,) * (2 - value.count("."))


def verify(executable, frameworks):
    paths = sorted(frameworks.iterdir())
    names = {path.name for path in paths}
    if not names or any(path.is_symlink() or not path.is_file() or path.suffix != ".dylib" for path in paths):
        raise ValueError(f"Unexpected or empty Frameworks directory: {frameworks}")
    minimums = []
    for path in [executable, *paths]:
        if architectures(path) != ["arm64"]:
            raise ValueError(f"Expected only arm64 in {path}")
        loads, rpaths, install_id, minimum = inspect(path)
        minimums.append(minimum)
        is_app = path == executable
        expected_rpaths = ["@executable_path/../Frameworks"] if is_app else []
        expected_id = None if is_app else "@rpath/" + path.name
        if rpaths != expected_rpaths or install_id != expected_id:
            raise ValueError(f"Unexpected install ID or runpaths in {path}: {install_id}, {rpaths}")
        prefix = "@rpath/" if is_app else "@loader_path/"
        for load in loads:
            if not load.startswith(SYSTEM) and not (load.startswith(prefix) and load[len(prefix):] in names):
                raise ValueError(f"Unbundled load command in {path}: {load}")
    return len(paths), max(minimums, key=version)


def notices(package, output):
    """Copy installed notices and the exact local recipe for a Homebrew keg."""
    output.mkdir(parents=True)
    doc_roots = [package, package / "share" / "doc", package / "share" / "licenses"]
    doc_roots += [d for root in doc_roots[1:] if root.is_dir() for d in root.iterdir() if d.is_dir()]
    for root in doc_roots:
        if root.is_dir():
            for path in sorted(root.iterdir()):
                if path.is_file() and re.search(r"^(copying|copyright|licen[cs]e|notice|authors|lgpl|gpl)([._-]|$)", path.name, re.I):
                    dest = output / path.relative_to(package)
                    dest.parent.mkdir(parents=True, exist_ok=True)
                    shutil.copyfile(path, dest)
    recipes = sorted((package / ".brew").glob("*.rb"))
    for recipe in recipes:
        shutil.copyfile(recipe, output / recipe.name)
    receipt = package / "INSTALL_RECEIPT.json"
    metadata = json.loads(receipt.read_text()) if receipt.is_file() else {}
    return {
        "recipe_sha256": {recipe.name: sha256(recipe) for recipe in recipes},
        "installed_notice_sha256": {
            str(path.relative_to(output)): sha256(path)
            for path in sorted(output.rglob("*")) if path.is_file() and path.suffix != ".rb"
        },
        "build": {key: metadata[key] for key in ("arch", "built_as_bottle", "poured_from_bottle", "used_options") if key in metadata},
    }


def stage(app, executable, frameworks, allowed):
    files = closure(executable, allowed)
    frameworks.mkdir(exist_ok=True)
    legal = app / "Contents/Resources/Licenses"
    legal.mkdir(parents=True)
    for source, name in (("LICENSE", "Frameflow.txt"), ("THIRD_PARTY_NOTICES.md", "Third-Party.md")):
        shutil.copyfile(REPO / source, legal / name)

    inventory, packages = {}, {}
    for source, edges in files.items():
        main = source == executable
        dest = executable if main else frameworks / source.name
        _, rpaths, _, minimum = inspect(source)
        args = []
        if not main:
            if architectures(source) == ["arm64"]:
                shutil.copyfile(source, dest)
            else:
                run("lipo", source, "-thin", "arm64", "-output", dest)
            dest.chmod(0o755)
            args += ["-id", "@rpath/" + dest.name]
            keg = next((p for p in source.parents if (p / ".brew").is_dir()), None)
            package = f"{keg.parent.name}/{keg.name}" if keg else "custom"
            if keg and package not in packages:
                packages[package] = notices(keg, legal / package)
            inventory[dest.name] = {"package": package, "input_sha256": sha256(source), "minimum_macos": minimum}
        bundle_rpath = "@executable_path/../Frameworks"
        for item in set(rpaths) - ({bundle_rpath} if main else set()):
            args += ["-delete_rpath", item]
        if main and bundle_rpath not in rpaths:
            args += ["-add_rpath", bundle_rpath]
        for old, target in edges.items():
            new = ("@rpath/" if main else "@loader_path/") + target.name
            if old != new:
                args += ["-change", old, new]
        if args:
            run("install_name_tool", *args, dest)
    manifest = {"architecture": "arm64", "libraries": inventory, "packages": packages}
    (legal / "dependencies.json").write_text(json.dumps(manifest, indent=2, sort_keys=True) + "\n")
    inspect.cache_clear()
    architectures.cache_clear()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("app", type=Path)
    parser.add_argument("--verify", action="store_true")
    args = parser.parse_args()
    app = args.app.resolve(strict=True)
    info = app / "Contents/Info.plist"
    plist = plistlib.loads(info.read_bytes())
    executable = app / "Contents/MacOS" / plist["CFBundleExecutable"]
    frameworks = app / "Contents/Frameworks"
    if not args.verify:
        allowed = [Path(root).resolve(strict=True) for root in
                   os.environ.get("FRAMEFLOW_LIBRARY_ROOTS", "/opt/homebrew").split(":") if root]
        stage(app, executable, frameworks, allowed)
    count, binary_minimum = verify(executable, frameworks)
    minimum = max(plist.get("LSMinimumSystemVersion", "14.0"), binary_minimum, key=version)
    if args.verify:
        if plist.get("LSMinimumSystemVersion") != minimum:
            raise ValueError(f"Info.plist must require at least macOS {minimum}")
    else:
        plist["LSMinimumSystemVersion"] = minimum
        info.write_bytes(plistlib.dumps(plist, fmt=plistlib.FMT_BINARY))
    print(f"Verified arm64 app and {count} bundled dylibs; minimum macOS {minimum}.")


if __name__ == "__main__":
    try:
        main()
    except (KeyError, OSError, ValueError, subprocess.CalledProcessError) as error:
        print(f"Bundling error: {error}", file=sys.stderr)
        sys.exit(1)
