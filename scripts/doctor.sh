#!/bin/bash
# make doctor — one command, PASS/FAIL on what a fresh machine needs (DECISIONS.md
# "Fresh machine checklist"). Environment only, so it stays fast; make lint and make test-game
# are the slow follow-ups it points at. Exit 1 when any required check fails.
#
#   BAR=/path/to/install make doctor    # point at a non-default BAR folder

pass=0; fail=0; warn=0
ok()   { printf 'PASS  %s\n' "$1"; pass=$((pass+1)); }
bad()  { printf 'FAIL  %s\n' "$1"; fail=$((fail+1)); }
note() { printf 'WARN  %s\n' "$1"; warn=$((warn+1)); }

BAR="${BAR:-$HOME/.local/state/Beyond All Reason}"

# engine: newest wins, the same discovery run.sh does
ENG="$(ls -d "$BAR"/engine/*/ 2>/dev/null | sort | tail -1)"
if [ -n "$ENG" ] && [ -x "${ENG}spring" ]; then
	ok "engine: $(basename "$ENG")"
else
	bad "engine: no executable spring under $BAR/engine (DECISIONS fresh-machine step 1)"
fi

# pinned game content: the sdp for test-31578-8247b61 (DECISIONS decision 5) plus its pool
if [ -f "$BAR/packages/0f93ef6ca309e719d29b57e734b643ed.sdp" ]; then
	ok "pinned game: sdp for test-31578-8247b61"
else
	bad "pinned game: missing packages/0f93ef6ca309e719d29b57e734b643ed.sdp (DECISIONS fresh-machine step 2)"
fi
if [ -d "$BAR/pool" ] && [ -n "$(ls -A "$BAR/pool" 2>/dev/null | head -1)" ]; then
	ok "content pool: non-empty"
else
	bad "content pool: $BAR/pool missing or empty — the pinned sdp has nothing to unpack"
fi

# the map run.sh falls back to when a script doesn't say otherwise
if [ -f "$BAR/maps/all_that_simmers_v1.1.1.sd7" ]; then
	ok "default map: All That Simmers v1.1.1"
else
	bad "default map: maps/all_that_simmers_v1.1.1.sd7 missing (pr-downloader --download-map \"All That Simmers v1.1.1\")"
fi

# tools the scripts call directly
command -v python3 >/dev/null 2>&1 && ok "tool: python3" || bad "tool: python3 missing (run.sh, widget_errors, map_render)"
command -v 7z >/dev/null 2>&1 && ok "tool: 7z" || bad "tool: 7z missing (startpos guardrail, scripts/map_render.py)"
command -v go >/dev/null 2>&1 && ok "tool: go" || bad "tool: go missing (make build / lint)"
command -v luac >/dev/null 2>&1 && ok "tool: luac" || note "tool: luac missing — make lint's Lua syntax check will fail (lua5.1)"

# widgets for real games; test games copy their own every run
if [ -f "$BAR/LuaUI/Widgets/gui_subcommanders.lua" ]; then
	ok "widgets installed in $BAR/LuaUI"
else
	note "widgets not installed for real games (make install) — test games are fine, play-vs is not"
fi

# this host's trap: a GOROOT that no longer exists breaks every go command
if [ -n "${GOROOT:-}" ] && [ ! -d "$GOROOT" ]; then
	note "stale GOROOT=$GOROOT — unset GOROOT before go/make"
fi

# strategist is optional: rules-only games run without any of this
if [ -f .env ]; then
	ok "strategist: .env present"
else
	note "strategist: no .env — rules-only until cp .env.example .env + secrets/llm_api_key (fresh-machine step 4)"
fi
if [ -n "$(ls -A secrets 2>/dev/null | head -1)" ]; then
	ok "strategist: key file in secrets/"
else
	note "strategist: secrets/ has no key file"
fi

# live games need the bridge; test games don't
if ss -ltn 2>/dev/null | grep -q ':7878 '; then
	ok "bridge: listening on 7878"
else
	note "bridge: not on 7878 (make up / make run) — only live games need it"
fi

printf 'doctor: %d passed, %d failed, %d warnings\n' "$pass" "$fail" "$warn"
if [ "$fail" -gt 0 ]; then
	printf 'doctor: fix the FAILs above (DECISIONS.md "Fresh machine checklist"), then re-run.\n'
	exit 1
fi
printf 'next: make lint && go test ./... && make test-game   (want exit=0 and DONE)\n'
