"""Produce a media-free place from an explicit list of tracked program files."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
from tempfile import TemporaryDirectory

from check import ROOT, sources, require, run
import linked

OUT = ROOT / "build/Cloud"
PLACE = 94537388263215
UNIVERSE = 10792381597
PROFILE = linked.PROFILE


def sha(data):
    return hashlib.sha256(data).hexdigest()


def bundle(files):
    if PROFILE == "linked":
        layout, entries = linked.config()
        return linked.linked_files(files, layout, entries)
    return range_files(files)


def range_files(files):
    staged = {}
    for name in sorted(files):
        if name.startswith("src/"):
            target = name[4:]
            require(target not in staged, "Duplicate module " + name)
            staged[target] = (ROOT / name).read_bytes()
        elif name.startswith("cloud/"):
            target = name[6:]
            if target not in {"RangeClient.client.luau", "project.json"}:
                require(target.endswith(".luau"), target)
                target = "Race/" + target
            require(target not in staged, "Duplicate module " + name)
            staged[target] = (ROOT / name).read_bytes()

    # These data interfaces are only bound in the integration scene.
    # The archival tree keeps the actual input files outside Git.
    for key, value in {
        "BodyData": "dummy", "SkeletonData": "dummy.skeleton",
        "ShellData": "dummy.shells", "LessonClips": "{zones={}, clips={}}",
        "SparkData": "{}",
    }.items():
        path = f"Race/{key}.luau"
        require(path not in staged, path)
        header = 'local dummy=if game then require(script.Parent.CrashDummy) else require("./CrashDummy")\n'
        staged[path] = ((header if value.startswith("dummy") else "") + "return " + value + "\n").encode()
    return staged


def digest(files):
    # Exclude commit ID, timestamps, tests and Markdown. Rojo object IDs alone
    # must not trigger a deployment or hide a content rollback.
    items = {name: sha(data) for name, data in files.items()}
    items["rokit.toml"] = sha((ROOT / "rokit.toml").read_bytes())
    return sha(json.dumps(items, sort_keys=True, separators=(",", ":")).encode())


def prepare(work, files, revision, content, *, profile=PROFILE):
    project = json.loads(files["project.json"])
    storage = project["tree"]["ReplicatedStorage"]
    storage["CNOLMRelease"] = {
        "$className": "StringValue", "$properties": {"Value": revision},
        "$attributes": {"Fingerprint": content, "Profile": profile},
    }
    for name, data in files.items():
        if name == "project.json":
            continue
        dest = work / name
        dest.parent.mkdir(exist_ok=True, parents=True)
        dest.write_bytes(data)
    (work / "cloud.project.json").write_text(json.dumps(project))
    (work / "rokit.toml").write_bytes((ROOT / "rokit.toml").read_bytes())
    (work / "range_test.luau").write_bytes((ROOT / "ci/range_test.luau").read_bytes())


def candidate(folder, revision, fingerprint):
    record = json.loads((folder / "receipt.json").read_bytes())
    file = folder / "CNOLM.rbxl"
    require(not file.is_symlink() and 10000 < file.stat().st_size < 5 * 1024 * 1024, "Unexpected binary size")
    data = file.read_bytes()
    require(data.startswith(b"<roblox!\x89\xff\r\n\x1a\n"), "Expected a binary Roblox place")
    require(record == dict(commit=revision, content=fingerprint, profile=PROFILE, place=PLACE,
                           universe=UNIVERSE, sha256=sha(data), size=len(data)), "Artifact mismatch")
    return record, data


def revision():
    commit = subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=ROOT, text=True).strip()
    require(re.fullmatch("[a-f0-9]{40}", commit), "Invalid commit")
    changes = subprocess.run(["git", "diff", "--quiet", "HEAD", "--", "."], cwd=ROOT)
    require(changes.returncode in (0, 1), "Cannot inspect Git worktree")
    if os.getenv("GITHUB_ACTIONS") == "true":
        require(commit == os.environ["GITHUB_SHA"] and not changes.returncode, "Unexpected checkout")
    return commit if not changes.returncode else "local-" + commit


def inspect_binary(work, revision, content, *, profile=PROFILE):
    (work / "verify_place.luau").write_bytes((ROOT / "ci/verify_place.luau").read_bytes())
    run("lune", "run", "verify_place", revision, content, profile, cwd=work)


def verify_artifact(folder, paths):
    """Offline consistency check. Obtain the artifact from a trusted Actions run."""
    files = bundle(paths)
    fingerprint = digest(files)
    revision = json.loads((folder / "receipt.json").read_bytes())["commit"]
    require(isinstance(revision, str) and re.fullmatch(r"[a-f0-9]{40}", revision), "Invalid release commit")
    record, place = candidate(folder, revision, fingerprint)
    with TemporaryDirectory(prefix="cnolm-check-") as dest:
        work = Path(dest)
        prepare(work, files, revision, fingerprint)
        (work / "CNOLM.rbxl").write_bytes(place)
        inspect_binary(work, revision, fingerprint)
    print("Matched Actions binary to checkout", revision, record["sha256"])
    return record


def practice(paths, commit, destination=None):
    """Run the same local course in CI and Studio, outside the release directory."""
    files = range_files(paths)
    fingerprint = digest(files)
    with TemporaryDirectory(prefix="cnolm-practice-") as stage:
        work = Path(stage)
        prepare(work, files, commit, fingerprint, profile="range")
        run("lune", "run", "range_test", cwd=work)
        run("rojo", "build", "cloud.project.json", "-o", "CNOLM.rbxl", cwd=work)
        inspect_binary(work, commit, fingerprint, profile="range")
        if destination is not None:
            require(destination.resolve() == destination, "Unexpected practice output link")
            destination.parent.mkdir(parents=True, exist_ok=True)
            destination.write_bytes((work / "CNOLM.rbxl").read_bytes())
            print("Open in Roblox Studio and press Play:", destination)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--verify", type=Path, help="Check a downloaded Actions artifact instead of building")
    mode.add_argument("--practice", action="store_true",
                      help="Build the self-contained Studio test track without campaign assets")
    args = parser.parse_args()
    paths = sources()
    if args.practice:
        practice(paths, revision(), ROOT / "build/Practice/CNOLM-Practice.rbxl")
        return
    if args.verify:
        verify_artifact(args.verify, paths)
        return
    # Compile the real loader and all typed readers in a disposable folder,
    # even before the private models have approved Roblox version IDs.
    if PROFILE == "range":
        layout, entries = linked.config()
        shell = linked.linked_files(paths, layout, entries, offline=True)
        with TemporaryDirectory(prefix="cnolm-dry-run-") as stage:
            check = Path(stage)
            prepare(check, shell, "offline", digest(shell), profile="linked")
            run("rojo", "build", "cloud.project.json", "-o", "CNOLM.rbxl", cwd=check)
            inspect_binary(check, "offline", digest(shell), profile="linked")
    files = bundle(paths)
    content = digest(files)
    commit = revision()
    with TemporaryDirectory(prefix="cnolm-cloud-") as dest:
        work = Path(dest)
        prepare(work, files, commit, content)
        if PROFILE == "range":
            run("lune", "run", "range_test", cwd=work)
        else:
            practice(paths, commit)
        run("rojo", "build", "cloud.project.json", "-o", "CNOLM.rbxl", cwd=work)
        inspect_binary(work, commit, content)
        place = (work / "CNOLM.rbxl").read_bytes()
        require(place.startswith(b"<roblox!\x89\xff\r\n\x1a\n") and 10000 < len(place) < 5*1024*1024,
                "Unexpected format or private content in code-only place")
        receipt = dict(commit=commit, content=content, profile=PROFILE, place=PLACE, universe=UNIVERSE,
                       sha256=sha(place), size=len(place))
        OUT.mkdir(exist_ok=True, parents=True)
        (OUT / "CNOLM.rbxl").write_bytes(place)
        (OUT / "receipt.json").write_text(json.dumps(receipt, indent=2, sort_keys=True)+"\n")
        print("Verified code-only candidate", len(place), "bytes", content)


if __name__ == "__main__":
    main()
