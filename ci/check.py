"""Run from a clone or an archival working tree without copying private inputs."""
from pathlib import Path
import re
from io import BytesIO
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


def review(name, raw, allow):
    require(name in allow, f"Review and explicitly allow this path: {name}")
    require(len(raw) < 180_000, f"Unexpected file size: {name}")
    require(name.endswith((".py", ".luau", ".json", ".toml", ".md", ".yml"))
            or name in (".gitignore", ".gitattributes"), f"Not a source file: {name}")
    if name.startswith("src/"):
        require(re.fullmatch(r"src/(Race/\w+|Ride\.client|LocalArcade\.server)\.luau", name), name)
        stem = Path(name).stem
        require(stem not in RESERVED and not stem.endswith("Data"), f"Generated content: {name}")
    content = raw.decode("utf-8")
    require(not re.search(r"\x00|/[U]sers/[^\s]+/|/[p]rivate/var/|BEGIN [A-Z ]*PRIVATE KEY-----|"
                          r"(?:github_pat_|gh[oprstu]_)[a-zA-Z0-9_]{28,}|[a-zA-Z0-9_./+=-]{120,}",
                          content), f"Check private or encoded data: {name}")


def allowed(data):
    return {line[2:] for line in data.decode().splitlines() if line.startswith("!/")}


def check_index():
    # Read exactly what git commit would record, including partially staged files.
    # Bound sizes first, before pulling any blobs into memory.
    listing = subprocess.check_output(
        ["git", "ls-files", "-z", "--format=%(objectmode) %(objectsize) %(objectname) %(path)"], cwd=ROOT)
    entries = [row.split(b" ", 3) for row in listing.rstrip(b"\0").split(b"\0")]
    for mode, size, _, name in entries:
        require(mode == b"100644" and size.isdigit() and int(size) < 180_000,
                f"Unexpected staged type or size: {name!r}")
    require(sum(int(row[1]) for row in entries) < 8_000_000, "Unexpected source tree size")
    payload = b"".join(row[2] + b"\n" for row in entries)
    stream = BytesIO(subprocess.check_output(["git", "cat-file", "--batch"], cwd=ROOT, input=payload))
    files = {}
    for _, size, oid, path in entries:
        name = path.decode()
        require(name not in files and stream.readline().split() == [oid, b"blob", size], "Invalid index")
        files[name] = stream.read(int(size))
        require(stream.read(1) == b"\n", "Truncated Git blob")
    allow = allowed(files[".gitignore"])
    for name, raw in files.items():
        review(name, raw, allow)
    print("Checked Git index", len(files), "text files")


def sources():
    checked = subprocess.check_output(["git", "ls-files", "-z"], cwd=ROOT).decode().rstrip("\0").split("\0")
    allow = allowed((ROOT / ".gitignore").read_bytes())
    for name in checked:
        f = ROOT / name
        require(f.is_file() and f.resolve() == f, f"Missing file or symlink: {name}")
        require(f.stat().st_size < 180_000, f"Unexpected file size: {name}")
        review(name, f.read_bytes(), allow)
    return checked


def check():
    check_index()
    paths = sources()
    run("rojo", "--version")
    run("lune", "--version")
    run("lune", "run", "ci/compile", *[n for n in paths if n.endswith(".luau")])
    run("lune", "run", "ci/model_test")
    run("lune", "run", "ci/client_test")
    for suite in ("controls", "frustum", "mobile", "grip_rows", "signal_assets"):
        run("lune", "run", "tests/" + suite)


if __name__ == "__main__":
    check()
