"""No live APIs or credentials. Exercise delivery and resumption with mocked services."""
from email.parser import BytesParser
from email.policy import default
import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import Mock, patch

import deploy
from build import PLACE, UNIVERSE, PROFILE, sha
import roblox

SHA = "a" * 40
BODY = b"<roblox!\x89\xff\r\n\x1a\n" + bytes(range(256)) * 60
RECORD = dict(commit=SHA, content="c"*64, profile=PROFILE, place=PLACE, universe=UNIVERSE,
              sha256=sha(BODY), size=len(BODY))
OP = "operations/test-123"
SUCCESS = dict(path=OP, done=True, response=dict(path=f"assets/{PLACE}", revisionId="5", isPublished=True))
SUCCESS_NOTE = {"state": "success", "description": "Published place version 5"}


class Contracts(unittest.TestCase):
    def test_only_explicit_dispatch_can_force_a_publish(self):
        for event in ("workflow_dispatch", "push", "pull_request"):
            for flag in ("true", "", "false", None):
                self.assertEqual(deploy.repair_requested(dict(GITHUB_EVENT_NAME=event, REPAIR=flag)),
                                 event == "workflow_dispatch" and flag == "true")

    @patch("deploy.time.sleep")
    @patch("roblox.request")
    def test_retry_safe_ledger_reads_never_replay_unknown_writes(self, request, sleep):
        ledger = deploy.Ledger("sample", "18")
        dropped = roblox.RemoteError("api.github.com", 0)
        request.side_effect = [dropped, {"ok": True}, dropped]
        self.assertTrue(ledger.api("/deployments")["ok"])
        with self.assertRaises(roblox.RemoteError):
            ledger.api("/deployments", {"payload": "test"})
        self.assertEqual([c.args[1] for c in request.call_args_list], ["GET", "GET", "POST"])
        sleep.assert_called_once()

    def test_event_boundary(self):
        env = dict(GITHUB_ACTIONS="true", GITHUB_REPOSITORY=deploy.REPO, GITHUB_REF="refs/heads/main",
                   GITHUB_REPOSITORY_ID=str(deploy.REPO_ID), GITHUB_REPOSITORY_OWNER_ID=str(deploy.OWNER_ID),
                   GITHUB_WORKFLOW_REF=f"{deploy.REPO}/.github/workflows/roblox.yml@refs/heads/main",
                   GITHUB_EVENT_NAME="push", GITHUB_SHA=SHA, GITHUB_RUN_ID="18")
        deploy.context(env)
        deploy.context({**env, "GITHUB_EVENT_NAME":"workflow_dispatch"})
        for key, val in [("GITHUB_REPOSITORY","other/cnolm"), ("GITHUB_REF","refs/heads/test"),
                         ("GITHUB_REPOSITORY_ID","1"), ("GITHUB_REPOSITORY_OWNER_ID","2"),
                         ("GITHUB_WORKFLOW_REF",env["GITHUB_WORKFLOW_REF"].replace("roblox.yml","other.yml")),
                         ("GITHUB_EVENT_NAME","pull_request_target"),
                         ("GITHUB_EVENT_NAME","pull_request"), ("GITHUB_ACTIONS","false")]:
            with self.assertRaises(ValueError):
                deploy.context({**env, key:val})

    def test_visibility_does_not_change_destination(self):
        gh = deploy.Ledger("sample", "8")
        project = dict(id=deploy.REPO_ID, full_name=deploy.REPO, fork=False, default_branch="main",
                       owner={"id": deploy.OWNER_ID})
        for private in (True, False):
            gh.api = Mock(side_effect=[dict(project, private=private), {"object": {"sha": SHA}}])
            self.assertTrue(gh.current(SHA))
        for wrong in (dict(fork=True), dict(owner={"id": 1}), dict(default_branch="fork"),
                      dict(archived=True), dict(id=1), dict(full_name="elsewhere/cnolm")):
            gh.api = Mock(return_value=dict(project, private=False, **wrong))
            with self.subTest(wrong=wrong), self.assertRaises(ValueError):
                gh.current(SHA)
            gh.api.assert_called_once_with("")

    def test_repository_changed(self):
        gh = deploy.Ledger("sample", "8")
        gh.api = Mock(return_value=dict(id=deploy.REPO_ID, private=False))
        with self.assertRaises(ValueError):
            gh.current(SHA)
        gh.api = Mock(return_value=dict(id=deploy.REPO_ID, private=True, owner={"id": 1}))
        with self.assertRaises(ValueError):
            gh.current(SHA)

    def test_artifact_must_match_commit_place_and_bytes(self):
        with tempfile.TemporaryDirectory() as root:
            folder = Path(root)
            file = folder / "CNOLM.rbxl"
            receipt = folder / "receipt.json"
            file.write_bytes(BODY)
            receipt.write_text(json.dumps(RECORD))
            self.assertEqual(deploy.candidate(folder, SHA, RECORD["content"]), (RECORD,BODY))
            for k,v in [("place",0),("universe",0),("commit","bad"),("content","bad"),("size",1),
                        ("sha256","bad"),("profile","unexpected")]:
                receipt.write_text(json.dumps({**RECORD,k:v}))
                with self.assertRaises(ValueError):
                    deploy.candidate(folder, SHA, RECORD["content"])
            receipt.write_text(json.dumps(RECORD))
            file.write_bytes(BODY[:-1]+b"x")
            with self.assertRaises(ValueError):
                deploy.candidate(folder, SHA, RECORD["content"])

    def test_multipart_uses_existing_place_and_only_one_binary(self):
        mime, body = roblox.multipart(BODY)
        msg = BytesParser(policy=default).parsebytes(("Content-Type: "+mime+"\r\n\r\n").encode()+body)
        fields = list(msg.iter_parts())
        self.assertEqual([f.get_param("name",header="content-disposition") for f in fields],["request","fileContent"])
        self.assertEqual(json.loads(fields[0].get_payload(decode=True)),
                         dict(assetId=PLACE,assetType="Place",published=True))
        self.assertEqual(fields[1].get_payload(decode=True),BODY)

    def test_reject_ambiguous_and_foreign_operations(self):
        for bad in ("https://example.org","operations/..","operations/x/y","operations/../url","operations/abc?query",
                    "//other-host","operations/abc\r\n","operations/%2F"):
            with self.assertRaises(ValueError):
                roblox.finish(bad, "sample")
        for change in (dict(path="assets/2"),dict(isPublished=False),dict(revisionId="x"),dict(revisionId=0)):
            with self.assertRaises(ValueError):
                roblox.result({**SUCCESS, "response":{**SUCCESS["response"], **change}}, OP)
        with self.assertRaises(roblox.Rejected):
            roblox.result(dict(path=OP, error={"code":5}, done=True), OP)
        with self.assertRaises(ValueError):
            roblox.result({**SUCCESS, "path":"operations/other"},OP)
        self.assertEqual(roblox.result(SUCCESS,OP),5)


class Publishing(unittest.TestCase):
    def setUp(self):
        self.gh = Mock()
        self.gh.current.return_value = True
        self.gh.previous.return_value = None
        self.gh.create.return_value = 91
        target = patch.object(roblox, "verify_delivery")
        self.target = target.start()
        self.addCleanup(target.stop)
        self.patch = patch.object(roblox, "request")
        self.request = self.patch.start()
        self.addCleanup(self.patch.stop)
        self.request.side_effect = [{"path": OP}, SUCCESS]

    def publish(self, **kw):
        return deploy.deploy(self.gh, RECORD, BODY, "sample", **kw)

    def test_records_success_after_poll_only(self):
        self.assertIn("version 5", self.publish())
        calls = self.request.call_args_list
        self.assertEqual(len(calls),2)
        self.assertEqual(calls[0].args[:3],("apis.roblox.com","PATCH",f"/assets/v1/assets/{PLACE}"))
        self.assertEqual(calls[1].args[:3],("apis.roblox.com","GET","/assets/v1/"+OP))
        self.gh.status.assert_called_with(91,"success",deploy.PREFIX+"5")

    def test_range_cannot_replace_full_release_even_on_repair(self):
        self.gh.previous.return_value = (4, {**RECORD, "profile":"linked"}, SUCCESS_NOTE)
        for repair in (True, False):
            with self.assertRaisesRegex(ValueError, "test course"):
                deploy.deploy(self.gh, {**RECORD, "profile":"range"}, BODY, "sample", repair=repair)
        self.request.assert_not_called()
        self.gh.create.assert_not_called()

    def test_linked_requires_known_target_before_starting_a_write(self):
        self.target.side_effect = roblox.Rejected("visibility unknown")
        with self.assertRaises(roblox.Rejected):
            deploy.deploy(self.gh, {**RECORD, "profile":"linked"}, BODY, "sample")
        self.target.assert_called_once_with("sample")
        self.request.assert_not_called()
        self.gh.create.assert_not_called()

    def test_noop_for_same_content_even_with_new_commit(self):
        self.gh.previous.return_value = (4, {**RECORD,"commit":"b"*40}, SUCCESS_NOTE)
        self.assertIn("No upload",self.publish())
        self.gh.create.assert_not_called()
        self.request.assert_not_called()

    def test_stale_commit_never_uploads(self):
        self.gh.current.side_effect = [False,True,False]
        self.assertIn("Skipped",self.publish())
        self.assertIn("Skipped",self.publish())
        self.request.assert_not_called()

    def test_missing_key(self):
        with self.assertRaises(ValueError):
            deploy.deploy(self.gh, RECORD, BODY, "")
        self.request.assert_not_called()
        self.gh.create.assert_not_called()

    def test_changed_content_including_rollback(self):
        self.gh.previous.return_value = (4, {**RECORD,"content":"d"*64}, SUCCESS_NOTE)
        self.assertIn("version 5",self.publish())

    def test_no_retry_on_lost_write(self):
        self.request.side_effect = roblox.RemoteError("apis.roblox.com", 0)
        with self.assertRaises(roblox.RemoteError):
            self.publish()
        self.assertEqual(self.request.call_count,1)
        self.gh.previous.return_value = (91,RECORD,{"state":"in_progress","description":"Sending place"})
        with self.assertRaises(RuntimeError):
            self.publish()
        self.assertEqual(self.request.call_count,1)

    def test_explicit_rejection_is_retryable(self):
        self.request.side_effect = roblox.RemoteError("apis.roblox.com",403)
        with self.assertRaises(roblox.Rejected):
            self.publish()
        self.assertEqual(self.gh.status.call_args.args[1],"failure")

    def test_expired_operation_blocks_resend_until_explicit_repair(self):
        self.gh.previous.return_value = (77, RECORD, {"state":"in_progress","description":OP})
        gone = roblox.RemoteError(roblox.HOST, 410)
        self.request.side_effect = [gone, gone, {"path": OP}, SUCCESS]
        with self.assertRaisesRegex(RuntimeError, "manual repair"):
            self.publish()
        self.gh.create.assert_not_called()
        self.assertIn("version 5", self.publish(repair=True))
        self.assertEqual([c.args[1] for c in self.request.call_args_list], ["GET", "GET", "PATCH", "GET"])
        self.gh.status.assert_any_call(77, "error", "Expired operation superseded by manual repair")

    def test_ledger_outage_cannot_be_mistaken_for_an_expired_operation(self):
        self.gh.previous.return_value = (77, RECORD, {"state":"in_progress","description":OP})
        self.request.side_effect = [SUCCESS]
        self.gh.status.side_effect = roblox.RemoteError("api.github.com", 404)
        with self.assertRaises(roblox.RemoteError):
            self.publish(repair=True)
        self.gh.create.assert_not_called()
        self.assertEqual(self.request.call_count, 1)

    def test_reconcile_previous_write_before_submitting_new_content(self):
        older = {**RECORD, "content": "d"*64, "commit": "e"*40}
        self.gh.previous.return_value = (77, older, {"state":"in_progress","description":OP})
        self.request.side_effect = [SUCCESS, {"path":OP}, SUCCESS]
        self.assertIn("version 5", self.publish())
        self.gh.status.assert_any_call(77, "success", deploy.PREFIX+"5")
        self.assertEqual([c.args[1] for c in self.request.call_args_list], ["GET","PATCH","GET"])

    def test_interrupted_receipt_resumes_without_writing_twice(self):
        self.gh.status.side_effect = [None, None, roblox.RemoteError("api.github.com", 503), None]
        self.request.side_effect = [{"path":OP}, SUCCESS, SUCCESS]
        with self.assertRaises(roblox.RemoteError):
            self.publish()
        self.gh.previous.return_value = (91, RECORD, {"state":"in_progress","description":OP})
        self.assertIn("No new upload", self.publish())
        self.assertEqual([c.args[1] for c in self.request.call_args_list], ["PATCH","GET","GET"])

    @patch("roblox.time.sleep")
    def test_resume_pending_operation_no_write(self, sleep):
        self.gh.previous.return_value = (91,RECORD,{"state":"in_progress","description":OP})
        self.request.side_effect = [roblox.RemoteError("apis.roblox.com",429), {"done":False},SUCCESS]
        self.assertIn("No new upload",self.publish())
        self.assertEqual(sleep.call_count,2)
        self.assertTrue(all(c.args[1]=="GET" for c in self.request.call_args_list))
        self.gh.create.assert_not_called()

    def test_skip_rejections_when_reading_history(self):
        ledger = deploy.Ledger("test", "9")
        ledger.api = Mock(side_effect=[[{"id": 9}, {"id": 8, "payload": json.dumps(RECORD)}],
                                       [{"state":"failure"}],[SUCCESS_NOTE]])
        self.assertEqual(ledger.previous(),(8, RECORD, SUCCESS_NOTE))
