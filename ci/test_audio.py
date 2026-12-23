"""Offline sound catalogue, provenance, duplicate and interruption tests."""
from contextlib import redirect_stdout
from email.parser import BytesParser
from email.policy import default
from io import BytesIO, StringIO
import json
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch
import wave

import assets
import audio_registry as registry
from build import sha
from check import ValidationError
import roblox
from test_publish import Cloud
import upload_audio as audio


class AudioAPI(Cloud):
    def create(self, item, folder):
        op = super().create(item, folder)
        self.models[90000 + self.writes].update(audio.metadata(item))
        return op


class Recordings(unittest.TestCase):
    def setUp(self):
        temp = TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name).resolve()
        self.path = self.root / "audio.json"
        self.journal = audio.AudioJournal(self.path)
        self.api = AudioAPI()
        self.items = audio.plan()
        self.muted = redirect_stdout(StringIO())
        self.muted.__enter__()
        self.addCleanup(self.muted.__exit__, None, None, None)

    def register(self, current=None, **kwargs):
        with patch.object(audio.AudioJournal, "validate_file"):
            return audio.register(self.api, audio.AudioJournal(self.path), self.items, current or {},
                                  wait=0, **kwargs)

    def test_41_cues_resume_and_reuse(self):
        ids = self.register()
        self.assertEqual(len(ids), 41)
        self.assertEqual(self.api.writes, 41)
        self.assertEqual(self.register(), ids)
        self.assertEqual(self.register(ids), ids)
        self.assertEqual(self.api.writes, 41)
        self.assertEqual(registry.parse(registry.render(ids)), ids)
        self.assertNotIn("models", json.loads(self.path.read_bytes()))
        with self.assertRaises(ValidationError):
            assets.Journal(self.path)

    def test_lost_operation_resume_quota_and_approved_only(self):
        self.api.lost = True
        with self.assertRaises(TimeoutError):
            self.register()
        self.assertEqual(self.api.writes, 1)
        with self.assertRaises(TimeoutError):
            self.register(approved_only=True)
        self.assertEqual(audio.AudioJournal(self.path).find(self.items[0])["state"], "pending")
        self.assertEqual(self.api.writes, 1)
        self.api.lost = False
        with patch.object(self.api, "create", side_effect=roblox.RemoteError(roblox.HOST, 429)):
            self.assertEqual(self.register(), {"sfxintro": 90001})
        self.assertEqual(self.register(approved_only=True), {"sfxintro": 90001})
        self.assertEqual(len(self.register()), 41)
        self.assertEqual(self.api.writes, 41)

    def test_approved_only_finishes_acknowledged_operations_without_post_or_wait(self):
        # An interruption between receiving the operation and learning the ID
        # must not force the owner to start a new batch to collect this clip.
        first, second = self.items[:2]
        for item in (first, second):
            op = self.api.create(item, self.root)
            self.journal.note(item, state="pending", operation=op["path"])
        get = self.api.get

        def running(path):
            if path == "/assets/v1/operations/90001":
                return {"path": "operations/90001", "done": False}
            return get(path)

        with patch.object(self.api, "create", side_effect=AssertionError("unexpected upload")), \
                patch("assets.time.sleep", side_effect=AssertionError("unexpected wait")):
            with patch.object(self.api, "get", side_effect=running) as reads:
                partial = self.register(approved_only=True)
                self.assertEqual(partial, {second["name"]: 90002})
                paths = [call.args[0] for call in reads.call_args_list]
                self.assertEqual(paths.count("/assets/v1/operations/90001"), 1)
            self.assertEqual(audio.AudioJournal(self.path).find(first)["state"], "pending")
            self.api.moderation = "Reviewing"
            self.assertEqual(self.register(partial, approved_only=True), partial)
            self.assertEqual(audio.AudioJournal(self.path).find(first)["state"], "created")
            self.api.moderation = "Approved"
            ready = self.register(partial, approved_only=True)
            self.assertEqual(ready, {first["name"]: 90001, second["name"]: 90002})
            self.assertEqual(self.register(ready, approved_only=True), ready)
        self.assertEqual(len(self.register(ready)), 41)
        self.assertEqual(self.api.writes, 41)

    def test_quota_after_ten_releases_only_accepted_then_resumes(self):
        create = self.api.create

        def limited(item, folder):
            if self.api.writes >= 10:
                raise roblox.RemoteError(roblox.HOST, 429)
            return create(item, folder)

        with patch.object(self.api, "create", side_effect=limited) as requests:
            partial = self.register()
            self.assertEqual(requests.call_count, 11)
            self.assertEqual(partial, {i["name"]: 90001+n for n, i in enumerate(self.items[:10])})
            self.assertEqual(self.register(partial, approved_only=True), partial)
            self.assertEqual(requests.call_count, 11)
        self.assertEqual(len(self.register(partial)), 41)
        self.assertEqual(self.api.writes, 41)

    def test_quota_without_any_upload_is_an_error(self):
        with patch.object(self.api, "create", side_effect=roblox.RemoteError(roblox.HOST, 429)) as requests:
            with self.assertRaises(roblox.RemoteError):
                self.register()
            self.assertEqual(requests.call_count, 1)
        self.assertEqual(self.register(approved_only=True), {})

    def test_limit_still_checks_older_files_and_waits_for_moderation(self):
        existing = self.items[3]
        op = self.api.create(existing, self.root)
        self.journal.note(existing, state="pending", operation=op["path"])
        self.api.moderation = "Reviewing"
        with patch.object(self.api, "create", side_effect=roblox.RemoteError(roblox.HOST, 429)) as requests:
            self.assertEqual(self.register(), {})
            self.assertEqual(self.api.polls, 1)
            self.api.moderation = "Approved"
            self.assertEqual(self.register(approved_only=True), {existing["name"]: 90001})
            self.assertEqual(requests.call_count, 1)
        self.assertEqual(len(self.register()), 41)
        self.assertEqual(self.api.writes, 41)

    def test_throttled_operation_read_is_not_a_refused_post(self):
        get = self.api.get

        def throttled(path):
            if path == "/assets/v1/operations/90002":
                raise roblox.RemoteError(roblox.HOST, 429)
            return get(path)

        with patch.object(self.api, "get", side_effect=throttled), patch("assets.time.sleep"):
            with self.assertRaises(roblox.RemoteError):
                self.register()
        self.assertEqual(audio.AudioJournal(self.path).find(self.items[1])["state"], "pending")
        self.assertEqual(len(self.register()), 41)
        self.assertEqual(self.api.writes, 41)

    def test_never_retry_uncertain_or_rejected_posts(self):
        with patch.object(self.api, "create", side_effect=roblox.RemoteError(roblox.HOST, 0)):
            with self.assertRaises(roblox.RemoteError):
                self.register()
        with self.assertRaises(ValidationError):
            self.register()
        self.assertEqual(self.api.writes, 0)
        self.api.moderation = "Rejected"
        self.assertEqual(self.register(recover=("sfxintro", "absent")), {})
        self.assertEqual(self.api.writes, 41)
        self.assertEqual(self.register(), {})
        self.assertEqual(self.api.writes, 41)

    def test_wrong_owner_target_or_model_type(self):
        self.api.target["visibility"] = "PUBLIC"
        with self.assertRaises(ValidationError):
            self.register()
        self.assertEqual(self.api.writes, 0)
        self.api.target["visibility"] = "PRIVATE"
        self.api.moderation = "Reviewing"
        self.assertEqual(self.register(), {})
        self.api.moderation = "Approved"
        self.api.models[90001]["assetType"] = "Model"
        with self.assertRaises(ValidationError):
            self.register()
        self.api.models[90001].update(audio.metadata(self.items[0]))
        self.api.models[90001]["creationContext"]["creator"]["userId"] = "1000"
        with self.assertRaises(ValidationError):
            self.register()
        self.assertEqual(self.api.writes, 41)

    def test_registry_boundary_and_opening(self):
        self.assertEqual(len(self.items), len({item["digest"] for item in self.items}))
        for ids in [{"missing": 1}, {"sfxintro": 0}, {"sfxintro": True}, {"sfxintro": "42"},
                    {"sfxintro": 2**53}, {"sfxintro": 7, "sfxarcane": 7}]:
            with self.assertRaises(ValidationError):
                registry.render(ids)
        files = {}
        raw = registry.render({"sfxintro": 83, "sfxjump": 432})
        registry.install(files, raw)
        self.assertIn(b'sfxintro="83"', files["Boot.client.luau"])
        self.assertNotIn(b'sfxjump="432"', files["Boot.client.luau"])
        with self.assertRaises(ValidationError):
            registry.parse(raw + b"return false")
        with self.assertRaises(ValidationError):
            registry.parse(raw.replace(b"sfxintro", b"sfxlike"))

    def test_real_wav_request_without_network(self):
        payload = BytesIO()
        with wave.open(payload, "wb") as f:
            f.setparams((1, 2, 22050, 0, "NONE", ""))
            f.writeframes(bytes(4410))
        raw = payload.getvalue()
        folder = self.root / "SFX"
        folder.mkdir()
        wav = folder / "example.wav"
        wav.write_bytes(raw)
        item = dict(name="sfxintro", file="SFX/example.wav", digest=sha(raw))
        api = audio.AudioCloud(assets.KeyCloud("example"))
        with patch.object(roblox, "request") as req:
            api.create(item, self.root)
            host, method, path, headers, body = req.call_args.args
            self.assertEqual((host, method, path), (roblox.HOST, "POST", "/assets/v1/assets"))
            msg = BytesParser(policy=default).parsebytes(b"Content-Type: " + headers["Content-Type"].encode()
                                                         + b"\r\n\r\n" + body)
            meta, part = msg.get_payload()
            self.assertEqual(part.get_filename(), "example.wav")
            self.assertEqual(part.get_content_type(), "audio/wav")
            self.assertEqual(part.get_payload(decode=True), raw)
            request = json.loads(meta.get_payload(decode=True))
            self.assertEqual(request["assetType"], "Audio")
            self.assertEqual(request["creationContext"]["expectedPrice"], 0)
            wav.write_bytes(raw[:-1])
            with self.assertRaises(ValidationError):
                api.create(item, self.root)
            self.assertEqual(req.call_count, 1)
