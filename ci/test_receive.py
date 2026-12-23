"""No network, API key, Windows files or actual game assets required."""
import io
import json
from pathlib import Path
import stat
import tempfile
import unittest
from unittest.mock import patch
from zipfile import ZipFile, ZipInfo

from check import ROOT, ValidationError
from build import sha
import receive as client

COMMIT = "b" * 40


def success():
    repo = dict(owner=dict(id=client.OWNER_ID), id=client.REPO_ID, full_name=client.REPO,
                fork=False, private=False)
    return dict(workflow_id=client.WORKFLOW, path=".github/workflows/roblox.yml", id=700,
                head_sha=COMMIT, head_branch="main", event="push", status="completed", conclusion="success",
                repository=repo, head_repository=dict(repo))


def archive(*, commit=COMMIT, change=None, extra=None):
    data = io.BytesIO()
    with ZipFile(data, "w") as z:
        z.comment = commit.encode()
        prefix = "ch3pasov-cnolm-" + COMMIT + "/"
        z.writestr(prefix, "")
        # The synthetic files are tiny, but follow the real approved names.
        allow = (ROOT/".gitignore").read_bytes()
        files = {name: b"return true" for name in client.allowed(allow) if name.startswith("src/")}
        files.update({p: (ROOT/p).read_bytes() for p in
                      [".gitignore", client.LOCK, "rokit.toml", "default.project.json"]})
        files.update(change or {})
        for path, value in files.items():
            z.writestr(prefix+path, value)
        if extra:
            entry = ZipInfo(prefix + extra)
            entry.external_attr = (stat.S_IFLNK | 0o777) << 16
            z.writestr(entry, "target")
    return data.getvalue()


class Receiver(unittest.TestCase):
    def test_success_for_exact_head(self):
        row = success()
        self.assertEqual(client.select_run(COMMIT, [row]), 700)
        row["event"] = "workflow_dispatch"
        self.assertEqual(client.select_run(COMMIT, [row]), 700)

    def test_no_pr_other_branch_or_unverified_version(self):
        for key, value in (("event", "pull_request"), ("event", "pull_request_target"),
                           ("status", "in_progress"), ("conclusion", "failure"), ("conclusion", "cancelled"),
                           ("path", ".github/workflows/other.yml"), ("workflow_id", 0),
                           ("head_sha", "f"*40), ("head_branch", "other")):
            with self.subTest(key=key, value=value), self.assertRaises(ValidationError):
                client.select_run(COMMIT, [{**success(), key: value}])
        with self.assertRaises(ValidationError):
            client.select_run(COMMIT, [])

    def test_no_forks_transfers_or_missing_identity(self):
        for path, value in (("repository.private", None), ("repository.id", 3),
                            ("repository.fork", True), ("head_repository.fork", True),
                            ("head_repository.full_name", "other/cnolm"),
                            ("head_repository.id", 3), ("repository.owner.id", 3)):
            row = success()
            obj = row
            *keys, last = path.split(".")
            for key in keys:
                obj = obj[key]
            obj[last] = value
            with self.subTest(path=path), self.assertRaises(ValidationError):
                client.select_run(COMMIT, [row])

    def test_only_source_files_leave_zip(self):
        code = client.read_snapshot(archive(change={"ci/receive.py": b"raise RuntimeError()"}), COMMIT)
        self.assertTrue(all(k.startswith("src/") and k.endswith(".luau") for k in code))
        self.assertIn("src/Ride.client.luau", code)

    def test_input_boundaries(self):
        for options in (dict(commit="a"*40), dict(change={client.LOCK: b"{}"}),
                        dict(change={"default.project.json": b"{}"}), dict(change={"rokit.toml": b""}),
                        dict(change={"src/../escape.py": b"pass"}),
                        dict(change={"src/Race/simulation.luau": b""}),
                        dict(extra="src/Race/New.luau")):
            with self.subTest(options=options), self.assertRaises(ValidationError):
                client.read_snapshot(archive(**options), COMMIT)

    def test_cached_copy_requires_both_files(self):
        with tempfile.TemporaryDirectory() as tmp:
            place = Path(tmp)
            (place/"Studio").mkdir()
            (place/client.PLACE).write_bytes(b"one")
            self.assertFalse(client.cached({}, place))
            record = dict(place=sha(b"one"), audio_place=sha(b"two"), commit=COMMIT)
            (place/client.META).write_text(json.dumps(record))
            self.assertFalse(client.cached({"commit": COMMIT}, place))
            (place/client.AUDIO).write_bytes(b"two")
            self.assertTrue(client.cached({"commit": COMMIT}, place))
            self.assertFalse(client.cached({"commit": "other"}, place))
            (place/client.PLACE).write_bytes(b"wrong")
            self.assertFalse(client.cached({"commit": COMMIT}, place))

    @patch.dict("os.environ", {"GITHUB_ACTIONS": "false"})
    @patch("builtins.print", new=lambda *args, **kwargs: None)
    def test_racing_head_preserves_previous_copy(self):
        def assemble(stage, donor, code):
            (stage/"Studio").mkdir()
            (stage/client.PLACE).write_bytes(b"candidate")
            (stage/client.AUDIO).write_bytes(b"candidate2")
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp).resolve()
            donor = root/"donor.rbxl"
            donor.write_bytes(b"donor")
            target = root/"out"
            target.mkdir()
            (target/client.PLACE).write_bytes(b"good")
            runs = json.dumps({"workflow_runs": [success()]}).encode()
            with patch.object(client, "OUT", target), patch.object(client, "assemble", assemble), \
                 patch.object(client, "get", side_effect=[runs, archive()]), \
                 patch.object(client, "head", side_effect=[COMMIT, "a"*40]), \
                 self.assertRaisesRegex(ValidationError, "Main changed"):
                client.receive(donor)
            self.assertEqual((target/client.PLACE).read_bytes(), b"good")
            self.assertEqual(donor.read_bytes(), b"donor")
