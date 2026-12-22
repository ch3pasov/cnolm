"""Create local data-only models, validate every value and list missing versions. No uploads."""
import argparse
import base64
from collections import defaultdict
import json
import os
from pathlib import Path
from tempfile import TemporaryDirectory

import build
from check import ROOT, require, run, sources
import full
import linked

OUTPUT = ROOT / "build/Content"
PAGE = 135000


def layout(work, locked):
    groups = defaultdict(dict)
    parts = {}
    for name in sorted(locked):
        key = name.replace("/", "__")
        require("__" not in name, "Unsupported content name")
        pages = groups[linked.category(name)]
        if name.endswith(".txt"):
            pages[key] = full.local_file(work / "src/Race" / name, locked[name])
        else:
            data = (work / "encoded" / (key + ".bin")).read_bytes()
            parts[name] = (len(data) + PAGE - 1) // PAGE
            for i in range(parts[name]):
                pages[f"{key}@{i+1}"] = base64.b64encode(data[i*PAGE:(i+1)*PAGE])
    packs = []
    for name, mapping in sorted(groups.items()):
        folder = work / "pages" / name
        folder.mkdir(parents=True)
        lines = []
        for key, chunk in sorted(mapping.items()):
            require(0 < len(chunk) <= 190000, "Unsupported content length " + key)
            (folder / key).write_bytes(chunk)
            lines.append(f"{key} {build.sha(chunk)}\n")
        packs.append(dict(name=name, count=len(lines), digest=build.sha("".join(lines).encode())))
    source = (work / full.LOCK).read_bytes()
    result = dict(format=1, source=build.sha(source), packs=packs, modules=parts)
    linked.validate(result, source)
    return result


def create(media):
    require(os.getenv("GITHUB_ACTIONS") != "true", "Only run on local, approved inputs")
    paths = sources()
    locked = full.content_lock(paths)
    require(OUTPUT.resolve() == OUTPUT, "Cannot use a linked output directory")
    OUTPUT.mkdir(exist_ok=True, parents=True)
    with TemporaryDirectory(prefix=".pack-", dir=OUTPUT) as temp:
        work = Path(temp)
        full.copy_inputs(work, paths, media, locked)
        for path in ("ci/encode.luau", "ci/models.luau", "ci/load_test.luau", "delivery/Gate.luau",
                     "delivery/Mount.luau", "delivery/Decode.luau"):
            dest = work / path
            dest.parent.mkdir(exist_ok=True, parents=True)
            dest.write_bytes((ROOT / path).read_bytes())
        (work / "encoded").mkdir()
        (work / "models").mkdir()
        run("lune", "run", "ci/encode", cwd=work)
        spec = layout(work, locked)
        (work / "layout.json").write_text(json.dumps(spec, indent=2, sort_keys=True)+"\n")
        registry = json.loads((ROOT / linked.VERSIONS).read_bytes())
        entries = linked.resolve(spec, registry["versions"], registry.get("assets"))
        shell = linked.linked_files(paths, spec, entries, offline=True)
        preview = work / "preview"
        preview.mkdir()
        build.prepare(preview, shell, "local-model-validation", build.digest(shell), profile="linked")
        run("rojo", "build", "cloud.project.json", "-o", "CNOLM.rbxl", cwd=preview)
        build.inspect_binary(preview, "local-model-validation", build.digest(shell), profile="linked")
        os.replace(preview / "CNOLM.rbxl", work / "CNOLM.rbxl")
        run("lune", "run", "ci/models", cwd=work)
        run("lune", "run", "ci/load_test", cwd=work)
        records = []
        for entry in entries:
            file = work / "models" / (entry["name"] + ".rbxm")
            require(0 < file.stat().st_size < 20_000_000, f"Model too large: {file.name}")
            filename = file.stem + "-" + entry["digest"][:16] + ".rbxm"
            state = "reuse" if entry["version"] or entry["asset"] else "unregistered"
            records.append({**entry, "file": filename, "state": state,
                            "size": file.stat().st_size, "sha256": build.sha(file.read_bytes())})
        for item in records:
            file = work / "models" / (item["name"] + ".rbxm")
            dest = OUTPUT / item["file"]
            if dest.exists():
                require(not dest.is_symlink() and build.sha(dest.read_bytes()) == item["sha256"],
                        "A different local file already exists: " + dest.name)
            else:
                os.replace(file, dest)
            print(item["name"], item["size"], item["state"])
        (work / "plan.json").write_text(json.dumps(records, indent=2, sort_keys=True)+"\n")
        os.replace(work / "layout.json", OUTPUT / "models.lock.json")
        os.replace(work / "plan.json", OUTPUT / "plan.json")
        print("Checked all local banks. Nothing uploaded.")
        require(json.loads((ROOT / linked.LAYOUT).read_bytes()) == spec,
                "Review build/Content/models.lock.json against the committed lock before reuse")
        return records


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--media", type=Path, default=ROOT / "src/Race",
                        help="Local source folder or full .rbxl")
    create(parser.parse_args().media.resolve())
