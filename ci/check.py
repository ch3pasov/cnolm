"""Run from a clone or an archival working tree without copying private inputs."""
from pathlib import Path
import re
import subprocess

ROOT = Path(__file__).resolve().parents[1]
RESERVED = set("Baroness Distance Empathy Millennial Purgatory Relief Snake Tomb Training LessonClips".split())


def run(*cmd, cwd=ROOT):
    print("+", *cmd[:3], flush=True)
    subprocess.run(cmd, cwd=cwd, check=True)


class ValidationError(ValueError):
    """A safe, local validation message, with no remote response content."""


def require(condition, message):
    if not condition:
        raise ValidationError(message)


def sources():
    checked = subprocess.check_output(["git", "ls-files", "-z"], cwd=ROOT).decode().rstrip("\0").split("\0")
    allow = {line[2:] for line in (ROOT / ".gitignore").read_text().splitlines() if line.startswith("!/")}
    for name in checked:
        f = ROOT / name
        require(f.is_file() and f.resolve() == f, f"Missing file or symlink: {name}")
        require(len(f.read_bytes()) < 180_000, f"Unexpected file size: {name}")
        if name.startswith(("ci/", "cloud/")):
            require(re.fullmatch(r"(ci/\w+\.(py|luau)|cloud/[A-Za-z0-9_.-]+\.(luau|json))", name), name)
        else:
            require(name in allow, f"Review and explicitly allow this path: {name}")
        if name.startswith("src/"):
            require(re.fullmatch(r"src/(Race/\w+|Ride\.client|LocalArcade\.server)\.luau", name), name)
            require(f.stem not in RESERVED and not f.stem.endswith("Data"), f"Generated content: {name}")
        content = f.read_text(encoding="utf-8")
        require(not re.search(r"\x00|/[U]sers/[^\s]+/|/[p]rivate/var/|BEGIN [A-Z ]*PRIVATE KEY-----|(?:github_pat_|gh[oprstu]_)[a-zA-Z0-9_]{28,}", content), f"Check private data: {name}")
    return checked


def check():
    paths = sources()
    run("rojo", "--version")
    run("lune", "--version")
    run("lune", "run", "ci/compile", *[n for n in paths if n.endswith(".luau")])
    for suite in ("controls", "frustum", "mobile", "grip_rows"):
        run("lune", "run", "tests/" + suite)


if __name__ == "__main__":
    check()
