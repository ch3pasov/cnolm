"""Produce a media-free place from an explicit list of tracked program files."""
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
from tempfile import TemporaryDirectory

from check import ROOT, sources, require, run

OUT = ROOT / "build/Cloud"
PLACE = 94537388263215
UNIVERSE = 10792381597
PROFILE = "range"


def sha(data):
    return hashlib.sha256(data).hexdigest()


def bundle(files):
    staged = {}
    for name in files:
        if name.startswith("src/"):
            staged[name[4:]] = (ROOT / name).read_bytes()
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


def prepare(work, files, revision, content):
    project = json.loads(files["project.json"])
    storage = project["tree"]["ReplicatedStorage"]
    storage["CNOLMRelease"] = {
        "$className": "StringValue", "$properties": {"Value": revision},
        "$attributes": {"Fingerprint": content, "Profile": PROFILE},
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


def main():
    files = bundle(sources())
    content = digest(files)
    revision = subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=ROOT, text=True).strip()
    require(re.fullmatch("[a-f0-9]{40}", revision), "Invalid commit")
    if os.getenv("GITHUB_ACTIONS") == "true":
        require(revision == os.environ["GITHUB_SHA"], "Unexpected checkout")
        run("git", "diff", "--exit-code", "--quiet", "HEAD", "--", ".")
    with TemporaryDirectory(prefix="cnolm-cloud-") as dest:
        work = Path(dest)
        prepare(work, files, revision, content)
        run("lune", "run", "range_test", cwd=work)
        run("rojo", "build", "cloud.project.json", "-o", "CNOLM.rbxl", cwd=work)
        (work / "verify_place.luau").write_bytes((ROOT / "ci/verify_place.luau").read_bytes())
        run("lune", "run", "verify_place", revision, content, cwd=work)
        place = (work / "CNOLM.rbxl").read_bytes()
        require(place.startswith(b"<roblox!\x89\xff\r\n\x1a\n") and 10000 < len(place) < 5*1024*1024,
                "Unexpected format or private content in code-only place")
        receipt = dict(commit=revision, content=content, profile=PROFILE, place=PLACE, universe=UNIVERSE,
                       sha256=sha(place), size=len(place))
        OUT.mkdir(exist_ok=True, parents=True)
        (OUT / "CNOLM.rbxl").write_bytes(place)
        (OUT / "receipt.json").write_text(json.dumps(receipt, indent=2, sort_keys=True)+"\n")
        print("Verified private candidate", len(place), "bytes", content)


if __name__ == "__main__":
    main()
