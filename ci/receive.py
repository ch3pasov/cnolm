"""Bring the verified upstream main revision into a local Studio copy.

This client only makes GitHub GET requests. Downloaded files are data for
the local compiler, never Python, build tools or scripts executed by Lune.
"""
import argparse
import io
import json
import os
from pathlib import Path
import re
import stat
import subprocess
import sys
from tempfile import TemporaryDirectory
from zipfile import ZipFile, BadZipFile

from build import sha
from check import ROOT, ValidationError, allowed, require, review, run
from deploy import REPO, REPO_ID, OWNER_ID, trusted_repository
from full import LOCK, content_lock

WORKFLOW = 463146167
OUT = ROOT / "build/FromGitHub"
HELPERS = ("ci/receive.luau", "ci/content.luau", "tools/sound-place.luau", LOCK, "rokit.toml")
PLACE = "CNOLM.rbxl"
AUDIO = "Studio/CNOLM.rbxl"
META = "check.json"


def get(path):
    # gh handles the user's existing login. Never request or print a token,
    # an artifact download URL, or the body of a failed private request.
    env = dict(os.environ, GH_PROMPT_DISABLED="1", GH_NO_UPDATE_NOTIFIER="1")
    env.pop("GH_DEBUG", None)
    result = subprocess.run(["gh", "api", "--hostname", "github.com", "--method", "GET",
                             f"repos/{REPO}/{path}"], env=env, capture_output=True, timeout=60)
    require(result.returncode == 0, "GitHub read failed. Check gh auth status and repository access.")
    return result.stdout


def head():
    value = json.loads(get("branches/main"))["commit"]["sha"]
    require(re.fullmatch("[0-9a-f]{40}", value), "Invalid Git revision")
    return value


def select_run(commit, runs):
    for row in runs:
        if (row["workflow_id"] != WORKFLOW or row["path"] != ".github/workflows/roblox.yml"
                or row["head_sha"] != commit or row["head_branch"] != "main"
                or row["event"] not in ("push", "workflow_dispatch")
                or row["status"] != "completed" or row["conclusion"] != "success"):
            continue
        require(trusted_repository(row.get("repository")) and trusted_repository(row.get("head_repository")),
                "Unexpected project")
        require(type(row["id"]) is int and row["id"] > 0, "Invalid workflow run")
        return row["id"]
    raise ValidationError("No successful CNOLM run for current main. Check Actions before retrying.")


def read_snapshot(raw, commit):
    # Never extract a zip member by its supplied path. Select small text
    # files only. A new manifest needs the matching local media first.
    require(len(raw) < 10_000_000, "Unexpected source archive size")
    result, seen = {}, set()
    fixed = {LOCK, "default.project.json", "rokit.toml", ".gitignore"}
    with ZipFile(io.BytesIO(raw)) as z:
        require(z.comment == commit.encode(), "GitHub archive commit mismatch")
        prefix = REPO.replace("/", "-") + "-"
        root = z.namelist()[0]
        require(root in (prefix+commit+"/", prefix+commit[:7]+"/"), "Unexpected archive root")
        require(sum(i.file_size for i in z.infolist()) < 8_000_000, "Expanded archive too large")
        for item in z.infolist():
            require(item.filename.startswith(root), "Unexpected archive entry")
            path = item.filename[len(root):]
            if item.is_dir() or (not path.startswith("src/") and path not in fixed):
                continue
            require(not stat.S_ISLNK(item.external_attr >> 16) and item.file_size < 180_000
                    and path.casefold() not in seen, "Unexpected duplicate, link or size")
            seen.add(path.casefold())
            result[path] = z.read(item)
    require(fixed.issubset(result), "Missing project metadata")
    rules = allowed(result.pop(".gitignore"))
    for path in fixed - {".gitignore"}:
        require(result.pop(path) == (ROOT/path).read_bytes(), f"Project inputs changed. Review {path} locally.")
    for path, data in result.items():
        review(path, data, rules)
    require({"src/Ride.client.luau", "src/LocalArcade.server.luau", "src/Race/Simulation.luau",
             "src/Race/CoopClient.luau", "src/Race/CoopMenu.luau", "src/Race/CoopStream.luau",
             "src/Online/Server.luau", "src/Online/Router.luau", "src/Online/Relay.luau",
             "src/Online/Matchmaking.luau"}
            .issubset(result) and len(result) >= 150, "Incomplete game source")
    content_lock(result)
    return result


def cached(record, dest):
    try:
        saved = json.loads((dest/META).read_bytes())
        return (all(saved[k] == v for k, v in record.items())
                and saved["place"] == sha((dest/PLACE).read_bytes())
                and saved["audio_place"] == sha((dest/AUDIO).read_bytes()))
    except (OSError, ValueError, TypeError, KeyError):
        return False


def assemble(work, donor, code):
    for file in HELPERS:
        (work/file).parent.mkdir(parents=True, exist_ok=True)
        (work/file).write_bytes((ROOT/file).read_bytes())
    for name, data in code.items():
        (work/name).parent.mkdir(parents=True, exist_ok=True)
        (work/name).write_bytes(data)
    for path in content_lock(code):
        (work/"src/Race"/path).parent.mkdir(exist_ok=True)
    (work/"Studio").mkdir()
    run("lune", "run", "ci/content", "extract", str(donor), cwd=work)
    run("lune", "run", "ci/receive", str(donor), str(len(code)), cwd=work)
    run("lune", "run", "ci/content", "verify", PLACE, cwd=work)
    run("lune", "run", "tools/sound-place", PLACE, AUDIO, cwd=work)


def receive(donor):
    require(os.getenv("GITHUB_ACTIONS") != "true", "Local Studio only")
    require(OUT.resolve() == OUT and donor.is_file() and donor.suffix.lower() == ".rbxl"
            and OUT not in donor.parents, "Choose a separate local full .rbxl file")
    for path in (PLACE, AUDIO, META):
        require((OUT/path).resolve() == OUT/path, "Linked output not allowed")
    commit = head()
    query = f"actions/workflows/{WORKFLOW}/runs?branch=main&head_sha={commit}&per_page=30"
    success = select_run(commit, json.loads(get(query))["workflow_runs"])
    print(f"https://github.com/{REPO}/actions/runs/{success}  main {commit[:12]}", flush=True)
    files = (*HELPERS, "ci/receive.py", "default.project.json")
    record = dict(commit=commit, run=success, donor=sha(donor.read_bytes()),
                  tools={p: sha((ROOT/p).read_bytes()) for p in files})
    if cached(record, OUT):
        require(head() == commit, "Main changed while checking the game. Run again.")
        print("Already verified", OUT/PLACE)
        return
    code = read_snapshot(get("zipball/" + commit), commit)
    OUT.mkdir(parents=True, exist_ok=True)
    with TemporaryDirectory(prefix=".candidate-", dir=OUT) as folder:
        stage = Path(folder)
        assemble(stage, donor, code)
        require(sha(donor.read_bytes()) == record["donor"], "Local game changed during assembly")
        record.update(place=sha((stage/PLACE).read_bytes()), audio_place=sha((stage/AUDIO).read_bytes()),
                      runtime=len(code), mediaFiles=len(content_lock(code)))
        (stage/META).write_text(json.dumps(record, sort_keys=True, indent=2) + "\n")
        require(head() == commit, "Main changed while preparing the game. Run again.")
        (OUT/"Studio").mkdir(exist_ok=True)
        for path in (PLACE, AUDIO, META):
            os.replace(stage/path, OUT/path)
    print("Verified Studio copy", OUT/PLACE)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--media", type=Path, default=ROOT/"build/CNOLM.rbxl",
                        help="Full local standalone game with its original data and editor preview")
    args = parser.parse_args()
    try:
        receive(args.media.resolve())
    except (ValidationError, subprocess.SubprocessError, BadZipFile, OSError, KeyError,
            ValueError, TypeError, IndexError) as exc:
        print("Could not prepare GitHub version:", exc if isinstance(exc, (ValidationError, OSError))
              else type(exc).__name__, file=sys.stderr)
        raise SystemExit(1)
