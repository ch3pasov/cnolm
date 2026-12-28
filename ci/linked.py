"""Resolve checked content by version ID or by immutable model ID plus digest."""
from hashlib import sha256
import json
import re
import audio_registry
from check import ROOT, require

VERSIONS = "ci/versions.json"
LAYOUT = "ci/models.lock.json"
PROFILE = json.loads((ROOT / VERSIONS).read_bytes())["profile"]
require(PROFILE in {"range", "linked"}, "Unknown release profile")


def category(file):
    # Stable boundaries: changing a road chunk must not repack a single title page.
    folder, _, name = file.partition("/")
    if file.endswith(".luau"):
        return "Tables"
    if folder == "RaceData":
        match = re.match(r"race(\d+)_", name)
        if not match:
            return "Surfaces"
        return "Routes0to4" if int(match[1]) <= 4 else "Routes5to8"
    if folder == "StoryData":
        return "StoryAtoM" if name[0].upper() <= "M" else "StoryNtoZ"
    if folder == "TitleData":
        return "Title"
    return "Effects"


def validate(layout, source):
    require(layout["format"] == 1 and layout["source"] == sha256(source).hexdigest(),
            "Model lock does not match the local content manifest")
    files = json.loads(source)
    pages = layout["modules"]
    require(set(pages) == {f for f in files if f.endswith(".luau")}, "Wrong data module list")
    counts = {}
    for key in files:
        group = category(key)
        n = pages.get(key, 1)
        require(type(n) is int and 1 <= n <= 20, "Bad page count")
        counts[group] = counts.get(group, 0) + n
    seen = set()
    for item in layout["packs"]:
        name = item["name"]
        digest = item["digest"]
        require(name in counts and item["count"] == counts.pop(name), "Wrong bank size")
        require(re.fullmatch("[a-f0-9]{64}", digest) and digest not in seen, "Bad digest")
        seen.add(digest)
    require(not counts, "Missing content banks")


def resolve(layout, registry, assets=None):
    # The key is a hash of the page names and values, not of Roblox serialization.
    # Keep old mappings for rollbacks. Ignore duplicates only if the bytes agree.
    if assets is None:
        assets = {}
    for mapping in (registry, assets):
        require(isinstance(mapping, dict), "Invalid model registry")
        for digest, identifier in mapping.items():
            require(re.fullmatch("[a-f0-9]{64}", digest) and type(identifier) is int
                    and 0 < identifier < 2**53, "Use a positive Roblox ID exactly representable by Luau")
        require(len(set(mapping.values())) == len(mapping), "Different banks share one Roblox ID")
    require(not set(registry).intersection(assets), "Ambiguous asset and version ID")
    return [{**item, "version": registry.get(item["digest"]), "asset": assets.get(item["digest"])}
            for item in layout["packs"]]


def config(*, allow_missing=False):
    lock = json.loads((ROOT / LAYOUT).read_bytes())
    validate(lock, (ROOT / "ci/content.lock.json").read_bytes())
    config = json.loads((ROOT / VERSIONS).read_bytes())
    require(set(config) in ({"profile", "versions"}, {"profile", "versions", "assets"})
            and config["profile"] == PROFILE and isinstance(config.get("assets", {}), dict),
            "Bad model configuration")
    entries = resolve(lock, config["versions"], config.get("assets"))
    if PROFILE == "linked" and not allow_missing:
        require(all(p["version"] or p["asset"] for p in entries), "Incomplete linked release")
    return lock, entries


def linked_files(paths, layout, entries, *, offline=False):
    """Build only readers, server code and numeric references to existing models."""
    staged = {n[4:]: (ROOT / n).read_bytes() for n in paths if n.startswith("src/")}
    server = "Server/"
    staged["Boot.client.luau"] = (ROOT / "delivery/Boot.client.luau").read_bytes()
    if audio_registry.PATH[4:] in staged:
        audio_registry.install(staged, staged[audio_registry.PATH[4:]])
    staged["Race/Decode.luau"] = (ROOT / "delivery/Decode.luau").read_bytes()
    for filename in ("Mount.luau", "TapeSign.luau", "Load.server.luau"):
        staged[server + filename] = (ROOT / "delivery" / filename).read_bytes()
    staged["Ride.client.luau"] = (ROOT / "delivery/Gate.luau").read_bytes() + b"\n" + staged["Ride.client.luau"]
    versions = ["return {"]
    for item in entries:
        # Open Cloud revisionId is a per-asset counter. It is NOT the global
        # AssetVersionId that InsertService:LoadAssetVersion expects.
        field = "asset" if not offline and item.get("asset") else "version"
        identifier = 0 if offline else item.get(field)
        require(offline or identifier, "All models must already be registered")
        versions.append('  {name="%s", count=%d, digest="%s", %s=%d},' %
                        (item["name"], item["count"], item["digest"], field, identifier))
    versions.append("}\n")
    staged[server + "Versions.luau"] = "\n".join(versions).encode()
    for file, n in layout["modules"].items():
        dest = "Race/" + file
        require(dest not in staged, "Data shadows runtime: " + file)
        base = "script.Parent.Parent" if "/" in file else "script.Parent"
        staged[dest] = f"return require({base}.Decode).module(script,{n})\n".encode()
    project = json.loads((ROOT / "default.project.json").read_bytes())
    tree = project["tree"]
    tree["ReplicatedFirst"] = {"Boot": {"$path": "Boot.client.luau"}}
    tree["ReplicatedStorage"] = {"$className": "ReplicatedStorage"}
    tree["ServerStorage"] = {"Race": {"$path": "Race"}}
    tree["ServerScriptService"] = {
        "LocalArcade": {"$path": "LocalArcade.server.luau"}, "Content": {"$path": "Server"},
        "Online": {"$path": "Online"}}
    tree["StarterPlayer"]["StarterPlayerScripts"]["Ride"]["$path"] = "Ride.client.luau"
    staged["project.json"] = json.dumps(project, sort_keys=True).encode()
    return staged
