#!/usr/bin/env python3
"""Validate and package Fantasy Grounds extensions and modules."""
import argparse
from io import BytesIO
import os
from pathlib import Path, PurePosixPath
import re
import shutil
import subprocess
import sys
import tempfile
import xml.etree.ElementTree as ET
from zipfile import BadZipFile, ZIP_DEFLATED, ZipFile, ZipInfo

ROOT = Path(__file__).resolve().parents[1]
EXTENSIONS = ROOT / "extensions"
VERSION = r"[0-9]+\.[0-9]+\.[0-9]+"
IMPORTED_POWER_WORDS_TITLE = "PF1 and 3.5E Power Words 2.0.4 — Stat-Based Effects"


def targets():
    extensions = {p.name: (p, ".ext") for p in sorted(EXTENSIONS.iterdir()) if (p / "src").is_dir()}
    modules = {
        module.name: (module, ".mod")
        for directory, _ in extensions.values()
        for module in sorted(directory.glob("modules/*"))
        if (module / "src").is_dir()
    }
    if extensions.keys() & modules.keys():
        raise ValueError("Extension and module IDs must be unique")
    return extensions | modules


def lua_compiler(override):
    if override:
        command = override
    else:
        command = shutil.which("luac5.1") or shutil.which("luac")
    if not command:
        raise ValueError("Install Lua 5.1 or pass --luac with the path to its compiler")
    result = subprocess.run([command, "-v"], capture_output=True, text=True, check=True)
    if not re.search(r"\bLua 5\.1(?:\.|\s|$)", result.stdout + result.stderr):
        raise ValueError(f"{command} is not a Lua 5.1 compiler")
    return command


def compile_lua(compiler, path):
    result = subprocess.run([compiler, "-p", str(path)], capture_output=True, text=True)
    if result.returncode:
        raise ValueError(result.stderr.strip() or f"Lua syntax check failed for {path}")


def entries(source):
    files = {}
    folded_names = set()
    for path in sorted(source.rglob("*"), key=lambda path: path.as_posix()):
        if path.is_symlink():
            raise ValueError(f"Symlink is not allowed in package source: {path}")
        if not path.is_file():
            continue
        name = path.relative_to(source).as_posix()
        if any(re.search(r'[<>:"\\|?*\x00-\x1f]|[. ]$', part) for part in PurePosixPath(name).parts):
            raise ValueError(f"Invalid package path: {name}")
        if name.casefold() in folded_names:
            raise ValueError(f"Case-insensitive filename collision: {name}")
        folded_names.add(name.casefold())
        files[name] = path.read_bytes()
    return files


def version_for(directory, suffix, root, files):
    version_path = "properties/version" if suffix == ".ext" else "version"
    version = root.findtext(version_path)
    label = version or ("Unversioned" if suffix == ".mod" else "")
    if not label or (version is not None and not re.fullmatch(VERSION, version)):
        raise ValueError(f"{directory.name} has invalid manifest version {version!r}")

    readme = (directory / "README.md").read_text(encoding="utf-8")
    changelog = (directory / "CHANGELOG.md").read_text(encoding="utf-8")
    if re.findall(r"^Current version: (.+)$", readme, re.M) != [label]:
        raise ValueError(f"{directory.name} README version must be {label}")
    if next(iter(re.findall(r"^## (.+)$", changelog, re.M)), None) != label:
        raise ValueError(f"{directory.name} latest changelog heading must be {label}")
    if suffix == ".ext":
        announcement = files["scripts/announce_version.lua"].decode("utf-8-sig")
        if re.findall(r' v(' + VERSION + r') loaded\."', announcement) != [version]:
            raise ValueError(f"{directory.name} startup announcement must use version {version}")
        if "README.txt" in files:
            title = files["README.txt"].decode("utf-8-sig").splitlines()[0]
            versions = re.findall(VERSION, title)
            if directory.name == "PF1-Power-Words" and version == "2.0.5" and title == IMPORTED_POWER_WORDS_TITLE:
                print("Warning: preserved Power Words 2.0.4 packaged README title in the 2.0.5 import", file=sys.stderr)
            elif versions and versions != [version]:
                raise ValueError(f"{directory.name} packaged README title must use version {version}")
    return version


def validate(directory, suffix, compiler, scratch):
    source = directory / "src"
    files = entries(source)
    manifest = "extension.xml" if suffix == ".ext" else "definition.xml"
    if manifest not in files:
        raise ValueError(f"{directory.name} needs {manifest} at the package root")
    documents = {}
    scripts = 0
    for name, data in files.items():
        if name.lower().endswith(".xml"):
            try:
                documents[name] = ET.fromstring(data)
            except ET.ParseError as error:
                raise ValueError(f"{directory.name}/{name}: {error}") from error
        elif name.lower().endswith(".lua"):
            compile_lua(compiler, source / name)
            scripts += 1
    root = documents[manifest]
    name_path = "properties/name" if suffix == ".ext" else "name"
    if root.tag != "root" or not root.findtext(name_path):
        raise ValueError(f"{directory.name}/{manifest} is missing its root or name")

    for name, document in documents.items():
        for element in document.iter():
            if element.tag == "includefile":
                reference = element.get("source")
            elif element.tag == "script" and "file" in element.attrib:
                reference = element.get("file")
            else:
                reference = None
            if reference is not None and reference not in files:
                raise ValueError(f"{directory.name}/{name}: missing package file {reference}")
            if element.tag == "script" and element.text and element.text.strip():
                inline = scratch / "inline.lua"
                inline.write_text(element.text, encoding="utf-8")
                try:
                    compile_lua(compiler, inline)
                except ValueError as error:
                    raise ValueError(f"{directory.name}/{name} inline script: {error}") from error
                scripts += 1
    version = version_for(directory, suffix, root, files)
    print(f"Validated {directory.name}: {len(documents)} XML files, {scripts} Lua chunks")
    return files, version


def verify_archive(archive, expected):
    with ZipFile(archive) as package:
        if sorted(package.namelist()) != sorted(expected):
            raise ValueError("Archive member names differ from package source")
        corrupt = package.testzip()
        if corrupt:
            raise ValueError(f"Archive member failed CRC check: {corrupt}")
        for name, data in expected.items():
            if package.read(name) != data:
                raise ValueError(f"Archive content differs for {name}")


def write_archive(output, files):
    output.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=output.parent) as directory:
        staged = Path(directory) / output.name
        with ZipFile(staged, "w") as package:
            for name, data in files.items():
                entry = ZipInfo(name)
                entry.create_system = 3
                entry.external_attr = 0o100644 << 16
                package.writestr(entry, data, compress_type=ZIP_DEFLATED)
        verify_archive(staged, files)
        staged.replace(output)


def main():
    packages = targets()
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("command", choices=("validate", "build", "verify"))
    parser.add_argument("target", choices=["all", "extensions", *packages], nargs="?", default="all")
    parser.add_argument("--luac", default=os.environ.get("PF1_LUAC"), help="Path to Lua 5.1 compiler")
    parser.add_argument("--out", type=Path, default=ROOT / "dist", help="Package output directory")
    parser.add_argument("--compare-ref", help="Git ref containing original root archives, for migration verification")
    args = parser.parse_args()
    if args.target == "all":
        selected = packages
    elif args.target == "extensions":
        selected = {name: package for name, package in packages.items() if package[1] == ".ext"}
    else:
        selected = {args.target: packages[args.target]}

    compiler = lua_compiler(args.luac)
    with tempfile.TemporaryDirectory() as directory:
        for name, (project, suffix) in selected.items():
            files, version = validate(project, suffix, compiler, Path(directory))
            if args.compare_ref:
                original = subprocess.check_output(
                    ["git", "show", "--end-of-options", f"{args.compare_ref}:{name}{suffix}"], cwd=ROOT
                )
                verify_archive(BytesIO(original), files)
                print(f"Matched {len(files)} files from {args.compare_ref}:{name}{suffix}")
            version_label = f"-v{version}" if version else ""
            output = args.out / f"{name}{version_label}{suffix}"
            if args.command == "build":
                write_archive(output, files)
                print(f"Built {output}")
            elif args.command == "verify":
                verify_archive(output, files)
                print(f"Verified {output}")


if __name__ == "__main__":
    try:
        main()
    except (ValueError, OSError, KeyError, BadZipFile, subprocess.CalledProcessError) as error:
        sys.exit(f"Error: {error}")
