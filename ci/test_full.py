"""Check the source boundary, documentation stills and local build inputs."""
from pathlib import Path
import re
import subprocess
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch

import build
import check
import full
from check import ValidationError, sources


class LocalContent(unittest.TestCase):
    def test_staged_bytes_are_reviewed_even_if_worktree_changed_again(self):
        with TemporaryDirectory() as tmp:
            root = Path(tmp).resolve()
            subprocess.run(["git", "init", "-q"], cwd=root, check=True)
            (root / ".gitignore").write_text("!/.gitignore\n!/candidate.luau\n")
            file = root / "candidate.luau"
            file.write_text("a"*160)
            subprocess.run(["git", "add", ".gitignore", "candidate.luau"], cwd=root, check=True)
            file.write_text("return true")
            with patch.object(check, "ROOT", root):
                self.assertIn("candidate.luau", check.sources())
                with self.assertRaisesRegex(ValidationError, "encoded data"):
                    check.check_index()

    def test_no_generated_modules_binaries_or_private_credentials(self):
        for path, data in [("src/Race/Tomb.luau", b"return {}"), ("src/Race/BodyData.luau", b"return {}"),
                           ("build/file.rbxl", b"synthetic"), ("test.py", bytes([0])),
                           ("test.json", b"ghp_" + b"a"*38), ("test.md", b"-" * 3 + b"BEGIN RSA " + b"PRIVATE KEY-----")]:
            with self.subTest(name=path), self.assertRaises(ValidationError):
                check.review(path, data, {path})

    def test_only_exact_reviewed_documentation_images_are_accepted(self):
        paths = set(sources())
        self.assertEqual(set(check.STILLS), {p for p in paths if p.startswith("docs/images/")})
        for path in check.STILLS:
            raw = (check.ROOT / path).read_bytes()
            with self.subTest(path=path):
                self.assertTrue(raw.startswith(b"\x89PNG\r\n\x1a\n" if path.endswith(".png") else b"\xff\xd8\xff"))
                check.review(path, raw, paths)
                with self.assertRaises(ValidationError):
                    check.review(path, raw + b"extra", paths)
                with self.assertRaises(ValidationError):
                    check.review(path, raw, set())
        for name in ("docs/images/new.jpg", "src/Race/tape.png", "docs/images/../title.jpg"):
            with self.subTest(name=name), self.assertRaises(ValidationError):
                check.review(name, b"not an approved file", {name})

    def test_documentation_uses_tracked_files(self):
        paths = set(sources())
        linked = set()
        for name in (".github/README.md", "docs/porting.md", "docs/releasing.md"):
            self.assertIn(name, paths)
            source = check.ROOT / name
            links = re.findall(r'(?:\]\(|(?:href|src)=")([^)"\s]+)', source.read_text(encoding="utf-8"))
            for link in links:
                if link.startswith(("https://", "#")):
                    continue
                path = (source.parent / link.split("#")[0]).resolve().relative_to(check.ROOT).as_posix()
                self.assertIn(path, paths, f"{name} links to an untracked file: {link}")
                linked.add(path)
        self.assertFalse(set(check.STILLS) - linked, "Remove unused documentation stills")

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
