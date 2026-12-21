"""Install the two CI binaries from upstream release archives, checked before extraction."""
import hashlib
import io
import os
from pathlib import Path
import platform
import sys
import time
import urllib.request
import zipfile

# Release tags and SHA-256 of each complete Linux x86-64 archive.
TOOLS = (
    ("rojo-rbx/rojo", "7.8.1", "4d451aa970f3c5f2bd28382fab7998c4e4e15c2090ba5dbd59b807d6eeacd863"),
    ("lune-org/lune", "0.10.5", "1fb5dee6a1afa1d300092805c6e660fe06144d29dd68c45cf6956f040667f791"),
)


def download(url):
    for attempt in range(3):
        try:
            with urllib.request.urlopen(url, timeout=45) as response:
                return response.read(64 * 1024 * 1024)
        except OSError:
            if attempt == 2:
                raise
            time.sleep(2 ** attempt)


def install():
    if (sys.platform, platform.machine()) != ("linux", "x86_64"):
        raise SystemExit("This installer is only for the Linux runner. Locally use rokit.toml.")
    folder = Path(os.environ["RUNNER_TEMP"]) / "cnolm-tools"
    folder.mkdir(exist_ok=True)
    pins = Path("rokit.toml").read_text().splitlines()
    for repo, tag, sha in TOOLS:
        name = repo.split("/")[-1]
        if f'{name} = "{repo}@{tag}"' not in pins:
            raise SystemExit(f"Update CI checksums for {name}")
        archive = download(f"https://github.com/{repo}/releases/download/v{tag}/{name}-{tag}-linux-x86_64.zip")
        if hashlib.sha256(archive).hexdigest() != sha:
            raise SystemExit(f"Unexpected digest for {name}")
        with zipfile.ZipFile(io.BytesIO(archive)) as files:
            binary = files.read(name)
        path = folder / name
        path.write_bytes(binary)
        path.chmod(0o755)
        print(f"Verified {name} {tag}")
    with open(os.environ["GITHUB_PATH"], "a") as out:
        print(folder, file=out)


if __name__ == "__main__":
    install()
