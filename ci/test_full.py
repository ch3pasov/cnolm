"""These regressions use only hashes and small synthetic files."""
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch

import build
import full
from check import ValidationError, sources


class LocalContent(unittest.TestCase):
    def test_remote_tree_excludes_every_locked_path(self):
        paths = sources()
        manifest = full.content_lock(paths)
        self.assertFalse({"src/Race/" + name for name in manifest}.intersection(paths))
        fixtures = {"tests/" + name + ".luau" for name in full.FIXTURES}
        self.assertFalse((fixtures | set(full.TOOLS)) - set(paths))
        self.assertGreater(len(manifest), 900)
        # The integration course has stub data interfaces with five overlapping
        # names. None of the original data, even those modules, can be in it.
        cloud = build.range_files(paths)
        overlap = {name for name in manifest if "Race/" + name in cloud}
        self.assertEqual(overlap, {"BodyData.luau", "LessonClips.luau", "ShellData.luau",
                                   "SkeletonData.luau", "SparkData.luau"})
        self.assertTrue(all(build.sha(cloud["Race/" + name]) != manifest[name][1] for name in overlap))
        self.assertFalse(any(n.endswith(".txt") for n in cloud))

    def test_content_cannot_replace_runtime_or_escape_staging(self):
        digest = [3, "a" * 64]
        for mapping in ({"../Ride.client.luau": digest}, {"/evil.txt": digest},
                        {"StoryData/../../overwrite.luau": digest}, {"A\\B.txt": digest},
                        {"a.txt": digest, "A.luau": digest}, {"Controls.txt": digest},
                        {"A.txt": [0, "a" * 64]}, {"A.txt": [16, "bad"]}):
            with self.subTest(path=next(iter(mapping))), self.assertRaises(ValidationError):
                full.validate_lock(mapping, ["src/Race/Controls.luau"])

    def test_wrong_donor_and_corruption(self):
        with TemporaryDirectory() as tmp:
            f = Path(tmp).resolve() / "sample.txt"
            identity = [4, build.sha(b"safe")]
            for data in (None, b"short", b"oops"):
                if data:
                    f.write_bytes(data)
                with self.assertRaises(ValidationError):
                    full.local_file(f, identity)
            f.write_bytes(b"safe")
            self.assertEqual(full.local_file(f, identity), b"safe")
            link = f.with_name("symlink.txt")
            link.symlink_to(f)
            with self.assertRaises(ValidationError):
                full.local_file(link, identity)

    def test_full_build_refuses_hosted_ci(self):
        with patch.dict("os.environ", {"GITHUB_ACTIONS": "true"}), self.assertRaises(ValidationError):
            full.build(Path("unavailable.rbxl"))

    def test_digest_ignores_docs_and_tracks_runtime(self):
        paths = sources()
        files = build.range_files(paths)
        identity = build.digest(files)
        self.assertEqual(identity, build.digest(build.range_files(reversed(paths))))
        self.assertEqual(identity, build.digest(build.range_files([p for p in paths if p.startswith(("src/", "cloud/"))])))
        for changed in ("Race/Chassis.luau", "Race/Controls.luau", "Ride.client.luau",
                        "LocalArcade.server.luau", "RangeClient.client.luau", "project.json"):
            with self.subTest(name=changed):
                self.assertNotEqual(identity, build.digest({**files, changed: files[changed]+b"\n"}))

    def test_duplicate_module_rejected(self):
        with self.assertRaises(ValidationError):
            build.range_files(["src/Race/Range.luau", "cloud/Range.luau"])


if __name__ == "__main__":
    unittest.main()
