[CNOLM](../.github/README.md) · [Making of](porting.md) · [Actions](https://github.com/ch3pasov/cnolm/actions/workflows/roblox.yml)

# Building CNOLM

Choose a path by what you want to run.

| Goal | What you need | Where to start |
| --- | --- | --- |
| Play the campaign | A Roblox account | [Play on Roblox](https://www.roblox.com/games/94537388263215/CRAP-No-One-Loves-Me) |
| Try the physics in Studio | A clone and the tools below | [Practice track](#practice-track) |
| Test a change or a pull request | The same clone and tools | [Source checks](#source-checks) |
| Build the full campaign locally | A compatible local copy of the campaign data | [Local campaign](#local-campaign) |
| Maintain the live release | Access to the original project | [Production](#production) |

## Practice track

Use a Git checkout. The build reads the list of tracked files and records the commit, so a source ZIP alone won't work. Install Python 3.9 or newer, Git with `ls-files --format`, [Rojo](https://github.com/rojo-rbx/rojo/releases/tag/v7.8.1) and [Lune](https://github.com/lune-org/lune/releases/tag/v0.10.5). The tool versions are pinned in [rokit.toml](../rokit.toml). Run these commands in the project root.

```sh
rojo --version
lune --version
python3 ci/build.py --practice
```

The script drives the [test course](../cloud/RangeSession.luau), checks the finish, builds a place with Rojo and reads the serialized scripts back. Open **`build/Practice/CNOLM-Practice.rbxl`** in Roblox Studio and press **F5**. Steer with **W A S D**, jump with **C**, dive with **V** and restart with **R**. Try a quick direction change in midair.

This course shares the campaign's simulation and controls. It supplies its own road and scenery. You can build it without a Roblox key, the original Windows game or the campaign data.

## Source checks

```sh
python3 -m unittest discover -s ci -p 'test_*.py'
python3 ci/check.py
python3 ci/build.py
python3 ci/build.py --verify build/Cloud
```

The Python tests cover the build, asset registries, recovery and deployment safeguards. The [source check](../ci/check.py) examines both the index and the working tree, compiles Luau and runs the smaller regressions. The default build creates a code-only Roblox place and a receipt in `build/Cloud/`. The [linked profile](../ci/versions.json) expects the production game's access to separate Roblox assets. For a standalone test, use `--practice`.

New files require an explicit path in [the allowlist](../.gitignore). Stage only the intended changes and inspect `git diff --cached`. Keep generated game data, credentials, local launchers, recordings and place files out of Git. The documentation stills are individually pinned by path and SHA-256 in [ci/check.py](../ci/check.py). Review the image and its metadata before changing a pin.

### Where to make a change

| Area | Entry points |
| --- | --- |
| Controls and motion | [InputModel](../src/Race/InputModel.luau), [Simulation](../src/Race/Simulation.luau), [RenderPose](../src/Race/RenderPose.luau) |
| Bar, stations and cameras | [ProfilePhone](../src/Race/ProfilePhone.luau), [Station](../src/Race/Station.luau), [Chase](../src/Race/Chase.luau) |
| VHS and picture output | [VideoSignal](../src/Race/VideoSignal.luau), [FilmOutput](../src/Race/FilmOutput.luau), [SignalField](../src/Race/SignalField.luau) |
| Music and sound | [SoundMix](../src/Race/SoundMix.luau), [Audio IDs](../src/Race/AudioIds.luau) |
| Loading and content checks | [Server](../delivery/Load.server.luau), [client gate](../delivery/Gate.luau), [opening](../src/Race/FirstPlay.luau) |

## Online co-op

The full build uses two seats. Set the start place's maximum player count to **2** when enabling co-op. The code deployment leaves that setting alone. A one-seat server hides the online button. Solo and desktop local play remain separate, and turning on Vanilla Game hides online play.

In Studio, open the full campaign, start **Server & Clients** with two clients and try **Quick Match** from both title screens. The other path is **Invite a Friend** on one client, then **Join Friend** on the other. Studio uses a local queue and sends no invitations. Verify that one input never moves both riders, each player can choose a different character, the first player can board early, and leaving returns the other player to the title.

On Roblox, test with two accounts on different servers. The [server router](../src/Online/Router.luau) pairs local players directly and uses short-lived MemoryStore tickets and a reserved server for remote pairs. Test native invitation delivery, privacy restrictions and failed transfers on Roblox. The first seat's outfit occupies the shared fourth slot only when both clients can load it. If either has the tutorial enabled the pair starts there.

Each device runs the same two-player simulation. The [relay](../src/Online/Relay.luau) sends both seats' inputs on one clock. Held buttons and axes repeat until they change. A press or a tap belongs to one tick. Both devices must agree before changing scenes. A disconnect or disagreement ends the shared run.

### Test a co-op change

Run `lune run tests/coop` and `lune run tests/coop_link` locally. The latter exercises the two clients and the server against an in-memory transport. Then check the following in Studio.

- Open **Online Co-op** as soon as **Play** appears. A slow connection should show its status. Start a solo run, pause in the bar, hall or race, try to join and back out. **Resume** should return to the same scene and position.
- Play Training with two keyboards. Check both halves of **both** displays. Rebind jump on one client, move a gamepad, then switch back to the keyboard. Only that rider's prompts should change. Input profiles contain six key codes or a device identifier and never contain typed text.
- Choose a layered outfit and move through the bar. Check the sleeves, lower body and rigid accessories from both seats. Repeat with the other player hosting.
- Let one player board first. After the landing, the other player can get up and board later. Check that the winner can advance both players even if one stays behind. Repeat with the seats reversed.
- Lose the last life. Check the retry hint after one second with the default key, a rebound key, gamepad and touch. Turn on **Vanilla Game** to check the original countdown without the hint.

On separate Roblox servers, a friend already inside CNOLM can find an open friend seat through [friends in the experience](https://create.roblox.com/docs/reference/engine/classes/Player#GetFriendsInUniverseAsync). The lookup checks up to four other CNOLM servers per request. The server verifies the host's active invitation and friendship before offering **Join Friend**. The native invitation still works independently of discovery. Verify that cancelling, taking the seat elsewhere or letting the invitation expire leaves the other player's solo game intact.

## Local campaign

The complete build uses 934 inputs listed in the [content lock](../ci/content.lock.json). Supply a matching full standalone Roblox place from an earlier build or a prepared local `src/Race` data directory. The Windows archive, a practice build and a code-only Actions artifact cannot supply those inputs.

```sh
python3 ci/full.py --media /path/to/previous/CNOLM.rbxl --all-routes
```

Open `build/Full/CNOLM.rbxl` in Studio. A receipt next to it records the source revision, the checks and the output hash. The optional `--all-routes` runs 18 headless drives across nine courses. Each course gets a direct start and a start from the station. Check motion, lighting and audio in a real session too.

To compare with a downloaded Actions build, unpack both files into one directory and pass `--artifact /path/to/artifact` to `ci/full.py`. To check just the code against the corresponding checkout, run `python3 ci/build.py --verify /path/to/artifact`.

### Bringing the latest verified main into Studio

With [GitHub CLI](https://cli.github.com/) signed in and a full standalone place containing the editor preview, run this from a trusted checkout.

```sh
python3 ci/receive.py --media /path/to/previous/CNOLM.rbxl
```

The [receiver](../ci/receive.py) checks the successful upstream workflow for the current commit, reads the required game sources, and combines them with the local data using the local tools. It checks that the donor and upstream revision stayed put. The result goes into `build/FromGitHub/`, alongside a Studio audio variant and a verification record. Repeating the command checks the cached copies. The donor stays untouched.

## Production

[The workflow](../.github/workflows/roblox.yml) runs checks on pull requests. Only a push or manual run on the original repository's `main` can reach the publish job. The job verifies the repository and owner IDs, workflow, branch and artifact. The destination is universe `10792381597`, root place `94537388263215`.

1. Review and merge the change. Actions builds the game and keeps the verified place and receipt for ten days.
2. [The deployment script](../ci/deploy.py) compares the runtime fingerprint with the [last confirmed release](https://github.com/ch3pasov/cnolm/deployments). **Unchanged** means the existing version stays live. Documentation-only commits follow this path.
3. For changed code the script checks the Roblox owner, place and visibility, submits the build and waits for a version number. Check the result in [Actions](https://github.com/ch3pasov/cnolm/actions) and join a fresh game session. Existing servers keep running.

The historical deployment label `cnolm-private` keeps the release records continuous. The repository and experience each have their own visibility settings. The workflow does not change the experience audience, maturity rating or asset permissions.

### How assets reach the game

[The packer](../ci/pack.py) groups the campaign data into eight script-free models. The [registry](../ci/versions.json) maps content hashes to existing Roblox IDs. Changes to the scripts can reuse every unchanged model. The server validates the content before exposing it to clients. It can send the opening sequence early while the rest of the game arrives. [The loader test](../ci/load_test.luau) covers delayed, missing and corrupt pages.

Music and effects have their own [recording manifest](../ci/audio.lock.json) and [41 audio IDs](../src/Race/AudioIds.luau). A model can contain a score without containing its recording. Where a recording is unavailable the game can use its built-in arrangement.

For a **local check only**, these commands require the appropriate local inputs. The audio check expects the reviewed WAV files under `assets/Audio/`.

```sh
python3 ci/publish.py --check --media /path/to/previous/CNOLM.rbxl
python3 ci/upload_audio.py --check
```

<details>
<summary>Owner notes for initial asset registration and recovery</summary>

The initial upload tools require a **private Roblox experience** and the owner's permission to use the materials. They are separate from normal code deployment. They stop if the live experience is public. Follow the [Roblox terms](https://en.help.roblox.com/hc/en-us/articles/115004647846-Roblox-Terms-of-Use) and [audio agreement](https://en.help.roblox.com/hc/en-us/articles/23359485439124-Audio-Upload-License-Agreement).

- Use a clean, up-to-date `main`. Run `python3 ci/publish.py --github` to check repository access without writing. Inspect the eight entries in `build/Content/plan.json` after a local pack. The state `reuse` means a matching reference exists. Review changed locks separately. Preserve the previous asset IDs for rollback.
- The model uploader, `python3 ci/publish.py --media /path/to/previous/CNOLM.rbxl`, uses Studio MCP with access to `build/Content`. The optional `--key` mode prompts in the terminal. The separate `python3 ci/upload_audio.py` handles recordings. Both need owner access with `universe:read`, `asset:read` and `asset:write`. Enter temporary keys only at a hidden prompt. Keep them out of source files, arguments, issue reports and logs.
- Keep the journals in `build/PrivateUpload/` through moderation. After an interruption, repeat the same command. For approved recordings only, use `python3 ci/upload_audio.py --approved-only` to avoid new uploads. Check rejected items in Creator Hub.
- If a request may have succeeded but left no operation ID, look up the exact asset in Creator Hub first. Append `--recover NAME ID` to the corresponding command after checking the name and description. Use `absent` in place of the ID only after confirming the asset does not exist. This permits a new upload for that item.
- In the registry, `assets` contains model IDs and `versions` takes global asset version IDs. A revision number from the Assets API is local to an asset and cannot serve as a global version ID.
- With Mesh / Image APIs enabled, [TapeArt](../src/Race/TapeArt.luau) can fall back to restricted images for the main place. Run `lune run tools/export_signal` to inspect the four generated textures locally. Use the Image ID for rendering and check access on the image and decal separately.

</details>

### If a delivery fails

| Symptom | Next step |
| --- | --- |
| A gameplay regression | Revert the affected commit with `git revert`, review the change and run the normal workflow. |
| Missing confirmation | Check the run and Roblox version history. Retry with **repair** off so an existing operation can finish. |
| A confirmed out-of-band edit or missed delivery | After checking the live version, run **CNOLM** on `main` with **repair** enabled. This can create a new version. |
| HTTP 401 or 403 | Check the dedicated [Open Cloud key](https://create.roblox.com/docs/cloud/auth/api-keys) for this experience. Store it only in the `ROBLOX_API_KEY` Actions secret. Code delivery uses `universe:read` and `universe:publish`. |

[Back to the project](../.github/README.md) &nbsp; · &nbsp; [Read the porting notes](porting.md)
