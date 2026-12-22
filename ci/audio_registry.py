"""Deterministic sound references. No media files are needed on the CI runner."""
import json
import re

from check import ROOT, require

PATH = "src/Race/AudioIds.luau"
HEADER = "-- Approved Roblox Audio IDs. Managed by ci/upload_audio.py.\nreturn {\n"
FIRST = ("sfxintro", "sfxarcane")


def catalogue():
    rows = json.loads((ROOT / "ci/audio.lock.json").read_bytes())
    require(len(rows) == len({r["sha256"] for r in rows.values()}) == 41, "Incomplete sound catalogue")
    for key, entry in rows.items():
        require(re.fullmatch(r"[a-zA-Z][a-zA-Z0-9]*", key)
                and re.fullmatch(r"(?:Music|SFX)/[a-zA-Z0-9_-]+\.wav", entry["file"])
                and re.fullmatch(r"[a-f0-9]{64}", entry["sha256"]), "Invalid audio reference")
    return rows


def render(ids):
    rows = catalogue()
    require(set(ids) <= set(rows) and len(set(ids.values())) == len(ids), "Unknown or duplicate sound")
    lines = [HEADER]
    for key, value in sorted(ids.items()):
        require(type(value) is int and 0 < value < 2**53, "Invalid Audio ID")
        lines.append(f'\t{key}="{value}", -- {rows[key]["sha256"]}\n')
    return ("".join(lines) + "}\n").encode()


def parse(data):
    ids = {k: int(v) for k, v in re.findall(r'^\t(\w+)="([1-9]\d{0,15})",', data.decode(), re.M)}
    require(data == render(ids), "Audio IDs do not match the pinned WAV catalogue")
    return ids


def install(files, data):
    ids = parse(data)
    files[PATH[4:]] = data
    # Begin fetching just the two opening cues while the title card loads.
    source = (ROOT / "delivery/Boot.client.luau").read_bytes()
    placeholder = b"local warmClips={}"
    require(source.count(placeholder) == 1, "Missing audio warmup marker")
    values = ",".join(f'{key}="{ids[key]}"' for key in FIRST if key in ids)
    files["Boot.client.luau"] = source.replace(placeholder, b"local warmClips={" + values.encode() + b"}")
