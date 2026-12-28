"""Run from a clone or an archival working tree without copying private inputs."""
from hashlib import sha256
from pathlib import Path
import re
from io import BytesIO
import subprocess

ROOT = Path(__file__).resolve().parents[1]
RESERVED = set("Baroness Distance Empathy Millennial Purgatory Relief Snake Tomb Training LessonClips".split())
# Only the reviewed documentation stills may cross the text-only boundary.
# Match both the path and the exact bytes, including any image metadata.
STILLS = {
    "docs/images/first-letter.png": "a9ce0195285e588f4b10eedcbad939c220c0dcfbc96dfe0f69e8a61a56da6c8d",
    "docs/images/flight.jpg": "af4e925b3a68b6bdf4b7bbc0ecc493b2f1e59ade7c9bfc6f6814b87ac33e080f",
    "docs/images/lounge.jpg": "7fe405304b7772b2cd8514bc63f264361027d756dd146b357150e024832d67a6",
    "docs/images/roblox.png": "93819364714438cadfdd57f77ec70fe092a36ae0f3f976f4e286914c551ec519",
    "docs/images/tape.png": "c85b76622f1229273c539513b3b0aad56b68c28f356a9d7ee986c94e2ee611fa",
    "docs/images/the-bar.jpg": "109950c467d8ef9edead685993c1210d73f37d56d4c2d7b64439515f5fd8d936",
    "docs/images/the-jump.jpg": "cca9f79da8b2507c4e0e8780026c2ebceaa95d8b492cfd1bade906de3a395821",
    "docs/images/the-station.jpg": "8a271b8798334c70b3c16bcab09221f95fc559318c0f15d9c995d9279a73e7b5",
    "docs/images/title.jpg": "c3a884e3639d3d718390c105a64cbb55cb01f392a4a13f71f1b1f12cbaf4e4ca",
    "docs/images/vape.png": "c8beee6dbf164e8930c86cbc24647b53017164b56e8172c180def7c63de9c893",
    "docs/images/wine.png": "cda1558eacc15ccb2eab519ff03467c340cbf29cff402d50d34bc3259e3a8294",
}


def run(*cmd, cwd=ROOT):
    print("+", *cmd[:3], flush=True)
    subprocess.run(cmd, cwd=cwd, check=True)


class ValidationError(ValueError):
    """A safe, local validation message, with no remote response content."""


def require(condition, message):
    if not condition:
        raise ValidationError(message)


def size_limit(name):
    return 600_000 if name in STILLS else 180_000


def review(name, raw, allow):
    require(name in allow, f"Review and explicitly allow this path: {name}")
    require(len(raw) < size_limit(name), f"Unexpected file size: {name}")
    if name in STILLS:
        require(sha256(raw).hexdigest() == STILLS[name], f"Unreviewed documentation image: {name}")
        return
    require(name.endswith((".py", ".luau", ".json", ".toml", ".md", ".yml"))
            or name in (".gitignore", ".gitattributes"), f"Not a source file: {name}")
    if name.startswith("src/"):
        require(re.fullmatch(r"src/((Race|Online)/\w+|Ride\.client|LocalArcade\.server)\.luau", name), name)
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
        require(mode == b"100644" and size.isdigit() and int(size) < size_limit(name.decode()),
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
    print("Checked Git index", len(files), "files")


def sources():
    checked = subprocess.check_output(["git", "ls-files", "-z"], cwd=ROOT).decode().rstrip("\0").split("\0")
    allow = allowed((ROOT / ".gitignore").read_bytes())
    for name in checked:
        f = ROOT / name
        require(f.is_file() and f.resolve() == f, f"Missing file or symlink: {name}")
        require(f.stat().st_size < size_limit(name), f"Unexpected file size: {name}")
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
    for suite in ("controls", "frustum", "mobile", "phone_ui", "wardrobe", "grip_rows", "signal_assets",
                  "coop", "coop_link"):
        run("lune", "run", "tests/" + suite)


if __name__ == "__main__":
    check()
