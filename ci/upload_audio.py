"""Upload verified WAVs once from a local terminal. Git receives only approved IDs."""
import argparse
from io import BytesIO
import json
import os
from pathlib import Path
import sys
from tempfile import NamedTemporaryFile, TemporaryDirectory
import time
import wave

import assets
import audio_registry as registry
import build
import check
from check import ROOT, ValidationError, require
import publish
import roblox

AUDIO = ROOT / "assets/Audio"
REGISTRY = ROOT / registry.PATH
JOURNAL = publish.STATE / "audio.json"
ALLOWED = {registry.PATH}
PRIORITY = (*registry.FIRST, "LongStanding", "sfxselect", "sfxswipe", "bedLounge", "bedStation",
            "NVRK", "Recovery", "sfxjump", "sfxslide", "sfxboost", "sfxthrust", "sfxwind", "sfxland")


def plan():
    rows = registry.catalogue()
    keys = [*PRIORITY, *sorted(set(rows) - set(PRIORITY))]
    return [dict(name=k, digest=rows[k]["sha256"], file=rows[k]["file"]) for k in keys]


def read_audio(item, directory):
    path = directory / item["file"]
    require(path.resolve() == path and path.is_relative_to(directory) and path.is_file()
            and 44 < path.stat().st_size < 20_000_000, "Проверь WAV — " + item["file"])
    data = path.read_bytes()
    require(build.sha(data) == item["digest"], "WAV изменился — " + item["file"])
    with wave.open(BytesIO(data), "rb") as f:
        rate, frames = f.getframerate(), f.getnframes()
        require(f.getnchannels() in (1, 2) and f.getsampwidth() == 2 and f.getcomptype() == "NONE"
                and 0 < rate <= 48000 and 0 < frames < 420 * rate
                and len(f.readframes(frames)) == frames * f.getnchannels() * 2, "Bad PCM " + item["file"])
        return data, frames / rate


def validate_local(items):
    index = json.loads((ROOT / "src/Race/Notation/Index.txt").read_bytes())
    names = {v[0] for v in index["songs"].values()} | {v[0] for v in index["ambience"].values()}
    names.update("sfx" + key for key in index["effects"])
    require(names == {i["name"] for i in items} and len(names) == len(items), "Audio cue mismatch")
    total = 0
    for item in items:
        data, duration = read_audio(item, AUDIO)
        require(abs(index[item["name"]]["duration"] - duration) < .001, "Audio length mismatch " + item["name"])
        total += len(data)
    print(f"Проверены {len(items)} WAV · {total:,} байт · треки, фон и SFX", flush=True)


def metadata(item):
    return dict(assetType="Audio", displayName=assets.title(item),
                description="CNOLM / Arcane Kids. " + item["name"] + " audio. SHA256 " + item["digest"],
                creationContext=dict(creator=dict(userId=str(roblox.CREATOR)), expectedPrice=0))


class AudioCloud:
    def __init__(self, api):
        self.api = api

    def get(self, path):
        return self.api.get(path)

    def create(self, item, directory):
        data, _ = read_audio(item, directory)
        content, body = assets.multipart({"file": Path(item["file"]).name}, data,
                                         description=metadata(item), mime="audio/wav")
        return roblox.request(roblox.HOST, "POST", assets.CREATE,
                              {**self.api.headers, "Content-Type": content}, body)


class AudioJournal(assets.Journal):
    section = "audio"

    def validate_file(self, item, directory):
        read_audio(item, directory)

    def inspect(self, api, item, asset):
        info = assets.model_info(api, asset)
        return assets.check_asset(info, item, asset, details=metadata(item))


def register(api, journal, items, current, *, recover=None, approved_only=False, wait=900):
    assets.check_private(api)
    if recover:
        name, value = recover
        match = [item for item in items if item["name"] == name and name not in current]
        require(len(match) == 1, "Неизвестная или уже подключённая запись.")
        journal.recover(api, match[0], value)
    missing = [i for i in items if i["name"] not in current]
    pending = {}
    limited = None
    for n, item in enumerate(missing, 1):
        name = item["name"]
        row = journal.find(item)
        status = row.get("state")
        read_only = approved_only or limited is not None
        if status == "rejected" or (read_only and status not in ("created", "approved", "pending")):
            continue
        print(f"{n}/{len(missing)} · {name} ·", "проверка" if status else "загрузка", flush=True)
        if not status or status == "refused":
            assets.check_private(api)
        try:
            if read_only and status == "pending":
                # A POST was acknowledged before the previous run stopped.
                # Check it once without holding up the other accepted clips.
                asset = journal.pending(api, item, row["operation"], once=True)
                if asset is None:
                    print("Roblox ещё обрабатывает запись", name, flush=True)
                    continue
            else:
                asset = journal.obtain(api, item, AUDIO)
        except roblox.RemoteError as exc:
            # Only a definite refusal to create an asset allows a partial release.
            # A throttled read, lost POST or privacy failure must still stop the run.
            row = journal.find(item)
            if exc.status != 429 or row.get("state") != "refused" or row.get("status") != 429:
                raise
            limited = exc
            print("Roblox ограничил загрузку (HTTP 429). Проверяю уже принятые записи. "
                  "Когда лимит снимут, повтори Upload.command --audio.", flush=True)
            continue
        require(asset not in current.values() and asset not in pending, "Duplicate audio asset")
        pending[asset] = item
        print(name, asset, flush=True)
    if limited and not pending:
        raise limited
    active = dict(current)
    deadline = time.monotonic() + wait
    while pending:
        for asset, item in list(pending.items()):
            try:
                approved = journal.inspect(api, item, asset)
            except assets.ModerationRejected as exc:
                journal.note(item, state="rejected", asset=asset)
                print(exc, flush=True)
                del pending[asset]
                continue
            if approved:
                journal.note(item, state="approved", asset=asset)
                active[item["name"]] = asset
                del pending[asset]
        if not pending or approved_only:
            break
        print("На проверке Roblox —", ", ".join(i["name"] for i in pending.values()), flush=True)
        if time.monotonic() >= deadline:
            break
        time.sleep(25)
    return active


def verify(ids):
    require(build.PROFILE == "linked", "Полный плейс ещё не подключён.")
    files = build.bundle(check.sources())
    registry.install(files, registry.render(ids))
    fingerprint = build.digest(files)
    with TemporaryDirectory(prefix="verify-audio-", dir=publish.STATE) as temp:
        work = Path(temp)
        build.prepare(work, files, "audio-check", fingerprint, profile="linked")
        check.run("rojo", "build", "cloud.project.json", "-o", "CNOLM.rbxl", cwd=work)
        build.inspect_binary(work, "audio-check", fingerprint, profile="linked")
    return fingerprint


def write(data):
    require(not REGISTRY.is_symlink(), "Unexpected registry link")
    with NamedTemporaryFile(dir=REGISTRY.parent, delete=False) as f:
        f.write(data)
        f.flush()
        os.fsync(f.fileno())
    os.chmod(f.name, 0o644)
    os.replace(f.name, REGISTRY)


def commit(head, ids):
    data = registry.render(ids)
    require(publish.clean() == head, "Во время загрузки изменилась main.")
    old = REGISTRY.read_bytes()
    if old == data:
        return head
    require(registry.parse(old).items() <= ids.items(), "Изменился реестр звука.")
    write(data)
    try:
        publish.git("commit", "--only", "-m", f"Connect {len(ids)} verified Roblox audio recordings",
                    "--", registry.PATH)
    except BaseException:
        if publish.git("rev-parse", "HEAD") == head and REGISTRY.read_bytes() == data:
            write(old)
        raise
    new = publish.clean()
    require(publish.git("diff", "--name-only", head, new) == registry.PATH and REGISTRY.read_bytes() == data,
            "Неожиданные изменения. Push отменён.")
    return new


def execute(args):
    current = registry.parse(REGISTRY.read_bytes())
    items = plan()
    if args.check:
        validate_local(items)
        # Non-persisted test IDs exercise the exact build path, including early audio.
        verify({item["name"]: n for n, item in enumerate(items, 10001)})
        check.run("lune", "run", "ci/client_test")
        print(f"Подключено {len(current)}/{len(items)}. Локальная проверка завершена. Ничего не отправлено.")
        return
    head = publish.clean()
    upstream = publish.preflight(head, allowed=ALLOWED)
    if head != upstream or len(current) == len(items):
        print("Проверяю доставку уже подключённых записей. WAV не отправляются.")
        return publish.send(upstream, head, verify(current), allowed=ALLOWED)
    validate_local(items)
    journal = AudioJournal(JOURNAL)
    print(f"Закрытая CNOLM · {build.PLACE} · в игре {len(current)}/{len(items)} записей")
    print("Оригиналы идут в Roblox. В приватный GitHub попадут только ID и контрольные суммы.")
    print("Ключ Open Cloud владельца · universe:read, asset:read, asset:write.")
    if not args.approved_only:
        print("Продолжай только при наличии прав на загрузку записей и музыки в Roblox.")
        print("https://en.help.roblox.com/hc/en-us/articles/23359485439124-Audio-Upload-License-Agreement")
    with publish.cloud(True) as client:
        api = AudioCloud(client)
        assets.check_private(api)
        message = "подключения одобренных записей" if args.approved_only else "подтверждения прав и загрузки"
        require(input(f"Плейс PRIVATE. Введи CNOLM для {message} или Enter для отмены — ").strip() == "CNOLM",
                "Отменено.")
        active = register(api, journal, items, current, recover=args.recover, approved_only=args.approved_only)
        print(f"Проверено для игры {len(active)}/{len(items)}.")
        if len(active) < len(items):
            print("Остались —", ", ".join(i["name"] for i in items if i["name"] not in active))
            print("После модерации повтори Upload.command --audio --approved-only. Новых загрузок не будет.")
        if active == current:
            print("Новых одобренных записей нет. Игра не изменена.")
            return
        fingerprint = verify(active)
        require(publish.remote() == upstream, "Удалённая main изменилась.")
        assets.check_private(api)
        new = commit(head, active)
    return publish.send(upstream, new, fingerprint, allowed=ALLOWED)


def main():
    parser = argparse.ArgumentParser(description=__doc__, allow_abbrev=False)
    group = parser.add_mutually_exclusive_group()
    group.add_argument("--check", action="store_true", help="проверка без сети и ключа")
    group.add_argument("--approved-only", action="store_true", help="подключить одобренные без новых загрузок")
    group.add_argument("--recover", nargs=2, metavar=("NAME", "ID_OR_ABSENT"), help="сверка потерянного ответа")
    args = parser.parse_args()
    with publish.locked():
        execute(args)


if __name__ == "__main__":
    try:
        main()
    except (ValidationError, TimeoutError, roblox.Rejected, roblox.RemoteError) as exc:
        print("Остановлено —", exc, file=sys.stderr)
        if isinstance(exc, roblox.RemoteError) and exc.status in (401, 403):
            print("Проверь срок ключа и доступ владельца к CNOLM и аудио.", file=sys.stderr)
        if isinstance(exc, roblox.RemoteError) and exc.status == 429:
            print("Лимит Roblox. Дождись сброса перед повтором.", file=sys.stderr)
        print("Уже принятые записи учтены. Для одобренных — Upload.command --audio --approved-only.", file=sys.stderr)
        sys.exit(1)
    except (KeyboardInterrupt, EOFError):
        print("Остановлено. Принятые операции останутся в журнале.", file=sys.stderr)
        sys.exit(130)
    except Exception as exc:
        print("Остановлено —", type(exc).__name__, "· проверь build/PrivateUpload и GitHub Actions.", file=sys.stderr)
        sys.exit(1)
