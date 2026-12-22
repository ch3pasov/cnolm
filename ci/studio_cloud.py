"""Small local client for the official StudioMCP stdio protocol. No session cookies."""
import json
import os
from pathlib import Path
import re
import select
import subprocess
import time

from check import ValidationError, require
from build import PLACE, UNIVERSE
import assets
import roblox

APP = Path("/Applications/RobloxStudio.app")
MCP = APP / "Contents/MacOS/StudioMCP"
HELP = ("В Studio открой MCP → MCP Permissions для CNOLM. Проверь universe:read, asset:read, "
        "asset:write и доступ к папке build/Content. Затем повтори команду.")
ALLOWED = {"list_roblox_studios", "close_place", "open_cloud_invoke"}


class Client:
    """One outstanding request. Don't log API bodies, credentials or user session metadata."""
    def __enter__(self):
        require(MCP.is_file(), "Установи Roblox Studio в /Applications.")
        self.child = subprocess.Popen([str(MCP)], stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                                      stderr=subprocess.DEVNULL, bufsize=0)
        self.buffer = b""
        self.serial = 0
        try:
            self.rpc("initialize", dict(protocolVersion="2025-06-18", capabilities={},
                                        clientInfo={"name":"CNOLM", "version":"1.0"}))
            self.send({"method":"notifications/initialized"})
            tools = {t["name"]: t for t in self.rpc("tools/list", {})["tools"]}
            require(ALLOWED.issubset(tools) and "files" in tools["open_cloud_invoke"]["inputSchema"]["properties"],
                    "Эта версия StudioMCP не поддерживает загрузку файлов. Обнови Roblox Studio.")
            return self
        except BaseException:
            self.__exit__()
            raise

    def __exit__(self, *args):
        self.child.stdin.close()
        try:
            self.child.wait(timeout=3)
        except subprocess.TimeoutExpired:
            self.child.terminate()
            self.child.wait(timeout=5)
        self.child.stdout.close()

    def send(self, message):
        data = (json.dumps({"jsonrpc":"2.0", **message}) + "\n").encode()
        while data:
            n = os.write(self.child.stdin.fileno(), data)
            require(n > 0, "StudioMCP stdin closed")
            data = data[n:]

    def rpc(self, method, params):
        self.serial += 1
        self.send(dict(id=self.serial, method=method, params=params))
        end = time.monotonic() + (180 if method == "tools/call" else 25)
        while time.monotonic() < end:
            if b"\n" not in self.buffer:
                timeout = max(0, end-time.monotonic())
                if not select.select([self.child.stdout], [], [], timeout)[0]:
                    break
                chunk = os.read(self.child.stdout.fileno(), 65536)
                require(chunk, "StudioMCP закрыл соединение.")
                self.buffer += chunk
                require(len(self.buffer) < 4_000_000, "Unexpected MCP response size")
                continue
            line, self.buffer = self.buffer.split(b"\n", 1)
            if not line.strip():
                continue
            reply = json.loads(line)
            if "method" in reply:
                if "id" in reply:  # Never approve account changes on the user's behalf.
                    if reply["method"] == "ping":
                        self.send(dict(id=reply["id"], result={}))
                    else:
                        self.send(dict(id=reply["id"], error={"code":-32601, "message":"Unsupported request"}))
                continue
            require(reply.get("id") == self.serial and "result" in reply, "StudioMCP request failed")
            return reply["result"]
        raise TimeoutError("Roblox Studio не ответила. Проверь окно редактора.")

    def call(self, name, **args):
        require(name in ALLOWED, "Unexpected Studio operation")
        result = self.rpc("tools/call", dict(name=name, arguments=args))
        text = "\n".join(b["text"] for b in result.get("content", []) if b["type"] == "text")
        if result.get("isError"):
            if name == "open_cloud_invoke":
                status = re.search(r"\b(400|401|403|404|405|413|415|422|429|5\d\d)\b", text)
                if status:
                    raise roblox.RemoteError(roblox.HOST, int(status[1]))
                if re.search("not (?:allowed|shared|permitted|approved)|not granted|access denied|"
                             "permission denied|local file access|outside (?:the )?(?:allowed|approved)|"
                             "(?:missing|disabled|denied) (?:permission|scope)|"
                             "(?:permission|scope).*?(?:disabled|not enabled)", text, re.I):
                    raise roblox.RemoteError(roblox.HOST, 403)
            raise ValidationError("StudioMCP — " + name + ". " + HELP)
        if "structuredContent" in result:
            return result["structuredContent"]
        try:
            return json.loads(text)
        except ValueError:
            return text


def response(value):
    # A Studio build can wrap Open Cloud in a status/body envelope or return
    # the JSON body directly. A malformed write response must remain ambiguous.
    if isinstance(value, str):
        match = re.match(r"^(?:HTTP(?:/\d(?:\.\d)?)?\s+|Status(?: [Cc]ode)?\s*:\s*)(\d{3})\b", value, re.I)
        if match:
            status = int(match[1])
            if status // 100 != 2:
                raise roblox.RemoteError(roblox.HOST, status)
        require("{" in value, "No JSON response from Studio")
        value = json.loads(value[value.index("{"):])
    require(isinstance(value, dict), "Unexpected Studio response")
    status = value.get("statusCode", value.get("status_code", value.get("status")))
    if status is not None:
        require(re.fullmatch(r"[1-5][0-9]{2}", str(status)), "Bad Studio HTTP status")
        if int(status) // 100 != 2:
            raise roblox.RemoteError(roblox.HOST, int(status))
        value = value.get("body", value.get("responseBody", value.get("response_body", value)))
    if isinstance(value, str):
        value = json.loads(value)
    require(isinstance(value, dict), "Invalid Open Cloud reply")
    return value


def target(row):
    return (str(row.get("placeId")) == str(PLACE) and str(row.get("universeId")) == str(UNIVERSE)
            and row.get("persistedToCloud") is not False and row.get("mode", "Edit") == "Edit")


class StudioCloud:
    def __init__(self, rpc):
        self.rpc = rpc
        self.opened = None

    def studios(self):
        reply = self.rpc.call("list_roblox_studios")
        require(isinstance(reply, dict) and isinstance(reply.get("studios"), list), "Invalid Studio list")
        return reply["studios"]

    def connect(self):
        rows = self.studios()
        existing = {row["id"] for row in rows}
        launched = not any(str(row.get("placeId")) == str(PLACE) for row in rows)
        if launched:
            # Use Studio's documented EditPlace task. Never replace an open project.
            subprocess.run(["/usr/bin/open", "-n", "-a", str(APP), "--args", "--task", "EditPlace",
                            "--placeId", str(PLACE), "--universeId", str(UNIVERSE)], check=True)
            print("Открываю облачную CNOLM. При необходимости войди в Studio и включи MCP.", flush=True)
        elif not any(target(row) for row in rows):
            print("Останови Play в облачной CNOLM, чтобы вернуться в режим Edit.", flush=True)
        end = time.monotonic()+240
        while time.monotonic() < end:
            for row in rows:
                if target(row):
                    self.studio = row["id"]
                    if launched and self.studio not in existing:
                        self.opened = self.studio
                    return
            time.sleep(2)
            rows = self.studios()
        raise TimeoutError("В Studio не открыта закрытая CNOLM или отключён MCP.")

    def close_own_place(self):
        if self.opened and any(row.get("id")==self.opened and target(row) for row in self.studios()):
            self.rpc.call("close_place", studio_id=self.opened)

    def get(self, path):
        if path == roblox.UNIVERSE_PATH:
            scope = "universe:read"
        elif path.startswith("/assets/v1/operations/"):
            scope = "asset:write"
        else:
            scope = "asset:read"
        for attempt in range(2):
            try:
                return response(self.rpc.call("open_cloud_invoke", method="GET", studio_id=self.studio,
                                              endpoint=path, scopes=[scope]))
            except roblox.RemoteError as exc:
                if attempt or exc.status != 401:
                    raise

    def create(self, item, directory):
        path, _ = assets.read_model(item, directory)
        return response(self.rpc.call("open_cloud_invoke", studio_id=self.studio, method="POST",
                                      endpoint=assets.CREATE, scopes=["asset:read", "asset:write"],
                                      body=json.dumps({"request": assets.metadata(item)}),
                                      files=[dict(name="fileContent", path=str(path), contentType="model/x-rbxm")]))
