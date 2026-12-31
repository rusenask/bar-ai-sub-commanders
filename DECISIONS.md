# Decisions

Why the project looks the way it does after the macOS → Linux port (commit `4b9013c`), and how to point it
at other BAR / Recoil installs. The feature-level documentation is [README.md](README.md); the day-to-day
operations are in [MANUAL.md](MANUAL.md).

## The port: why and how

### 1. Linux only, no OS auto-detect

**Why.** The scripts were written for one machine (macOS, the Apple Silicon Recoil port) and hardcoded its
paths. Keeping both platforms behind `uname` switches would double the path logic and leave the mac side
untestable here. Decision (2026-12-31): strip macOS support entirely — simpler scripts, one layout to
reason about.

**How.** Every macOS coupling was replaced, not forked:

| Was (macOS) | Now (Linux) |
|---|---|
| `BAR_DIR ?= ~/Library/Application Support/Beyond-All-Reason-mac` | `BAR_DIR ?= ~/.local/state/Beyond All Reason` |
| `APP="/Applications/BAR Launcher.app/Contents"`, `$APP/MacOS/spring` | `$BAR/engine/<ver>/spring` (newest `engine/*/`) |
| MoltenVK/zink env (`VK_ICD_FILENAMES`, `GALLIUM_DRIVER=zink`, `DYLD_FALLBACK_LIBRARY_PATH`, …) | deleted — the Linux engine is native |
| BSD `sed -i ''` | GNU `sed -i` |
| BSD `stat -f %m` / `stat -L -f %m` | GNU `stat -c %Y` / `stat -L -c %Y` |

Touched: `Makefile`, `testenv/run.sh`, `play/vs.sh`, `testenv/force-batch.sh`, `scripts/widget_errors.py`,
`testenv/pro_replays.py`, `testenv/force/sync_games.py`, `compose.yaml` (`BAR_FILES` mount default),
`README.md`, `testenv/force/README.md`, `scripts/llm_review.py` (comment).

### 2. BAR data dir and engine discovery

**Why.** On Linux the BAR launcher keeps everything under one XDG state folder: `springsettings.cfg`,
`LuaUI/`, `maps/`, `pool/`, `packages/`, `rapid/`, `infolog.txt`, and the engines themselves under
`engine/<version>/`. That folder is the natural single root for the scripts.

**How.** `BAR` (env-overridable) defaults to `~/.local/state/Beyond All Reason`; the engine is the newest
`$BAR/engine/*/` that has an executable `spring`. If none is found the script stops with
`no engine in $BAR/engine (BAR=... to point elsewhere)` instead of failing obscurely mid-game.

### 3. Datadir order `engine:data`

**Why.** With no `SPRING_DATADIR`, the launcher runs `spring --write-dir <state>` so the engine's own
directory is searched first and the write dir second. The test scripts set `SPRING_DATADIR` explicitly, so
they mirror that order: `$ENG:$BAR`. (The force host uses `data:engine` and works too — there is no content
overlap that makes either order wrong; this one matches how this machine's BAR actually runs.)

**How.** `SPRING_DATADIR="$ENG:$BAR"` in `testenv/run.sh` and `play/vs.sh`. The state dir being on the
search path is what makes the rapid-pinned game resolvable: the engine's `dataDirRoots` are
`base, maps, games, packages`, and a pool root is derived from the `.sdp`'s own path
(`packages/<hash>.sdp` → `pool/<md5[:2]>/<md5[2:]>.gz`).

### 4. Headless test games (scope expansion)

**Why.** Test games only made sense in front of a desktop window. Batches over SSH, on a server, or while
the desktop is busy need them without one. The force host already proved the harness runs headless
(`testenv/force/run_game.sh` plays full games on `spring-headless`), so this is bringing the same option to
local runs.

**How.** In `testenv/run.sh`:

- `HEADLESS=1` → `spring-headless`, no `--window`
- `HEADLESS=0` → `spring --window`
- unset → headless when neither `DISPLAY` nor `WAYLAND_DISPLAY` is set, windowed otherwise

`play/vs.sh` stays windowed: you play the host game in a window by definition. The window-related
`springsettings.cfg` keys are still written under headless (harmless — the engine ignores what it doesn't
use). Known harmless headless noise: BAR's picture-in-picture minimap widget logs a shader error
(`gui_pip.lua … CreateShader`), documented in `testenv/force/README.md`.

### 5. The pinned game version stays `test-31578-8247b61`

**Why.** The scripts' `gametype=` (and `BAR_REF ?= 8247b61`) pin the game version the widgets were
developed and measured against. Retargeting the scripts to whatever version the launcher happened to
install would silently change game behaviour under every test (BAR updates do — see
`docs/research/lessons.md`).

**How.** The version was fetched into this install with the same streamer workaround `pro_replays.py`
uses (the rapid streamer answers Linux pr-downloader with an HTTP error):

```sh
env PRD_RAPID_USE_STREAMER=false \
    PRD_RAPID_REPO_MASTER=https://repos-cdn.beyondallreason.dev/repos.gz \
    PRD_HTTP_SEARCH_URL=https://files-cdn.beyondallreason.dev/find \
    "$BAR/engine/<ver>/pr-downloader" --filesystem-writepath "$BAR" \
    --download-game "Beyond All Reason test-31578-8247b61"
```

The rapid tag lives in `rapid/repos-cdn.beyondallreason.dev/byar/versions.gz`
(`byar:git:8247b614b3d7ce5d5d21e69d0f1f2e762936645d`, sdp hash `0f93ef6ca309e719d29b57e734b643ed`).
`make ref` checks out the matching BAR source for API lookups.

### 6. Verified before committing

- `HEADLESS=1 make test-game` → `exit=0`, harness `DONE` (engine log: `2026.09.03 (Headless)`)
- `make test-game` with a display → `exit=0`, `DONE` (engine log: `2026.09.03`, windowed)
- `make lint` (105 Lua unit tests, `luac -p`, globals/locals checks, `go vet`), `go test ./...`,
  `make build` all pass; `make install` lands the widgets in the Linux data folder

## Using it on other BAR / Recoil installs

### What the scripts expect

`BAR` must be **one directory** that contains both the engine and the content:

```
$BAR/
├── engine/<version>/          # spring, spring-headless, pr-downloader, base/, AI/Skirmish/
├── packages/<hash>.sdp        # game versions (rapid)
├── pool/<xx>/<rest>.gz        # the files the .sdp files list
├── maps/*.sd7                 # maps the scripts ask for
├── LuaUI/                     # where `make install` puts the widgets
└── springsettings.cfg         # written per test write dir, not read from here during tests
```

A stock launcher install already has exactly this shape.

### Pointing the pieces at a different install

Everything is env-overridable; the defaults assume the standard Linux launcher folder:

| What | Variable | Default |
|---|---|---|
| Test games, `play-vs` | `BAR` | `~/.local/state/Beyond All Reason` |
| `make install` destination | `BAR_DIR` | same folder (Makefile) |
| Bridge's file-link mount | `BAR_FILES` | `<BAR>/LuaUI/Config/scbridge` (compose.yaml) |
| `pro_replays.py` content | `BAR_DATA`, `BAR_PRD` | the state folder; newest `engine/*/pr-downloader` |
| `widget_errors.py` infolog | `BAR_INFOLOG` | `<state>/infolog.txt` |

Example, a second install in `/games/bar`:

```sh
BAR=/games/bar testenv/run.sh "$(pwd)/testenv/script_nullai.txt" 600 multi
make install BAR_DIR="/games/bar"
BAR_FILES="/games/bar/LuaUI/Config/scbridge" make up
```

### Split engine / data installs (force-style `~/bar-sim`)

If the engine lives outside the data folder, make one directory that looks like a launcher install with
symlinks, then point `BAR` at it:

```sh
mkdir -p ~/mybar
ln -s /path/to/engine            ~/mybar/engine      # the recoil_<ver>/ folder
ln -s /path/to/data/packages     ~/mybar/packages
ln -s /path/to/data/pool         ~/mybar/pool
ln -s /path/to/data/maps         ~/mybar/maps
BAR=~/mybar make test-game
```

### Fresh machine checklist

1. Install BAR (launcher AppImage or any install that ends up with the folder above); run it once so it
   downloads content.
2. Fetch what the scripts pin: the game version from decision 5 (command above) and the default map:
   `pr-downloader --filesystem-writepath "$BAR" --download-map "All That Simmers v1.1.1"` (same env).
3. `git clone … && make install` (add `BAR_DIR=` if not the default folder).
4. For the strategist: `cp .env.example .env`, put the API key in `secrets/llm_api_key`, `make up`.
5. Check: `make test-game` (headless if no display) should print `exit=0` and end with `DONE`.

### Not covered on purpose

- **macOS**: removed by decision 1. The widgets themselves remain plain BAR user widgets and would run
  anywhere BAR runs; it is the test/play scripts and defaults that are Linux-only.
- **Engine versions**: discovered under `engine/*/` (newest wins), so a launcher upgrade is picked up
  automatically; the *game* version stays pinned (decision 5) until someone deliberately moves `BAR_REF`
  and the scripts together.

## On the table: two harnesses, one game (not built)

**Idea.** Run `testenv/LuaUI/Widgets/zz_sctest.lua` on *both* opposing teams — two engine instances in
one game, each with the light-touch delegating harness driving its own sub-commanders. Mirror self-play:
identical drivers, so a win/loss is the rules engine and `sc_doctrine` talking, not a matchup quirk.

**Why it's a note, not code (yet).** `play/vs.sh` already runs two instances (host + joiner) and the
harness is already `myTeam`-relative (`Spring.GetMyTeamID()` everywhere), so the moving parts exist. What
it buys — clean A/B of doctrine numbers without BARbarian variance — is real but overlaps the existing
`SCENARIO=duel` arm (which measures against BARb's *style*; mirror play shares both sides' scripted
habits). Defer until there's a doctrine question the current arms can't answer.

**How, when it's built.**

1. A two-player start script: player0/player1 on opposing teams with left/right `startrect` boxes
   (copy the boxes from `testenv/script_pinewood2v2.txt`; `startpostype=2` + boxes is what team games
   need anyway — see the map-offline section above).
2. Both windows run zz_sctest (the joiner gets the harness widget instead of the autopilot), each with
   its own write dir — both `sctest_out.txt`s come for free, one per side.
3. One real fix: `zz_sctest.lua` line ~358 reads `Spring.GetTeamStartPosition(1)` (enemy = team 1).
   The right-side harness would read its own start; it must become "the first non-allied team".
4. Decide who prints `RESULT`: each harness can end the game on its own condition — both write their
   own log, so no coordination needed beyond letting the loser's engine exit first.
