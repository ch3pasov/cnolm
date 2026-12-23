"""Single-place publishing. No asset creation, audience update, delete or game restart."""
import http.client
import json
import re
import secrets
import time

from build import PLACE, UNIVERSE, require

HOST = "apis.roblox.com"
CREATOR = 2630291964
UNIVERSE_PATH = f"/cloud/v2/universes/{UNIVERSE}"
PREFIX = "/assets/v1"
OP = re.compile(r"operations/[a-zA-Z0-9_-][a-zA-Z0-9._~-]{0,89}")
VERSION = re.compile(r"[1-9][0-9]{0,19}")


class RemoteError(RuntimeError):
    def __init__(self, host, status):
        self.host = host
        self.status = status
        super().__init__(f"{host}: HTTP {status}" if status else f"{host}: incomplete response")


class Rejected(RuntimeError):
    """The service explicitly declined the operation."""


def _target(info, *, linked_delivery=False):
    # Audience changes are made separately in Creator Hub. Only code delivery
    # for this exact owner and place may continue after that change.
    path = f"universes/{UNIVERSE}"
    require(isinstance(info, dict) and info.get("path") == path and
            info.get("rootPlace") == f"{path}/places/{PLACE}" and
            info.get("user") == f"users/{CREATOR}" and not info.get("group"),
            "Roblox did not confirm the CNOLM owner and root place")
    require(not info.get("isArchived") and not info.get("archived"), "CNOLM is archived")
    if linked_delivery and info.get("visibility") == "PUBLIC":
        return
    require(info.get("visibility") == "PRIVATE", "CNOLM is not confirmed PRIVATE. Upload stopped.")


def private_target(info):
    _target(info)


def _read_target(key):
    try:
        return request(HOST, "GET", UNIVERSE_PATH, {"x-api-key": key})
    except RemoteError as exc:
        if exc.status in (401, 403):
            raise Rejected("Cannot read CNOLM privacy. Check universe:read for the CNOLM Actions key.") from None
        raise


def verify_private(key):
    private_target(_read_target(key))


def verify_delivery(key):
    _target(_read_target(key), linked_delivery=True)


def request(host, method, path, headers, data=None):
    """Never follow redirects or print private headers, server responses or request bodies."""
    require(host in (HOST, "api.github.com"), "Unknown service")
    conn = http.client.HTTPSConnection(host, timeout=40)
    try:
        conn.request(method, path, body=data, headers={"User-Agent": "CNOLM-release", **headers})
        resp = conn.getresponse()
        if resp.status // 100 != 2:
            raise RemoteError(host, resp.status)
        return json.loads(resp.read(1_048_576))
    except (http.client.HTTPException, OSError, ValueError):
        raise RemoteError(host, 0) from None
    finally:
        conn.close()


def multipart(place):
    key = "cnolm-" + secrets.token_hex(20)
    meta = json.dumps({"assetId": PLACE, "assetType": "Place", "published": True})
    return "multipart/form-data; boundary=" + key, (
        f'--{key}\r\nContent-Disposition: form-data; name="request"\r\n\r\n{meta}\r\n'
        f'--{key}\r\nContent-Disposition: form-data; name="fileContent"; filename="CNOLM.rbxl"\r\n'
        'Content-Type: application/octet-stream\r\n\r\n'
    ).encode() + place + f'\r\n--{key}--\r\n'.encode()


def start(place, key):
    content_type, data = multipart(place)
    try:
        response = request(HOST, "PATCH", f"{PREFIX}/assets/{PLACE}",
                           {"x-api-key": key, "Content-Type": content_type}, data)
    except RemoteError as exc:
        if exc.status in (400, 401, 403, 404, 409, 413, 415, 422, 429):
            raise Rejected(f"Roblox refused place update (HTTP {exc.status})") from None
        raise
    op = response.get("path")
    require(isinstance(op, str) and OP.fullmatch(op), "Invalid operation path")
    return op


def result(reply, operation):
    require(isinstance(reply, dict) and reply.get("path", operation) == operation, "Unexpected operation")
    if "error" in reply:
        code = reply["error"].get("code")
        raise Rejected(f"Roblox operation failed (code {code if isinstance(code, int) else 'unknown'})")
    if reply.get("done", False) is False:
        return None
    require(reply["done"] is True, "Invalid completion state")
    asset = reply.get("response", {})
    require(asset.get("path") == f"assets/{PLACE}", "Unconfirmed place ID")
    require(asset.get("isPublished") is True, "Unconfirmed publication")
    version = str(asset.get("revisionId"))
    require(VERSION.fullmatch(version), "Missing place version")
    return int(version)


def finish(op, key):
    require(OP.fullmatch(op), "Invalid operation path")
    until = time.monotonic() + 240
    delay = 1
    while time.monotonic() < until:
        try:
            reply = request(HOST, "GET", f"{PREFIX}/{op}", {"x-api-key": key})
            version = result(reply, op)
            if version:
                return version
        except RemoteError as exc:
            if exc.status not in (0, 408, 429, 500, 502, 503, 504):
                raise
        time.sleep(delay)
        delay = min(delay * 2, 10)
    raise TimeoutError("Roblox is still processing the operation. Rerun to resume polling.")
