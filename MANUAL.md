# Manual

How to install, play, test and debug BAR AI sub-commanders on a Linux machine. Concepts and feature
reference live in [README.md](README.md); why the scripts are shaped this way is in
[DECISIONS.md](DECISIONS.md). This file is the day-to-day operations manual.

## 1. Install

### What you need

- **BAR** installed by its launcher (default folder `~/.local/state/Beyond All Reason`, with
  `engine/<version>/` inside — see DECISIONS.md for the layout).
- **Docker** (recommended bridge) or **Go ≥ 1.25** + [opencode](https://opencode.ai) for a native bridge.
- An **API key** for an OpenAI-compatible endpoint with tool calling (default config:
  code.lightning.ai).
- Optional: `lua5.1`, `luac`, Go for `make lint` / `go test` / `make build` (development only).

### First-time setup

```sh
git clone https://github.com/rusenask/bar-ai-sub-commanders
cd bar-ai-sub-commanders
make install                    # widgets → BAR's LuaUI/ (BAR_DIR="/other/install" to override)

mkdir -p secrets && printf '%s' 'YOUR_API_KEY' > secrets/llm_api_key
cp .env.example .env            # LLM_API_KEY_FILE, MODEL — edit if not using the default provider

make up                         # bridge + opencode in Docker (ports 7878 game, 4517 attach, localhost only)
```

If the scripts ever complain `no engine in .../engine`, or a test game dies with
`Setup-script does not exist` / unknown `gametype`, your content is incomplete — the pinned game version
and maps are covered in DECISIONS.md §"Fresh machine checklist".

Verify without the AI: `make test-game` should print `exit=0` and the harness output should end `DONE`
(headless automatically when there is no display; `HEADLESS=0` forces a window).

Uninstall = delete the copied widget files from `<BAR>/LuaUI/Widgets/` (`gui_subcommanders*.lua`) and
`<BAR>/LuaUI/Include/sc_*.lua`.

## 2. Playing (in BAR)

### Panel quickstart

1. **+ New** in the *Sub-Commanders* panel (top right); right-click makes a Defense one.
2. Select units (constructors, factory, combat units) → **Assign sel.**
3. Zones optional (**+ Zone** + drag, or leave on **Zones: auto**).
4. Set **Role** (economy / defense / army / intelligence / air), **Spend** (conserve / balanced / use all),
   **Autonomy** (light / balanced / full).
5. With the AI on: **AI: off** toggles the strategist, **Orders…** for standing orders in plain words.

Your own orders always override: order any assigned unit and the sub-commander leaves it alone until idle
(white ring). **Pause** stops decisions, **Release sel.** takes units back.

### Text commands (`/luaui …`)

```
sc help                       # list; also:
sc new defense | sc assign [id] | sc release | sc list | sc select [id] | sc delete [id]
sc zone [id] | sc autozones [id]
sc role army [id] | sc posture spend [id] | sc autonomy full [id] | sc focus
sc commander auto|builder|defender|frontline|careful|bold
sc style auto|balanced|skirmish|siege|harass|hold
sc tell [id] <orders>         # standing orders, sends nothing
sc ai on|off [id] | sc pause | sc resume
sc ask <kind> [count]         # ask the team for units (constructor, combat, antiair, ... or a unit name)
sc share [id]                 # share selected factories with another sub-commander
sc cover [id] ally|here|clear # air defence/attack areas for the Air Force
autopilot ai | autopilot rules # strategist on/off for the autopilot's team
```

### Chat orders (AI on)

Press Enter, start with `@`: `@2 hold the north ridge`, `@eco expand east`, `@ hold here` (selected one),
`@all fall back`, `@2` alone clears. Orders replace the previous set — say everything in one message.

### Autopilot and playing against the bot

```sh
make up install                # once: bridges (7878 yours, 7879 bot's) + widgets
make play-vs                   # you Armada vs a random-faction bot, strategist on
# optional:
make play-vs YOU=Cortex BOT=Legion MAP="Altair_Crossing_V4.1" BARB=ally:hard BOT_AI=0
```

Your BAR hosts; a second small window joins as the bot (write dir `play/bot/`, logs `play/host.log`,
`play/bot.log`). `BOT_AI=0` = rules only. Both windows run the full game — heavier than one.

## 3. AI strategist operations

```sh
make up        # start   make logs   # one line per review (why, tools, tokens, cache)
make restart   # pick up strategist/ prompt or agent edits
make down      # stop
opencode attach http://127.0.0.1:4517   # watch sessions live, one per sub-commander
```

- **AI offline in the panel** → bridge not running (`make up`, check `make logs`).
- **strategist error** on a sub-commander → provider/key; details in `make logs`.
- Newer BAR (test-31614+) uses the file link (`LuaUI/Config/scbridge/`) instead of sockets; the compose
  mount follows `BAR_FILES`. Set `SubCommandersBridgeFiles = 1` in `springsettings.cfg` to force files.
  `LuaSocket is disabled` in console → `LuaSocketEnabled = 1` in `springsettings.cfg`.
- Tuning: prompts in `strategist/prompts/subcommander.md`, agent in `strategist/opencode.json`
  → `make restart`. Bridge flags: `-model`, `-variant`, `-interval`, `-urgent`, `-turn-timeout`.

## 4. Test games (one at a time)

```sh
make test-game                                    # SCENARIO=multi, script_nullai, finishes in a few minutes
make test-game SCENARIO=duel SCRIPT=script_vsai.txt AI_PROFILE=medium TIMEOUT=1100
make test-game SCENARIO=multi SPEED=15            # up to 15x faster
HEADLESS=1 make test-game                         # no window; auto when no DISPLAY
```

| Variable | Meaning |
|---|---|
| `SCENARIO` | `multi` (default), `eco`, `ui`, `lanes`, `factory`, `ai`, `vsai`, `duel`, `duelrules`, `autopilot`, `replay`; `battle` runs via `testenv/force-batch.sh` |
| `SCRIPT` | script file in `testenv/` (default `script_nullai.txt`; `script_vsai.txt` for duels) |
| `AI_PROFILE` | BARbarian profile in the script: easy / medium / hard / hard_aggressive |
| `MAP` | map name as in BAR's archive cache (default `All That Simmers v1.1.1`) |
| `SPEED` | engine speed factor (default 3; `SPEED=15` for fast batches) |
| `LOCKSTEP` | `1` = pause while the strategist thinks (sees the game as in a real one) |
| `HEADLESS` | `1` / `0` force; unset = auto (headless without a display) |
| `TIMEOUT` | wall-clock seconds (default: twice the game at `SPEED` + 3 min) |
| `DUEL_MINUTES` | duel length in game minutes (default 60) |
| `WORKER` | separate write dir `testenv/workers/<n>` (parallel games) |
| `FAST` | `1` = no drawing budget, no sound, UI widgets off (see `docs/research/speed.md`) |
| `BAR` | BAR data folder override (see DECISIONS.md) |

Outputs in `testenv/`: `sctest_out.txt` (harness — ends `DONE`, duels with `RESULT WIN|LOSS|TIMEOUT`),
`run.log`, `infolog.txt`, screenshots. Exit codes: `0` ok, `124` stalled (killed), anything else = engine.

Test games talk to the **test bridge on 17878** (separate from the real 7878): `make test-bridge` first if
the scenario needs the strategist. Rules-only scenarios (`script_nullai.txt`) need no bridge.

## 5. Batches and A/B

```sh
make test-batch GAMES=8 LABEL=my-change                   # fast duels vs BARbarian, summary + report
make test-batch GAMES=6 BATCH_SCENARIO=duel AI_PROFILE=hard LABEL=hard-check
WORKERS=3 make test-batch GAMES=6 LABEL=parallel           # up to 3 at once (laptop: FAST=1 WORKERS=6 SPEED=100)
WIDGET_SRC=$(testenv/arm.sh name <commit>) make test-batch GAMES=6 LABEL=ab-arm
```

- Results land in `testenv/batch/<date>-<label>/` with `meta.txt` (commit, settings, how many ran) and
  `report.md`. Failed games retry once; stalled ones are killed.
- **One batch at a time** — check first: `pgrep -fl "[b]atch.sh|[r]eplays.sh|[c]ollect.sh"`.
- On the shared force host (headless, many games): `testenv/force-batch.sh` — see
  `testenv/force/README.md` (memory floors, `free -g` first, `PARALLEL` ≤ 2–3).

## 6. Reports and analysis

```sh
make report                     # latest batch: results, economy pace vs strong players, findings
make report BATCH=testenv/batch/<dir>
make debrief                    # short player-facing note: results, what cost you the most, what to try next
make debrief BATCH=<dir>        # also writes <n>.debrief.md beside each game and queues the note for
                                # the next game's panel (LuaUI/Config/sc_debrief.txt, shown once)
make timeline GAME=<log>        # one game minute by minute (JSON=1 for machine-readable)
make compare ARMS="testenv/batch/<A> testenv/batch/<B>"   # A/B side by side
make errors                     # widgets' Lua errors from real games (DAYS=7)
make benchmarks                 # rebuild strong-players' benchmark from logged replays
make ref                        # BAR's Lua source at the pinned version, for API lookup
```

The debrief gets a coach-voice model pass when an OpenAI-compatible endpoint answers
(`make debrief` defaults `LLM_BASE_URL` to the local one on `:8080`; `LLM_MODEL` defaults to
`qwen3.6-35b-a3b`, `LLM_API_KEY` to `sk-local`). Without an endpoint the deterministic note
stands — nothing fails.

Improvement loop skills for coding agents live in `.claude/skills/` (`improve`, `analyze-games`,
`ab-test`, …); results go in `docs/research/test-games.md`, durable lessons in
`docs/research/lessons.md` (read both before changing behaviour).

## 7. Make target cheat sheet

| Target | Does |
|---|---|
| `build` | `bin/scbridge`, `bin/fakegame`, `bin/gamereport` |
| `install` | copy widgets into `BAR_DIR` |
| `up` / `down` / `restart` / `logs` | bridge containers |
| `run` | bridge in this terminal (uses your own opencode config) |
| `test-game` / `test-batch` | scripted test game(s) |
| `test-bridge` | test bridge on 17878 (+ opencode on 14517) |
| `play-vs` | local 1v1 against sub-commanders |
| `report` / `debrief` / `timeline` / `compare` / `errors` | analysis |
| `lint` / `test-lua` / `build` | checks: Lua syntax + unit tests, globals/locals, `go vet` |
| `decider-deploy` / `decider-eval` | optional decision model on a GPU host |

## 8. Troubleshooting

| Symptom | Cause / fix |
|---|---|
| `run.sh: no engine in .../engine` | `BAR` points at the wrong folder — set it to the data folder that contains `engine/` (DECISIONS.md) |
| `Setup-script does not exist` / `exit=21` | script path must be absolute when calling `testenv/run.sh` directly (the `make` targets do this) |
| `unknown game` / missing `gametype` | pinned game version not downloaded — DECISIONS.md decision 5 |
| `exit=124` | stalled: no harness output for `STALL` s (default 120, 600 with `LOCKSTEP=1`) — read `testenv/run.log` |
| Headless log: `gui_pip.lua … CreateShader` | BAR's picture-in-picture widget wants shaders; harmless headless (force/README) |
| `go: cannot find GOROOT directory: /usr/local/go` | stale `GOROOT` in the environment — `unset GOROOT` (go then auto-downloads the toolchain go.mod wants) |
| `git push` 403 / wrong account | gh logged into an account without repo access — switch (`gh auth login`) or push yourself |
| **AI offline** / `strategist error` | bridge down or provider/key — `make up`, `make logs` |
| Unit-control widgets disabled | the lobby disallows them; sub-commanders cannot give orders there |
| A batch stops / host unreachable | force is on the personal tailnet; don't switch tailnets without asking (AGENTS.md) |
