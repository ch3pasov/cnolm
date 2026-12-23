"""Release the checked artifact only from the original CNOLM main branch."""
import json
import os
import re
import sys
import time

from build import OUT, PLACE, UNIVERSE, PROFILE, bundle, candidate, digest, require, sources
from check import ValidationError
import roblox

REPO = "ch3pasov/cnolm"
OWNER_ID = 50632903
REPO_ID = 1506297415
# This stable identifier keeps all pre-launch deployment receipts available.
ENVIRONMENT = "cnolm-private"
DASHBOARD = f"https://create.roblox.com/dashboard/creations/experiences/{UNIVERSE}/overview"
PREFIX = "Published place version "


def trusted_repository(repo):
    """GitHub returns the same numeric identity before and after launch."""
    return (isinstance(repo, dict) and repo.get("id") == REPO_ID
            and repo.get("full_name") == REPO and repo.get("fork") is False
            and isinstance(repo.get("owner"), dict) and repo["owner"].get("id") == OWNER_ID
            and type(repo.get("private")) is bool and not repo.get("archived"))


def context(env):
    require(env["GITHUB_ACTIONS"] == "true" and env["GITHUB_REPOSITORY"] == REPO, "Wrong repository")
    require(env.get("GITHUB_REPOSITORY_ID") == str(REPO_ID) and
            env.get("GITHUB_REPOSITORY_OWNER_ID") == str(OWNER_ID), "Unexpected repository or owner")
    require(env["GITHUB_REF"] == "refs/heads/main", "Only main is deployable")
    require(env.get("GITHUB_WORKFLOW_REF") == f"{REPO}/.github/workflows/roblox.yml@refs/heads/main",
            "Unexpected deployment workflow")
    require(env["GITHUB_EVENT_NAME"] in ("push", "workflow_dispatch"), "Invalid event")
    require(re.fullmatch("[a-f0-9]{40}", env["GITHUB_SHA"]), "Invalid commit")
    require(re.fullmatch("[0-9]+", env["GITHUB_RUN_ID"]), "Invalid run ID")


class Ledger:
    def __init__(self, token, run_id):
        self.headers = {"Authorization": "Bearer " + token, "Accept": "application/vnd.github+json",
                        "Content-Type": "application/json"}
        self.run_url = f"https://github.com/{REPO}/actions/runs/{run_id}"

    def api(self, path, data=None):
        body = None if data is None else json.dumps(data).encode()
        # A transient GET is safe to retry. A lost write may already be in
        # the deployment ledger, so the next run must inspect it first.
        for attempt in range(3):
            try:
                return roblox.request("api.github.com", "GET" if data is None else "POST",
                                      f"/repos/{REPO}{path}", self.headers, body)
            except roblox.RemoteError as exc:
                if data is not None or attempt == 2 or exc.status not in (0, 408, 500, 502, 503, 504):
                    raise
                time.sleep(2**attempt)

    def current(self, revision):
        info = self.api("")
        require(trusted_repository(info) and info.get("default_branch") == "main",
                "Repository identity or default branch changed")
        return self.api("/git/ref/heads/main")["object"]["sha"] == revision

    def create(self, record):
        response = self.api("/deployments", dict(
            ref=record["commit"], environment=ENVIRONMENT, auto_merge=False,
            required_contexts=[], production_environment=False,
            description=f"CNOLM · {PROFILE} · {record['content'][:12]}", payload=record))
        require(response.get("sha") == record["commit"], "No deployment record")
        return int(response["id"])

    def status(self, identifier, state, text):
        data = dict(state=state, description=text, log_url=self.run_url,
                    environment_url=DASHBOARD, auto_inactive=False)
        write = self.api(f"/deployments/{int(identifier)}/statuses", data)
        require(write["state"] == state, "Could not confirm GitHub deployment status")

    def previous(self):
        # Check only the most recent effective release. A -> B -> A must publish A.
        page = 1
        while True:
            rows = self.api(f"/deployments?environment={ENVIRONMENT}&per_page=25&page={page}")
            for row in rows:
                identifier = int(row["id"])
                statuses = self.api(f"/deployments/{identifier}/statuses?per_page=1")
                latest = statuses[0] if statuses else {}
                if latest.get("state") == "failure":
                    continue  # Roblox explicitly rejected it or main moved before the upload.
                payload = row["payload"]
                if isinstance(payload, str):
                    payload = json.loads(payload)
                require(payload.get("place") == PLACE and payload.get("universe") == UNIVERSE,
                        "Unexpected deployment destination")
                return identifier, payload, latest
            if len(rows) < 25:
                return None
            page += 1


def confirm(ledger, identifier, op, key):
    try:
        version = roblox.finish(op, key)
    except roblox.Rejected as exc:
        ledger.status(identifier, "failure", str(exc))
        raise
    ledger.status(identifier, "success", PREFIX + str(version))
    return version


def repair_requested(env):
    return env.get("GITHUB_EVENT_NAME") == "workflow_dispatch" and env.get("REPAIR") == "true"


def deploy(ledger, record, data, key, *, repair=False):
    revision = record["commit"]
    if not ledger.current(revision):
        return "Skipped stale commit. A newer main revision exists."
    prior = ledger.previous()
    if prior:
        identifier, old, status = prior
        require(old.get("profile") != "linked" or record.get("profile") == "linked",
                "A full release already exists. Refusing to replace it with the test course.")
        desc = status.get("description") or ""
        state = status.get("state")
        if state == "in_progress" and roblox.OP.fullmatch(desc):
            require(key, "Missing ROBLOX_API_KEY")
            try:
                version = confirm(ledger, identifier, desc, key)
            except roblox.RemoteError as exc:
                if exc.host != roblox.HOST or exc.status not in (404, 410):
                    raise
                if not repair:
                    raise RuntimeError("Operation expired. Check Creator Hub before a manual repair.") from None
                ledger.status(identifier, "error", "Expired operation superseded by manual repair")
            else:
                if old["content"] == record["content"]:
                    return f"Confirmed existing Roblox operation, version {version}. No new upload."
        elif state == "success":
            require(desc.startswith(PREFIX) and roblox.VERSION.fullmatch(desc[len(PREFIX):]),
                    "Unrecognized version receipt")
            if old["content"] == record["content"] and not repair:
                return f"Unchanged. Roblox version {desc[len(PREFIX):]} retained. No upload."
        elif not repair:
            raise RuntimeError("Previous delivery is unconfirmed. Check Creator Hub before a manual repair.")
    require(key and key.strip() == key and re.fullmatch(r"[!-~]+", key), "Missing or invalid ROBLOX_API_KEY")
    if record.get("profile") == "linked":
        roblox.verify_delivery(key)
    identifier = ledger.create(record)
    if not ledger.current(revision):
        ledger.status(identifier, "failure", "Superseded before upload")
        return "Skipped superseded candidate."
    # A lost PATCH response is ambiguous. Never automatically resend a write.
    ledger.status(identifier, "in_progress", "Sending place. Awaiting operation ID")
    try:
        op = roblox.start(data, key)
    except roblox.Rejected as exc:
        ledger.status(identifier, "failure", str(exc))
        raise
    # Persist the operation so reruns can finish polling after a network outage.
    ledger.status(identifier, "in_progress", op)
    version = confirm(ledger, identifier, op, key)
    return f"Roblox confirmed place {PLACE}, version {version}."


def main():
    env = os.environ
    context(env)
    key = env.pop("ROBLOX_API_KEY", "")
    ledger = Ledger(env.pop("GH_TOKEN"), env["GITHUB_RUN_ID"])
    record, data = candidate(OUT, env["GITHUB_SHA"], digest(bundle(sources())))
    message = deploy(ledger, record, data, key, repair=repair_requested(env))
    print(message)
    with open(env["GITHUB_STEP_SUMMARY"], "a") as fp:
        print(f"### [CNOLM · {PROFILE}]({DASHBOARD})\n\n{message}\n", file=fp)
        print(f"Commit `{record['commit']}`  \nContent `{record['content']}`  \nBinary `{record['sha256']}`", file=fp)


if __name__ == "__main__":
    try:
        main()
    except (roblox.RemoteError, roblox.Rejected, TimeoutError, RuntimeError, ValidationError) as exc:
        print("Release stopped:", exc, file=sys.stderr)
        raise SystemExit(1)
    except Exception as exc:
        print("Release validation failed:", type(exc).__name__, file=sys.stderr)
        raise SystemExit(1)
