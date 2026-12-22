"""Owner-run CNOLM promotion. No assets in Git. Only Actions can write the place."""
import argparse
from contextlib import contextmanager
import fcntl
import getpass
import json
import os
from pathlib import Path
import re
import subprocess
import sys
from tempfile import TemporaryDirectory
import time

import assets
import build
import check
from check import ROOT, ValidationError, require, run
import deploy
import linked
import pack
import receive
import roblox
import studio_cloud

STATE = ROOT / "build/PrivateUpload"
CONFIG = ROOT / linked.VERSIONS
REPO = deploy.REPO
URL = "https://github.com/" + REPO
PLAY = f"https://www.roblox.com/games/{build.PLACE}/CNOLM"
SETUP = {
    ".github/README.md", ".gitignore", "ci/assets.py", "ci/publish.py", "ci/studio_cloud.py",
    "ci/test_publish.py", "ci/test_studio_cloud.py", "ci/test_release.py", "ci/roblox.py",
    "ci/deploy.py", "ci/linked.py", "ci/load_test.luau", "ci/pack.py", "delivery/Load.server.luau",
    linked.VERSIONS, linked.LAYOUT, "ci/content.lock.json",
}


@contextmanager
def locked():
    require(not os.getenv("GITHUB_ACTIONS"), "Run the uploader on the owner's Mac, outside Actions")
    require(STATE.resolve() == STATE, "Unexpected upload state directory")
    STATE.mkdir(mode=0o700, parents=True, exist_ok=True)
    with (STATE / "lock").open("a") as lock:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            raise ValidationError("Загрузка уже запущена в другом терминале.") from None
        yield


def git(*args):
    proc = subprocess.run(["git", *args], cwd=ROOT, capture_output=True, timeout=120,
                          env=dict(os.environ, GIT_TERMINAL_PROMPT="0"))
    require(proc.returncode == 0, "git " + args[0] + " завершился ошибкой. Проверь состояние main и доступ к origin.")
    return proc.stdout.decode().strip()


def clean():
    require(git("branch", "--show-current") == "main", "Для первой загрузки нужна ветка main.")
    require(not git("status", "--porcelain"), "Есть незавершённые изменения. Команда не будет их коммитить.")
    require(git("rev-parse", "--show-toplevel") == str(ROOT), "Unexpected Git worktree")
    check.check_index()
    check.sources()
    return git("rev-parse", "HEAD")


def github(path):
    env = dict(os.environ, GH_PROMPT_DISABLED="1", GH_NO_UPDATE_NOTIFIER="1")
    env.pop("GH_DEBUG", None)
    proc = subprocess.run(["gh", "api", "--hostname", "github.com", "--method", "GET",
                           "repos/" + REPO + path], env=env, cwd=ROOT, capture_output=True, timeout=45)
    require(proc.returncode == 0, "GitHub CLI не смог прочитать " + REPO + path.split("?")[0])
    return json.loads(proc.stdout)


def remote():
    repo = github("")
    require(str(repo["id"]) == str(deploy.REPO_ID) and repo["owner"]["id"] == deploy.OWNER_ID and
            repo["private"] is True and repo["full_name"] == REPO and repo["default_branch"] == "main"
            and not repo.get("archived") and repo["permissions"]["push"], "Нужен приватный ch3pasov/cnolm с правом push.")
    revision = github("/git/ref/heads/main")["object"]["sha"]
    require(re.fullmatch("[a-f0-9]{40}", revision), "Invalid remote revision")
    return revision


def preflight(local, *, allowed=None):
    allowed = SETUP if allowed is None else allowed
    for args in ((), ("--push",)):
        require(git("remote", "get-url", *args, "--all", "origin") in
                {"git@github.com:" + REPO + ".git", URL + ".git"}, "Неверный origin.")
    head = remote()
    require(git("ls-remote", "origin", "refs/heads/main").split() == [head, "refs/heads/main"],
            "Несовпадение main между Git и GitHub.")
    if local != head:
        require(git("merge-base", head, local) == head, "Удалённая main изменилась. Загрузка остановлена.")
        changed = set(git("diff", "--name-only", head, local).splitlines())
        require(changed and changed <= allowed and not git("rev-list", "--merges", head+".."+local),
                "Локально есть другие коммиты. Выпусти их отдельно.")
        # Check each commit, not only the final tree. A removed file can persist in history.
        for rev in git("rev-list", head+".."+local).splitlines():
            paths = git("diff-tree", "--no-commit-id", "-r", "--name-only", rev).splitlines()
            require(set(paths) <= allowed, "Найдены посторонние файлы в истории.")
            for path in paths:
                require(git("rev-parse", rev+":"+path) == git("rev-parse", local+":"+path),
                        "Найдены промежуточные изменения. Проверь историю перед отправкой.")
    workflow = github("/actions/workflows/roblox.yml")
    require(workflow["id"] == receive.WORKFLOW and workflow["state"] == "active", "CNOLM Actions отключён.")
    require(any(s["name"]=="ROBLOX_API_KEY" for s in github("/actions/secrets?per_page=100")["secrets"]),
            "Не найден ROBLOX_API_KEY в GitHub Actions.")
    print("GitHub ·", REPO, "· private · main", head[:8], "· Actions OK", flush=True)
    return head


def local_models(media=None):
    source = media or next((p for p in (ROOT / "build/FromGitHub/CNOLM.rbxl", ROOT / "build/CNOLM.rbxl",
                               ROOT / "src/Race") if p.exists()), None)
    require(source and source.resolve() == source, "Не найдена локальная полная версия CNOLM.")
    return pack.create(source)


def validate_shell(config, directory, models):
    layout, _ = linked.config(allow_missing=True)
    require(config["profile"] == "linked", "A full release is required")
    rows = linked.resolve(layout, config["versions"], config.get("assets"))
    require(len(rows) == len(models) == 8 and
            all(all(row[k] == item[k] for k in ("name","digest","count")) for row,item in zip(rows, models)),
            "Incomplete content plan")
    files = linked.linked_files(check.sources(), layout, rows)
    fingerprint = build.digest(files)
    with TemporaryDirectory(prefix="verify-", dir=STATE) as prefix:
        work = Path(prefix)
        build.prepare(work, files, "owner-check", fingerprint, profile="linked")
        run("rojo", "build", "cloud.project.json", "-o", "CNOLM.rbxl", cwd=work)
        build.inspect_binary(work, "owner-check", fingerprint, profile="linked")
        require(10000 < (work / "CNOLM.rbxl").stat().st_size < 5*1024*1024, "Unexpected release size")
        for name in ("ci/content.lock.json", "ci/load_test.luau", "delivery/Gate.luau", "tests/packed.luau"):
            dest = work / name
            dest.parent.mkdir(exist_ok=True)
            dest.write_bytes((ROOT / name).read_bytes())
        (work / "layout.json").write_bytes((ROOT / linked.LAYOUT).read_bytes())
        (work / "models").mkdir()
        for item in models:
            _, data = assets.read_model(item, directory)
            (work / "models" / (item["name"] + ".rbxm")).write_bytes(data)
        run("lune", "run", "ci/load_test", cwd=work)
    return fingerprint


def save_registry(config, base, journal):
    require(clean() == base, "main изменилась во время загрузки.")
    if json.loads(CONFIG.read_bytes()) == config:
        return base
    require(config["profile"] == "linked" and all(t["asset"] or t["version"]
            for t in linked.resolve(linked.config(allow_missing=True)[0], config["versions"], config.get("assets"))),
            "Missing Roblox model registrations")
    before = CONFIG.read_bytes()
    assets.atomic_json(CONFIG, config)
    # --only excludes every unrelated staged path, even if edited concurrently.
    try:
        git("commit", "--only", "-m", "Activate the full private CNOLM game with verified model IDs",
            "--", linked.VERSIONS)
    except BaseException:
        if git("rev-parse", "HEAD") == base and json.loads(CONFIG.read_bytes()) == config:
            CONFIG.write_bytes(before)
        raise
    head = clean()
    require(git("rev-parse", "HEAD^") == base and git("diff", "--name-only", base, head) == linked.VERSIONS
            and json.loads(CONFIG.read_bytes()) == config, "Некорректный локальный коммит. Push отменён.")
    journal.doc["commit"] = head
    journal.save()
    return head


def delivery(head, fingerprint):
    rows = github("/deployments?environment=" + deploy.ENVIRONMENT + "&per_page=1")
    require(rows, "GitHub не вернул подтверждения публикации.")
    row = rows[0]
    payload = row["payload"]
    if isinstance(payload, str):
        payload = json.loads(payload)
    # A code-identical commit can legitimately reuse the preceding deployment.
    require(row["sha"] == payload["commit"] and payload.get("profile") == "linked" and
            payload["universe"] == build.UNIVERSE and payload["place"] == build.PLACE and
            payload["content"] == fingerprint and
            (head == row["sha"] or git("merge-base", row["sha"], head) == row["sha"]),
            "GitHub не подтвердил полную сборку CNOLM для этой main.")
    statuses = github(f'/deployments/{int(row["id"])}/statuses?per_page=1')
    require(statuses and statuses[0]["state"] == "success", "Нет подтверждения от Roblox.")
    result = statuses[0]["description"]
    require(result.startswith(deploy.PREFIX) and roblox.VERSION.fullmatch(result[len(deploy.PREFIX):]),
            "Не получен номер версии Roblox.")
    return dict(commit=head, deployment=row["sha"], content=fingerprint, place=build.PLACE,
                universe=build.UNIVERSE, profile="linked", version=int(result[len(deploy.PREFIX):]),
                sha256=payload["sha256"])


def await_actions(head, fingerprint, timeout=1050):
    path = f"/actions/workflows/roblox.yml/runs?branch=main&head_sha={head}&per_page=20"
    deadline = time.monotonic() + timeout
    announced = None
    while time.monotonic() < deadline:
        runs = github(path)["workflow_runs"]
        row = next((r for r in runs if r["head_sha"] == head and r["head_branch"] == "main"
                    and r["event"] in ("push", "workflow_dispatch") and r["workflow_id"] == receive.WORKFLOW), None)
        if row:
            if announced != row["id"]:
                print(URL+"/actions/runs/"+str(row["id"]), flush=True)
                announced = row["id"]
            if row["status"] == "completed":
                require(row["conclusion"] == "success", "Actions не завершился успешно. Проверь лог запуска выше.")
                run_id = receive.select_run(head, [row])
                require(remote() == head, "За время доставки main изменилась.")
                return {**delivery(head, fingerprint), "run":run_id}
        time.sleep(8)
    raise TimeoutError("Actions ещё не подтвердил доставку. Повтори ту же команду, чтобы проверить результат.")


def send(base, head, fingerprint, *, allowed=None):
    require(clean() == head, "main изменилась перед отправкой.")
    current = remote()
    require(current in (base, head), "Удалённая main изменилась. Push отменён.")
    if current != head:
        require((preflight(head) if allowed is None else preflight(head, allowed=allowed)) == base,
                "Проверь актуальность main.")
        # Explicit refspec, ordinary fast-forward only. No tags or other branches.
        git("-c", "push.followTags=false", "push", "--no-follow-tags", "origin", head+":refs/heads/main")
    receipt = await_actions(head, fingerprint)
    assets.atomic_json(STATE / "release.json", receipt)
    print("Roblox подтвердил версию", receipt["version"], "·", PLAY, flush=True)
    return receipt


@contextmanager
def cloud(terminal_key):
    if terminal_key:
        require(sys.stdin.isatty() and sys.stderr.isatty(), "Ввод ключа доступен только в локальном терминале.")
        import warnings
        with warnings.catch_warnings():
            warnings.simplefilter("error", getpass.GetPassWarning)
            yield assets.KeyCloud(getpass.getpass("Временный ключ Open Cloud (ввод скрыт) — "))
    else:
        print(studio_cloud.HELP, "\n", pack.OUTPUT, flush=True)
        with studio_cloud.Client() as rpc:
            api = studio_cloud.StudioCloud(rpc)
            try:
                api.connect()
                yield api
            finally:
                if api.opened:
                    try:
                        api.close_own_place()
                    except Exception:
                        print("Закрой открытый для загрузки плейс в Studio вручную.", file=sys.stderr)


def studio_access(api, operation):
    # A denied request can only be retried after the owner changes Studio settings.
    # A timeout or an unknown write result never reaches this path.
    try:
        return operation()
    except roblox.RemoteError as exc:
        if exc.status != 403 or not isinstance(api, studio_cloud.StudioCloud) or not sys.stdin.isatty():
            raise
        print(studio_cloud.HELP, "\n", pack.OUTPUT)
        if input("Если ты изменил разрешения, введи OK для повтора. Enter — выход. ").strip() != "OK":
            raise
    return operation()


def execute(args):
    head = clean()
    layout, entries = linked.config(allow_missing=True)
    current = json.loads(CONFIG.read_bytes())
    upstream = preflight(head) if not args.check else None
    if args.github:
        return
    active = current["profile"] == "linked" and all(e["asset"] or e["version"] for e in entries)
    if not args.check and active and upstream == head:
        print("Полная конфигурация уже в main. Проверяю статус, файлы не отправляются.")
        return send(upstream, head, build.digest(build.bundle(check.sources())))
    models = local_models(getattr(args, "media", None))
    if args.check:
        preview = current if active else dict(profile="linked", versions={},
              assets={row["digest"]:1000+i for i,row in enumerate(layout["packs"])})
        validate_shell(preview, pack.OUTPUT, models)
        print("Локальная проверка пройдена. Все 8 пакетов доступны. Ничего не отправлено.")
        return
    journal = assets.Journal(STATE / "journal.json")
    print("Цель — закрытая CNOLM, плейс", build.PLACE, "·", URL, flush=True)
    print("В Roblox пойдут только отсутствующие модели. В main — код и ID. Actions обновит игру.")
    print("Запускай загрузку только при наличии прав на материалы по условиям Roblox.")
    require(sys.stdin.isatty(), "Запусти из Terminal.")
    with cloud(args.key) as api:
        studio_access(api, lambda: assets.check_private(api))
        confirmation = input("Доступ PRIVATE проверен. Введи CNOLM для загрузки или Enter для отмены — ")
        require(confirmation.strip() == "CNOLM", "Загрузка отменена.")
        config = studio_access(api, lambda: assets.register(api, journal, pack.OUTPUT, models, current, args.recover))
        fingerprint = validate_shell(config, pack.OUTPUT, models)
        require(remote() == upstream, "Удалённая main изменилась за время проверки.")
        studio_access(api, lambda: assets.check_private(api))
        commit = save_registry(config, head, journal)
    return send(upstream, commit, fingerprint)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    group = parser.add_mutually_exclusive_group()
    group.add_argument("--check", action="store_true", help="offline verification; no network or credentials")
    group.add_argument("--github", action="store_true", help="read-only repository and workflow check")
    group.add_argument("--key", action="store_true", help="use a locally prompted Open Cloud key instead of Studio")
    parser.add_argument("--recover", nargs=2, metavar=("NAME", "ID_OR_ABSENT"), help="reconcile an ambiguous POST")
    parser.add_argument("--media", type=lambda path: Path(path).resolve(), help="local reviewed .rbxl or Race directory")
    args = parser.parse_args()
    require(not (args.recover and (args.check or args.github)), "Recovery is only available when uploading")
    with locked():
        execute(args)


if __name__ == "__main__":
    try:
        main()
    except (ValidationError, TimeoutError, roblox.Rejected, roblox.RemoteError) as exc:
        print("Остановлено —", exc, file=sys.stderr)
        if isinstance(exc, roblox.RemoteError) and exc.status in (401, 403):
            print("Проверь разрешения и аккаунт владельца CNOLM.", file=sys.stderr)
        sys.exit(1)
    except (KeyboardInterrupt, EOFError):
        print("Остановлено. Принятые операции останутся в журнале.", file=sys.stderr)
        sys.exit(130)
    except Exception as exc:
        print("Остановлено —", type(exc).__name__, "· проверь build/PrivateUpload и GitHub Actions.", file=sys.stderr)
        sys.exit(1)
