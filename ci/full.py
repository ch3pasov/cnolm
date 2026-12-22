"""Rebuild the full local game with a matching local Race folder or full .rbxl."""
import argparse
from concurrent.futures import ThreadPoolExecutor
import json
import os
from pathlib import Path
import re
import subprocess
import sys
from tempfile import TemporaryDirectory

from build import revision, sha, verify_artifact
from check import ROOT, ValidationError, require, run, sources

LOCK = "ci/content.lock.json"
TOOLS = ("default.project.json", "rokit.toml", "tools/build.luau", "tools/routes.luau", LOCK, "ci/content.luau")
SUITES = ("keyboard", "room_keys", "road_slice", "straight_jump", "render_pose")
FIXTURES = SUITES + ("build", "packed", "Rider", "StationRuns")
OUT = ROOT / "build/Full"
MEDIA_NAME = re.compile(r"(?:[A-Za-z0-9_]+/)?[A-Za-z0-9_]+\.(?:luau|txt)")


def validate_lock(data, paths):
    require(type(data) is dict and data, "Empty content lock")
    names = {Path(p).with_suffix("").as_posix().lower() for p in paths if p.startswith("src/")}
    for name, record in data.items():
        require(MEDIA_NAME.fullmatch(name), f"Unexpected media path: {name}")
        key = "src/race/" + name.rsplit(".", 1)[0].lower()
        require(key not in names, f"Content overlaps another file: {name}")
        names.add(key)
        require(isinstance(record, list) and len(record) == 2 and type(record[0]) is int
                and 0 < record[0] < 1_000_000 and isinstance(record[1], str)
                and re.fullmatch(r"[a-f0-9]{64}", record[1]), f"Bad lock entry: {name}")
    return data


def content_lock(paths):
    data = validate_lock(json.loads((ROOT / LOCK).read_bytes()), paths)
    required = ("StoryData/Index.txt", "RaceData/Index.txt", "Notation/Index.txt",
                "TitleData/Index.txt", "LessonData/Index.txt", "LocalData/Index.txt",
                "Training.luau", "Purgatory.luau", "Baroness.luau")
    require(all(name in data for name in required), "Incomplete content lock")
    return data


def local_file(path, record):
    require(path.is_file() and path.resolve() == path and path.stat().st_size == record[0],
            f"Missing, linked or different size: {path.name}")
    data = path.read_bytes()
    require(sha(data) == record[1], f"Content mismatch: {path.name}")
    return data


def copy_inputs(work, paths, media, locked):
    # Never merge the original source directory wholesale into the checkout.
    inputs = [n for n in paths if n.startswith("src/")]
    inputs.extend(TOOLS)
    inputs.extend("tests/" + name + ".luau" for name in FIXTURES)
    require(set(inputs).issubset(paths), "Missing full build input in Git")
    for name in inputs:
        dest = work / name
        dest.parent.mkdir(exist_ok=True, parents=True)
        dest.write_bytes((ROOT / name).read_bytes())
    race = work / "src/Race"
    for folder in {Path(name).parent for name in locked}:
        (race / folder).mkdir(exist_ok=True)
    if media.is_dir():
        for name, record in locked.items():
            (race / name).write_bytes(local_file(media / name, record))
    else:
        require(media.is_file() and media.suffix.lower() == ".rbxl",
                "Provide --media with a full .rbxl or the local src/Race folder")
        run("lune", "run", "ci/content", "extract", str(media), cwd=work)
        # Check independently before the first require of a recovered data module.
        for name, record in locked.items():
            local_file(race / name, record)
    return {name: sha((work / name).read_bytes()) for name in inputs}


def check_drive(work, level, station):
    # The fixture feeds keys through InputModel. It cannot teleport to the goal.
    command = ["lune", "run", "tools/routes", str(level), "-", "0", "-", "test"]
    if station:
        command.extend(["station", "0"])
    run_name = ("station" if station else "course") + str(level)
    result = subprocess.run(command, cwd=work, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
    print(run_name, result.stdout.strip(), flush=True)
    result.check_returncode()
    return run_name, result.stdout.strip()


def build(media, artifact=None, *, all_routes=False):
    require(os.getenv("GITHUB_ACTIONS") != "true", "Full builds are local only")
    paths = sources()
    locked = content_lock(paths)
    stamp = revision()
    release = verify_artifact(artifact, paths) if artifact else None
    require(OUT.resolve() == OUT, "Refusing linked output directory")
    target = OUT / "CNOLM.rbxl"
    require(media != target, "Choose a read-only donor separate from the output")
    OUT.mkdir(exist_ok=True, parents=True)
    with TemporaryDirectory(prefix=".check-", dir=OUT) as temp:
        work = Path(temp)
        snapshot = copy_inputs(work, paths, media, locked)

        def test(name):
            run("lune", "run", "tests/" + name, cwd=work)

        routes = {}
        with ThreadPoolExecutor(max_workers=2) as pool:
            list(pool.map(test, SUITES))
            if all_routes:
                runs = [pool.submit(check_drive, work, i, station)
                        for station in (False, True) for i in range(9)]
                routes = dict(job.result() for job in runs)
        run("lune", "run", "tools/build", "CNOLM.rbxl", cwd=work)
        run("lune", "run", "tests/build", "CNOLM.rbxl", cwd=work)
        run("lune", "run", "ci/content", "verify", "CNOLM.rbxl", cwd=work)
        require(revision() == stamp and sources() == paths and
                all(sha((ROOT/name).read_bytes()) == before for name, before in snapshot.items()),
                "Source changed during build, run again")
        output = work / "CNOLM.rbxl"
        receipt = dict(checkout=stamp, profile="full-local", mediaFiles=len(locked),
                       mediaBytes=sum(pair[0] for pair in locked.values()), mediaLock=snapshot[LOCK],
                       inputs=sha(json.dumps(snapshot, sort_keys=True).encode()), courses=9,
                       sha256=sha(output.read_bytes()), size=output.stat().st_size,
                       verifiedAgainst=release, checks=list(SUITES) + ["build", "content"], routes=routes)
        sidecar = work / "receipt.json"
        sidecar.write_text(json.dumps(receipt, sort_keys=True, indent=2) + "\n")
        os.replace(output, target)
        os.replace(sidecar, OUT / "receipt.json")
        print("Verified full local build", target, receipt["sha256"])
    return receipt


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--media", type=Path, default=ROOT / "src/Race",
                        help="Existing local full .rbxl or the extracted src/Race directory")
    parser.add_argument("--artifact", type=Path, help="Also match all game code to a GitHub Actions artifact")
    parser.add_argument("--all-routes", action="store_true",
                        help="Drive all 9 courses from both quick and campaign starts before saving")
    args = parser.parse_args()
    build(args.media.resolve(), args.artifact, all_routes=args.all_routes)


if __name__ == "__main__":
    try:
        main()
    except ValidationError as exc:
        print("Local build stopped:", exc, file=sys.stderr)
        raise SystemExit(1)
