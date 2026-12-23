"""Local owner action. Create only missing models; never patch, share, or list them."""
import json
import os
import re
import secrets
from tempfile import NamedTemporaryFile
import time

from build import PLACE, UNIVERSE, sha
from check import require, ValidationError
import linked
import roblox

CREATE = "/assets/v1/assets"
TARGET = dict(universe=UNIVERSE, place=PLACE, owner=roblox.CREATOR)
ID = re.compile(r"[1-9][0-9]{0,15}")
RETRY_READ = (0, 408, 429, 500, 502, 503, 504)
REJECTED = (400, 401, 403, 404, 405, 413, 415, 422, 429)


def atomic_json(path, value):
    require(not path.is_symlink(), "Refusing a linked file")
    with NamedTemporaryFile(mode="w", dir=path.parent, delete=False) as f:
        json.dump(value, f, indent=2, sort_keys=True)
        f.write("\n")
        f.flush()
        os.fsync(f.fileno())
    os.replace(f.name, path)


def identifier(value):
    require(ID.fullmatch(str(value)) and int(value) < 2**53, "Invalid Roblox asset ID")
    return int(value)


def read_model(item, directory):
    filename = item["name"] + "-" + item["digest"][:16] + ".rbxm"
    path = directory / filename
    require(item["file"] == filename and path.resolve() == path and path.is_file()
            and 0 < path.stat().st_size == item["size"] < 20_000_000, "Invalid model " + filename)
    data = path.read_bytes()
    require(data.startswith(b"<roblox!\x89\xff\r\n\x1a\n") and sha(data) == item["sha256"],
            "Changed model " + filename)
    return path, data


def title(item):
    return "CNOLM " + item["name"] + " " + item["digest"][:12]


def metadata(item):
    # Models upload as personal packages. No permission, distribution or sale calls.
    return dict(assetType="Model", displayName=title(item),
                description="CNOLM / Arcane Kids. " + item["name"] + " data. SHA256 " + item["digest"],
                creationContext=dict(creator=dict(userId=str(roblox.CREATOR)), expectedPrice=0))


def multipart(item, data, *, description=None, mime="model/x-rbxm"):
    boundary = "cnolm-" + secrets.token_hex(20)
    meta = json.dumps(description if description is not None else metadata(item), separators=(",", ":"))
    body = (f'--{boundary}\r\nContent-Disposition: form-data; name="request"\r\n'
            f'Content-Type: application/json\r\n\r\n{meta}\r\n'
            f'--{boundary}\r\nContent-Disposition: form-data; name="fileContent"; filename="{item["file"]}"\r\n'
            f'Content-Type: {mime}\r\n\r\n').encode() + data + f'\r\n--{boundary}--\r\n'.encode()
    return "multipart/form-data; boundary=" + boundary, body


class KeyCloud:
    """Explicit headless mode. API key is read once from a terminal, never a CLI option."""
    def __init__(self, key):
        require(key and re.fullmatch(r"[!-~]+", key), "Invalid Open Cloud key")
        self.headers = {"x-api-key": key}

    def get(self, path):
        return roblox.request(roblox.HOST, "GET", path, self.headers)

    def create(self, item, directory):
        _, data = read_model(item, directory)
        content, body = multipart(item, data)
        return roblox.request(roblox.HOST, "POST", CREATE, {**self.headers, "Content-Type": content}, body)


def read(api, path):
    for attempt in range(5):
        try:
            return api.get(path)
        except roblox.RemoteError as exc:
            if exc.status not in RETRY_READ or attempt == 4:
                raise
            time.sleep(2 ** attempt)


def check_private(api):
    roblox.private_target(read(api, roblox.UNIVERSE_PATH))


def asset_id(body):
    path = body.get("path", "")
    asset = identifier(body.get("assetId") or path.removeprefix("assets/"))
    require(path == f"assets/{asset}", "Inconsistent Roblox asset path")
    return asset


def model_info(api, asset):
    # Display name and description aren't guaranteed in the default field set.
    path = f"{CREATE}/{asset}"
    info = read(api, path)
    require(asset_id(info) == asset, "Wrong asset metadata response")
    if not info.get("displayName") or not info.get("description"):
        extra = read(api, path + "?readMask=description%2CdisplayName")
        require(asset_id(extra) == asset, "Wrong asset metadata response")
        info = {**info, "description":extra.get("description"), "displayName":extra.get("displayName")}
    return info


class ModerationRejected(ValidationError):
    pass


def check_asset(info, item, expected, *, details=None):
    details = metadata(item) if details is None else details
    require(asset_id(info) == expected and info.get("assetType") == details["assetType"], "Wrong asset type or ID")
    creator = info.get("creationContext", {}).get("creator", {})
    require(str(creator.get("userId")) == str(roblox.CREATOR) and not creator.get("groupId"),
            "Unexpected Roblox asset owner")
    require(info.get("state") != "Archived" and info.get("displayName") == title(item)
            and info.get("description") == details["description"], "Unrecognized or archived asset")
    state = (info.get("moderationResult") or {}).get("moderationState")
    if state == "Rejected":
        raise ModerationRejected(f'Roblox rejected {item["name"]} ({expected}). Automatic retries are disabled.')
    require(state in ("Reviewing", "Unspecified", None, "Approved"), "Unknown moderation state")
    return state == "Approved" and info.get("isPublished", True) is True


class Journal:
    """Persist before POST and after each operation. Lost replies are not retried."""
    section = "models"

    def validate_file(self, item, directory):
        read_model(item, directory)

    def inspect(self, api, item, asset):
        return check_asset(model_info(api, asset), item, asset)

    def __init__(self, path):
        self.path = path
        require(not path.is_symlink(), "Unexpected journal link")
        self.doc = json.loads(path.read_bytes()) if path.exists() else {"target": TARGET, self.section: {}}
        require(self.doc.get("target") == TARGET and isinstance(self.doc.get(self.section), dict),
                "Journal belongs to another place")

    def save(self):
        atomic_json(self.path, self.doc)

    def note(self, item, **values):
        self.doc[self.section][item["digest"]] = {"name": item["name"], **values}
        self.save()

    def find(self, item):
        return self.doc[self.section].get(item["digest"], {})

    def pending(self, api, item, operation, *, once=False):
        require(roblox.OP.fullmatch(operation), "Invalid operation path")
        deadline = time.monotonic() + 300
        delay = 1
        while time.monotonic() < deadline:
            body = read(api, "/assets/v1/" + operation)
            require(body.get("path", operation) == operation, "Wrong asset operation")
            if body.get("error"):
                self.note(item, state="failed", operation=operation)
                raise ValidationError(f'Roblox could not create {item["name"]}. See the operation log.')
            if body.get("done") is True:
                asset = asset_id(body["response"])
                self.note(item, state="created", asset=asset)
                return asset
            if once:
                return None
            time.sleep(delay)
            delay = min(10, delay * 2)
        raise TimeoutError("Roblox is still uploading. Run the command again to check the same operation.")

    def obtain(self, api, item, directory):
        row = self.find(item)
        if row.get("state") in ("created", "approved"):
            return identifier(row["asset"])
        if row.get("state") == "pending":
            return self.pending(api, item, row["operation"])
        require(not row or row.get("state") == "refused",
                f'No receipt for {title(item)}. Check Creator Hub before retrying. See docs/releasing.md.')
        self.validate_file(item, directory)
        self.note(item, state="sending")
        try:
            response = api.create(item, directory)
        except roblox.RemoteError as exc:
            if exc.status in REJECTED:
                self.note(item, state="refused", status=exc.status)
            raise
        op = response.get("path")
        require(isinstance(op, str) and roblox.OP.fullmatch(op), "Unconfirmed asset operation")
        self.note(item, state="pending", operation=op)
        return self.pending(api, item, op)

    def recover(self, api, item, value):
        # Only a human can reconcile a lost POST with the Creator Hub inventory.
        row = self.find(item)
        require(row.get("state") in ("sending", "failed", "pending"), "No ambiguous upload for this asset")
        if value == "absent":
            self.note(item, state="refused", verifiedAbsent=True)
            return
        asset = identifier(value)
        self.inspect(api, item, asset)
        self.note(item, state="created", asset=asset)


def register(api, journal, directory, plan, config, recover=None, wait=1800):
    check_private(api)
    if recover:
        name, value = recover
        match = [item for item in plan if item["name"] == name]
        require(len(match) == 1, "Unknown model to recover")
        journal.recover(api, match[0], value)
    registry = dict(config.get("assets", {}))
    versions = config["versions"]
    pending = {}
    for item in plan:
        digest = item["digest"]
        if digest in versions:
            continue
        asset = registry.get(digest)
        if not asset:
            previous = journal.find(item)
            check_private(api)
            print("Checking" if previous else "Uploading", item["name"], flush=True)
            asset = journal.obtain(api, item, directory)
        registry[digest] = asset
        pending[digest] = item
        print(item["name"], asset, flush=True)
    linked.resolve({"packs": plan}, versions, registry)
    deadline = time.monotonic() + wait
    last = None
    while pending:
        for digest, item in list(pending.items()):
            asset = registry[digest]
            info = model_info(api, asset)
            if check_asset(info, item, asset):
                journal.note(item, state="approved", asset=asset)
                del pending[digest]
        if pending:
            names = ", ".join(item["name"] for item in pending.values())
            if names != last:
                print("Waiting for Roblox approval · " + names, flush=True)
                last = names
            if time.monotonic() >= deadline:
                raise TimeoutError("Moderation is still in progress. Run the command later to resume from the saved receipts.")
            time.sleep(15)
    return {"profile": "linked", "versions": versions, "assets": registry}
