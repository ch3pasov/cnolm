"""Studio transport and permission boundaries, with no Studio sessions or network."""
import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import Mock, patch

import assets
import publish
from build import PLACE, UNIVERSE
from check import ValidationError
import roblox
import studio_cloud as studio
from test_publish import plan, UNIVERSE_DATA

OPEN = {"id":"a", "placeId":PLACE, "universeId":UNIVERSE, "persistedToCloud":True, "mode":"Edit"}
START = {"id":"a","state":"StartPage"}


class Studio(unittest.TestCase):
    def setUp(self):
        self.rpc = Mock()
        self.api = studio.StudioCloud(self.rpc)
        self.api.studio = "a"
        for method in ("print","time.sleep"):
            patcher = patch("studio_cloud." + method)
            patcher.start()
            self.addCleanup(patcher.stop)

    def test_target_never_selects_local_other_universes_or_running_play_mode(self):
        for changes in (dict(mode="Play"),dict(persistedToCloud=False),dict(placeId=333),
                        dict(universeId=3),dict(placeId=None)):
            self.assertFalse(studio.target({**OPEN,**changes}))
        self.assertTrue(studio.target(OPEN))
        self.assertTrue(studio.target({**OPEN,"placeId":str(PLACE)}))

    def test_does_not_close_user_session(self):
        self.rpc.call.return_value = {"studios":[OPEN]}
        self.api.connect()
        self.api.close_own_place()
        self.rpc.call.assert_called_once_with("list_roblox_studios")

    @patch("studio_cloud.subprocess.run")
    def test_own_document_only_closed_if_still_same_target(self, launch):
        for end in (OPEN,{**OPEN,"mode":"Play"},{**OPEN,"placeId":4}):
            self.rpc.reset_mock()
            self.rpc.call.side_effect = [
                {"studios":[{**START,"id":"other","file":"unrelated.rbxl"}]}, {"studios":[OPEN]},
                {"studios":[end]}, {}
            ]
            self.api.connect()
            self.assertEqual(launch.call_args.args[0][-6:],
                             ["--task","EditPlace","--placeId",str(PLACE),"--universeId",str(UNIVERSE)])
            self.api.close_own_place()
            self.assertEqual(self.rpc.call.call_args_list[-1].args[0],
                             "close_place" if end==OPEN else "list_roblox_studios")

    def test_multipart_model_has_no_credentials(self):
        self.rpc.call.return_value = {"statusCode":200,"body":json.dumps({"path":"operations/test"})}
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp).resolve()
            item = plan(root)[0]
            self.assertEqual(self.api.create(item,root),{"path":"operations/test"})
            self.rpc.call.assert_called_once_with("open_cloud_invoke", studio_id="a",
                method="POST",endpoint="/assets/v1/assets",scopes=["asset:read","asset:write"],
                body=json.dumps({"request":assets.metadata(item)}),
                files=[dict(name="fileContent",path=str(root / item["file"]),contentType="model/x-rbxm")])

    def test_read_envelopes_and_errors(self):
        for body in [dict(statusCode=200,body=UNIVERSE_DATA), dict(status_code=200,body=json.dumps(UNIVERSE_DATA)),
                     "HTTP 200 OK\n"+json.dumps(UNIVERSE_DATA),UNIVERSE_DATA]:
            self.rpc.call.return_value = body
            assets.check_private(self.api)
            self.rpc.call.assert_called_with("open_cloud_invoke",studio_id="a",method="GET",
                                             endpoint=roblox.UNIVERSE_PATH,scopes=["universe:read"])
        for body in [dict(statusCode=403,body="Forbidden"),"HTTP 403 Forbidden","Status code: 403"]:
            with self.assertRaises(roblox.RemoteError) as exc:
                studio.response(body)
            self.assertEqual(exc.exception.status,403)
        for bad in [None, "error", [], {"status":"bad"}]:
            with self.assertRaises(ValidationError):
                studio.response(bad)

    def test_cannot_authorize_its_own_access_or_run_luau(self):
        raw = studio.Client()
        raw.rpc = Mock()
        for name in ("request_permission_change","execute_luau","save_place","start_stop_play"):
            with self.assertRaises(ValidationError):
                raw.call(name)
        raw.rpc.assert_not_called()
        raw.rpc.return_value = dict(isError=True, content=[dict(type="text",text="File is not shared with the Assistant")])
        with self.assertRaises(roblox.RemoteError) as exc:
            raw.call("open_cloud_invoke")
        self.assertEqual(exc.exception.status,403)

    @patch("publish.sys.stdin.isatty",return_value=True)
    @patch("builtins.input",return_value="")
    def test_scope_rejection_is_only_retried_on_owner_input(self, prompt, tty):
        op = Mock(side_effect=[roblox.RemoteError(roblox.HOST,403), True])
        with self.assertRaises(roblox.RemoteError):
            publish.studio_access(self.api,op)
        op.assert_called_once()
        prompt.return_value = "OK"
        op.side_effect = [roblox.RemoteError(roblox.HOST,403), True]
        self.assertTrue(publish.studio_access(self.api,op))
        self.assertEqual(op.call_count,3)
        op.side_effect = [roblox.RemoteError(roblox.HOST,0), True]
        with self.assertRaises(roblox.RemoteError):
            publish.studio_access(self.api,op)
        self.assertEqual(op.call_count,4)
