"""Check model reuse, the no-upload boundary and the alternate game shell offline."""
import copy
import json
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest

import build
from check import ROOT, ValidationError, sources
import linked
import pack


class ExistingModels(unittest.TestCase):
    def setUp(self):
        self.layout, _ = linked.config()
        self.versions = {item["digest"]: i + 1 for i, item in enumerate(self.layout["packs"])}

    def test_empty_registry_fails_closed(self):
        empty = linked.resolve(self.layout, {})
        self.assertTrue(all(row["version"] is None for row in empty))
        with self.assertRaises(ValidationError):
            linked.linked_files(sources(), self.layout, empty)

    def test_ids_are_unique_and_exact(self):
        first = next(iter(self.versions))
        for bad in ("1", 1.1, 2**53, -1, True, 0, 2):
            with self.assertRaises(ValidationError):
                linked.resolve(self.layout, {**self.versions, first: bad})

    def test_only_modified_bank_needs_registration(self):
        reused = linked.resolve(self.layout, self.versions)
        self.assertTrue(all(item["version"] for item in reused))
        changed = copy.deepcopy(self.layout)
        changed["packs"][3]["digest"] = "f" * 64
        pending = linked.resolve(changed, self.versions)
        self.assertEqual([3], [i for i, item in enumerate(pending) if not item["version"]])
        with self.assertRaises(ValidationError):
            linked.linked_files(sources(), changed, pending)

    def test_one_private_edit_leaves_other_banks_intact(self):
        # Use synthetic values and the production partition function.
        files = {"StoryData/Index.txt": b"story", "RaceData/race5_1.txt": b"track",
                 "TitleData/Page.txt": b"intro", "Notation/Song.txt": b"audio"}

        def make(files):
            with TemporaryDirectory() as path:
                root = Path(path).resolve()
                lock = {}
                for name, blob in files.items():
                    target = root / "src/Race" / name
                    target.parent.mkdir(parents=True, exist_ok=True)
                    target.write_bytes(blob)
                    lock[name] = [len(blob),build.sha(blob)]
                (root / "ci").mkdir()
                (root / "ci/content.lock.json").write_text(json.dumps(lock))
                return pack.layout(root, lock)
        a, b = make(files), make({**files, "TitleData/Page.txt": b"changed"})
        before = {p["digest"]: i+1 for i,p in enumerate(a["packs"])}
        affected = [p["name"] for p in linked.resolve(b, before) if not p["version"]]
        self.assertEqual(affected, ["Title"])

    def test_linked_shell_is_pinned_and_media_free(self):
        paths = sources()
        entries = linked.resolve(self.layout, self.versions)
        files = linked.linked_files(paths,self.layout,entries)
        self.assertFalse(any(k.endswith(".txt") or "Range" in k or "CrashDummy" in k for k in files))
        self.assertTrue(files["Ride.client.luau"].endswith((ROOT / "src/Ride.client.luau").read_bytes()))
        self.assertTrue(all(len(files["Race/" + path]) < 120 for path in self.layout["modules"]))
        changed = copy.deepcopy(entries)
        changed[0]["version"] += 100
        other = linked.linked_files(paths,self.layout,changed)
        self.assertEqual([p for p in files if files[p] != other[p]], ["Server/Versions.luau"])
        self.assertNotEqual(build.digest(files), build.digest(other))

    def test_stale_manifest_refused(self):
        with self.assertRaises(ValidationError):
            linked.validate(self.layout, b"{}")
        bad = copy.deepcopy(self.layout)
        bad["packs"].pop()
        with self.assertRaises(ValidationError):
            linked.validate(bad, (ROOT / "ci/content.lock.json").read_bytes())


if __name__ == "__main__":
    unittest.main()
