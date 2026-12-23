"""No network. Simulate the owner, Open Cloud, interruptions and Actions receipts."""
from email.parser import BytesParser
from email.policy import default
import json
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch

import assets
from build import PLACE, UNIVERSE, sha
from check import ValidationError
import deploy
import linked
import publish
import receive
import roblox


UNIVERSE_DATA = dict(path=f"universes/{UNIVERSE}", user=f"users/{roblox.CREATOR}",
                     rootPlace=f"universes/{UNIVERSE}/places/{PLACE}", visibility="PRIVATE")
EMPTY = dict(profile="range", versions={})
COMMIT = "e"*40
CONTENT = "f"*64


class Cloud:
    def __init__(self):
        self.target = UNIVERSE_DATA.copy()
        self.models = {}
        self.writes = 0
        self.lost = False
        self.moderation = "Approved"
        self.polls = 0

    def create(self, item, folder):
        self.writes += 1
        model = 90000 + self.writes
        self.models[model] = dict(**assets.metadata(item), path=f"assets/{model}",
                                  assetId=str(model), isPublished=True, revisionId="1")
        return {"path":f"operations/{model}"}

    def get(self, path):
        if path == roblox.UNIVERSE_PATH:
            return self.target
        model = int(path.split("/")[-1])
        if path.startswith("/assets/v1/operations/"):
            self.polls += 1
            if self.lost:
                raise TimeoutError
            return dict(path=f"operations/{model}", done=True, response=self.models[model])
        assert path == f"/assets/v1/assets/{model}"
        return dict(**self.models[model], moderationResult={"moderationState": self.moderation})


def plan(path):
    rows = []
    for n in range(8):
        data = b"<roblox!\x89\xff\r\n\x1a\n" + bytes([n])*50
        digest = sha(b"page" + data)
        name = f"Test{n}"
        filename = name + "-" + digest[:16] + ".rbxm"
        rows.append(dict(name=name, count=1, file=filename, digest=digest, size=len(data), sha256=sha(data)))
        (path / filename).write_bytes(data)
    return rows


class Upload(unittest.TestCase):
    def setUp(self):
        quiet = patch("assets.print")
        quiet.start()
        self.addCleanup(quiet.stop)
        tmp = TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.folder = Path(tmp.name).resolve()
        self.api = Cloud()
        self.rows = plan(self.folder)
        self.file = self.folder / "journal.json"

    def register(self, config=EMPTY, recover=None, wait=0):
        return assets.register(self.api, assets.Journal(self.file), self.folder,
                               self.rows, config, recover, wait=wait)

    def test_target_privacy_owner_and_both_identifiers_before_post(self):
        for field, value in [("user","users/4"), ("path","universes/5"), ("visibility", "PUBLIC"),
                             ("visibility", None), ("group","groups/9"), ("rootPlace","universes/1/places/1")]:
            self.api.target = dict(UNIVERSE_DATA, **{field:value})
            with self.assertRaises(ValidationError):
                self.register()
        self.assertEqual(self.api.writes, 0)

    @patch("roblox.request")
    def test_public_only_for_delivery_to_the_exact_owner_and_root(self, api):
        public = dict(UNIVERSE_DATA, visibility="PUBLIC")
        for api.return_value in (UNIVERSE_DATA, public):
            roblox.verify_delivery("sample")
        with self.assertRaises(ValidationError):
            roblox.verify_private("sample")
        for field, value in [("user", "users/4"), ("path", "universes/5"),
                             ("visibility", None), ("visibility", "FRIENDS"),
                             ("group", "groups/9"), ("rootPlace", "universes/1/places/1"),
                             ("isArchived", True), ("archived", True)]:
            api.return_value = dict(public, **{field: value})
            with self.subTest(field=field), self.assertRaises(ValidationError):
                roblox.verify_delivery("sample")
        self.assertTrue(all(call.args[:3] == (roblox.HOST, "GET", roblox.UNIVERSE_PATH)
                            for call in api.call_args_list))

    @patch("roblox.request")
    def test_key_private_read_and_exact_multipart(self, api):
        item = self.rows[0]
        client = assets.KeyCloud("sample")
        api.return_value = UNIVERSE_DATA
        roblox.verify_private("sample")
        self.assertEqual(api.call_args.args[:3], ("apis.roblox.com","GET",roblox.UNIVERSE_PATH))
        client.create(item, self.folder)
        host, method, path, headers, raw = api.call_args.args
        self.assertEqual((host, method, path), ("apis.roblox.com", "POST", "/assets/v1/assets"))
        self.assertEqual(headers["x-api-key"], "sample")
        msg = BytesParser(policy=default).parsebytes(("Content-Type: "+headers["Content-Type"]+"\r\n\r\n").encode()+raw)
        meta, binary = msg.iter_parts()
        self.assertEqual(json.loads(meta.get_payload(decode=True)), assets.metadata(item))
        self.assertEqual(assets.metadata(item)["creationContext"],dict(creator={"userId":str(roblox.CREATOR)}, expectedPrice=0))
        self.assertEqual(binary.get_filename(), item["file"])
        self.assertEqual(binary.get_content_type(), "model/x-rbxm")
        self.assertEqual(sha(binary.get_payload(decode=True)), item["sha256"])

    def test_idempotent_first_upload_and_reuse_after_lost_local_journal(self):
        config = self.register()
        self.assertEqual(len(config["assets"]), 8)
        self.assertEqual(config["versions"], {})
        self.assertEqual(config["profile"], "linked")
        self.assertEqual(sorted(config["assets"].values()), list(range(90001,90009)))
        self.assertEqual(self.register(), config)
        self.file.unlink()
        self.assertEqual(self.register(config), config)
        self.assertEqual(self.api.writes, 8)
        self.assertNotIn("userId", self.file.read_text())
        self.assertNotIn("rbxm", self.file.read_text())
        self.assertNotIn("description", self.file.read_text())

    def test_only_missing_hash_uploads(self):
        config = self.register()
        missing = self.rows[1]["digest"]
        old = config["assets"].pop(missing)
        self.file.unlink()
        new = self.register(config)
        self.assertEqual(self.api.writes, 9)
        self.assertNotEqual(old, new["assets"].pop(missing))
        self.assertEqual(new["assets"], config["assets"])

    def test_rejected_or_pending_asset_does_not_enable_promotion(self):
        self.api.moderation = "Reviewing"
        with self.assertRaises(TimeoutError):
            self.register()
        self.api.moderation = "Rejected"
        with self.assertRaisesRegex(ValidationError, "rejected"):
            self.register()
        self.api.moderation = "Approved"
        self.register()
        self.assertEqual(self.api.writes, 8)

    def test_request_missing_metadata_with_open_cloud_read_mask(self):
        self.register()
        full = self.api.get(assets.CREATE+"/90001")
        first = {k:v for k,v in full.items() if k not in ("description","displayName")}
        with patch.object(self.api,"get",side_effect=[first,full]) as get:
            restored = assets.model_info(self.api,90001)
            self.assertEqual(get.call_args.args[0], "/assets/v1/assets/90001?readMask=description%2CdisplayName")
            self.assertTrue(assets.check_asset(restored,self.rows[0],90001))

    def test_pending_operation_is_polled_again_without_a_new_post(self):
        self.api.lost = True
        with self.assertRaises(TimeoutError):
            self.register()
        self.assertEqual(self.api.writes,1)
        self.api.lost = False
        self.register()
        self.assertEqual((self.api.writes,self.api.polls),(8,9))

    def test_ambiguous_post_requires_explicit_reconciliation(self):
        create = self.api.create
        def lost_response(*args):
            create(*args)
            raise roblox.RemoteError(roblox.HOST,0)
        with patch.object(self.api, "create", side_effect=lost_response), self.assertRaises(roblox.RemoteError):
            self.register()
        with self.assertRaisesRegex(ValidationError, "Creator Hub"):
            self.register()
        self.assertEqual(self.api.writes,1)
        self.register(recover=("Test0","90001"))
        self.assertEqual(self.api.writes,8)

    def test_explicit_403_never_retries_on_its_own(self):
        with patch.object(self.api, "create", side_effect=roblox.RemoteError(roblox.HOST,403)) as create:
            with self.assertRaises(roblox.RemoteError):
                self.register()
            create.assert_called_once()
        self.assertEqual(assets.Journal(self.file).find(self.rows[0])["state"],"refused")
        self.register()
        self.assertEqual(self.api.writes,8)

    def test_bad_creator_moderation_or_content_reference_fails(self):
        self.register()
        item = self.rows[0]
        m = self.api.get(assets.CREATE+"/90001")
        for change in (dict(assetType="Audio"),dict(assetId="2"),dict(creationContext={"creator":{"userId":2}}),
                       dict(state="Archived"),dict(description="another package"),dict(displayName="reused")):
            with self.assertRaises(ValidationError):
                assets.check_asset({**m,**change},item,90001)
        self.assertFalse(assets.check_asset({**m,"isPublished":False},item,90001))
        original = self.folder / self.rows[0]["file"]
        original.write_bytes(b"x"*original.stat().st_size)
        with self.assertRaises(ValidationError):
            assets.read_model(item,self.folder)

    def test_no_duplicates_unsafe_ids_or_ambiguous_references(self):
        layout = {"packs":self.rows}
        a,b = (row["digest"] for row in self.rows[:2])
        for mapping in ({a:0},{a:True},{a:2**53},{a:1,b:1},{a:"1"}):
            with self.assertRaises(ValidationError):
                linked.resolve(layout,{},mapping)
        with self.assertRaises(ValidationError):
            linked.resolve(layout,{a:12},{a:99})
        result = linked.resolve(layout,{a:12},{b:33})
        self.assertEqual((result[0]["version"],result[1]["asset"]),(12,33))

    def test_unknown_operation_never_used_as_request_path(self):
        with patch.object(self.api, "create", return_value={"path":"operations/../../other"}):
            with self.assertRaisesRegex(ValidationError, "Unconfirmed"):
                self.register()
        self.assertEqual(self.api.polls,0)

    def test_hash_bound_to_model_not_roblox_revision(self):
        config = self.register()
        layout, _ = linked.config()
        entries = linked.resolve(layout, {}, dict(zip([i["digest"] for i in layout["packs"]],config["assets"].values())))
        files = linked.linked_files(["src/Ride.client.luau"],layout,entries)
        self.assertTrue(all(("asset="+str(n)).encode() in files["Server/Versions.luau"] for n in range(90001,90009)))
        self.assertNotIn(b"version=",files["Server/Versions.luau"])


class Actions(unittest.TestCase):
    def setUp(self):
        repo = {"id": deploy.REPO_ID, "owner":{"id":deploy.OWNER_ID}, "private":False,
                "full_name":deploy.REPO, "fork":False}
        self.runinfo = dict(head_sha=COMMIT,head_branch="main",event="push", workflow_id=receive.WORKFLOW,
                            path=".github/workflows/roblox.yml",status="completed",conclusion="success",id=556,
                            repository=repo,head_repository=repo)
        self.row = dict(id=42,sha=COMMIT,payload=dict(commit=COMMIT,place=PLACE, universe=UNIVERSE,content=CONTENT,
                                                   profile="linked", sha256="a"*64))
        self.status = dict(state="success",description=deploy.PREFIX+"57")

    @patch("publish.remote",return_value=COMMIT)
    @patch("publish.github")
    def test_only_exact_workflow_and_successful_roblox_receipt(self, gh, remote):
        gh.side_effect = [{"workflow_runs":[self.runinfo]}, [self.row], [self.status]]
        receipt = publish.await_actions(COMMIT,CONTENT)
        self.assertEqual((receipt["version"],receipt["profile"],receipt["run"]),(57,"linked",556))
        for changed in (dict(place=111),dict(universe=2),dict(profile="range"),dict(content="1"*64)):
            gh.side_effect = [[{**self.row, "payload":{**self.row["payload"],**changed}}]]
            with self.assertRaises(ValidationError):
                publish.delivery(COMMIT,CONTENT)
        gh.side_effect = [[self.row],[dict(state="in_progress", description="Sending")]]
        with self.assertRaises(ValidationError):
            publish.delivery(COMMIT,CONTENT)

    @patch("publish.git")
    @patch("publish.clean",return_value=COMMIT)
    @patch("publish.remote",return_value="3"*40)
    def test_remote_race_never_pushes(self, remote, clean, git):
        with self.assertRaisesRegex(ValidationError,"main"):
            publish.send("b"*40,COMMIT,CONTENT)
        git.assert_not_called()

    @patch("publish.github")
    def test_public_upstream_still_requires_push_access(self, gh):
        repo = dict(id=deploy.REPO_ID, owner={"id":deploy.OWNER_ID}, full_name=deploy.REPO,
                    fork=False, default_branch="main", permissions={"push":True})
        for private in (True, False):
            gh.side_effect = [dict(repo, private=private), {"object":{"sha": COMMIT}}]
            self.assertEqual(publish.remote(), COMMIT)
        for wrong in (dict(id=111), dict(fork=True), dict(permissions={"push":False}), dict(archived=True)):
            gh.side_effect = [dict(repo, private=False, **wrong)]
            with self.subTest(wrong=wrong), self.assertRaisesRegex(ValidationError,"push access"):
                publish.remote()
