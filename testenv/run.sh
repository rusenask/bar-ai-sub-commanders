#!/bin/bash
# usage: [AI_PROFILE=medium] [MAP="..."] [WORKER=n] run.sh <script.txt> [timeout_sec] [scenario]
# Runs a test skirmish in an isolated write dir: testenv/ itself, or testenv/workers/<n>/ with WORKER=n
# (testenv/worker.sh prepares one; batches run several at once). Prints exit=<code>; 124 = stalled.
#
#   timeout_sec  wall-clock limit (default: twice the game's length at SPEED, plus 3 minutes)
#   STALL        seconds without a new harness log line before the game counts as hung (default 120,
#                600 with LOCKSTEP=1: the game pauses while the strategist thinks)
T="$(cd "$(dirname "$0")" && pwd)"
W="$T"
if [ -n "$WORKER" ]; then
	W="$T/workers/$WORKER"
	[ -d "$W" ] || "$T/worker.sh" "$WORKER" >/dev/null
fi
# Linux BAR install: write dir with the data, engine/<version>/ with the engine (spring, spring-headless,
# pr-downloader). BAR overrides both.
BAR="${BAR:-$HOME/.local/state/Beyond All Reason}"
ENG="$(ls -d "$BAR"/engine/*/ 2>/dev/null | sort | tail -1)"
[ -n "$ENG" ] && [ -x "$ENG/spring" ] || { echo "run.sh: no engine in $BAR/engine (BAR=... to point elsewhere)" >&2; exit 1; }
# HEADLESS=1 runs spring-headless instead of a window (no display needed); by default a game is headless
# when there's no display to put a window on (SSH, server) and windowed on a desktop
if [ -z "${HEADLESS+x}" ]; then
	if [ -n "${DISPLAY:-}" ] || [ -n "${WAYLAND_DISPLAY:-}" ]; then HEADLESS=0; else HEADLESS=1; fi
fi
if [ "$HEADLESS" = 1 ]; then
	ENGINE="$ENG/spring-headless"
	WINDOW=
else
	ENGINE="$ENG/spring"
	WINDOW="--window"
fi
# BAR from test-31614 lets widgets read only under LuaUI/ and write under LuaUI/Config/: the harness
# reads its inputs there first and writes there when the root is refused; inputs go to both places
rm -f "$W/infolog.txt" "$W/sctest_out.txt" "$W/LuaUI/Config/sctest_out.txt"
mkdir -p "$W/LuaUI/Config"
for f in sctest_scenario.txt sctest_speed.txt sctest_minutes.txt; do rm -f "$W/LuaUI/Config/$f"; done
[ -f "$W/springsettings.cfg" ] || cp "$T/springsettings.template.cfg" "$W/springsettings.cfg"
# a small window, never fullscreen: BAR rewrites springsettings.cfg and can drop these, so set them each run
setcfg() { # setcfg <key> <value>
	if grep -q "^$1 = " "$W/springsettings.cfg"; then sed -i "s/^$1 = .*/$1 = $2/" "$W/springsettings.cfg"; else echo "$1 = $2" >> "$W/springsettings.cfg"; fi
}
setcfg Fullscreen 0
setcfg WindowBorderless 0
setcfg WindowState 0
setcfg XResolutionWindowed "${WINDOW_W:-800}"
setcfg YResolutionWindowed "${WINDOW_H:-500}"
# workers tile their windows across the screen
setcfg WindowPosX $((40 + ${WORKER:-0} % 3 * 420))
setcfg WindowPosY $((40 + ${WORKER:-0} / 3 % 2 * 300))
# test games talk to the test bridge (make test-bridge), never to the one a real game uses; workers to
# ports of their own (nothing listens there: rules-only games don't need a bridge)
setcfg SubCommandersBridge "127.0.0.1:$((17878 + ${WORKER:-0} * 2))"
# a replay's local server listens on HostPortDefault (8452): replays on several workers at once each need
# their own, or all but the first hang ("bind: Address already in use")
setcfg HostPortDefault "$((8452 + ${WORKER:-0}))"
# FAST=1 runs the game faster (docs/research/speed.md): no minimum share of time for drawing, no sound, and
# BAR's interface widgets off (testenv/speed_widgets.py; those that give orders stay). FAST_THREADS=n caps
# the engine's thread pool (off by default: with 2 or 4, six late games at once ran slower, 14x and 23x
# against 33x uncapped). Without FAST the defaults come back, so a write dir can switch between the two.
if [ "${FAST:-0}" = 1 ]; then
	SPRING_CFG="MinSimDrawBalance=0 WorkerThreadCount=${FAST_THREADS:--1} Sound=0 ${SPRING_CFG:-}"
else
	SPRING_CFG="MinSimDrawBalance=0.15 WorkerThreadCount=-1 Sound=1 ${SPRING_CFG:-}"
fi
# SPRING_CFG="WorkerThreadCount=4 VSync=0" sets engine settings for this game (testenv/speedbench.sh)
for kv in ${SPRING_CFG:-}; do setcfg "${kv%%=*}" "${kv#*=}"; done
# AI_PROFILE=easy|medium|hard|hard_aggressive overrides the BARbarian profile in the script
SCRIPT="$1"
# MAP="Altair Crossing v4.1" overrides the map
if [ -n "$AI_PROFILE" ] || [ -n "$MAP" ]; then
	sed -e "s/profile=[a-z_]*;/profile=${AI_PROFILE:-hard};/" -e "s/mapname=[^;]*;/mapname=${MAP:-All That Simmers v1.1.1};/" "$1" > "$W/_script_run.txt"
	SCRIPT="$W/_script_run.txt"
fi
# startpos guardrail: a fixed-order game on a map with fewer starts than teams strands the extra
# teams at (0,0) on top of your base (GameSetup.cpp stops at the first missing map start; cost an
# hour in the pinewood 2v2). startpostype=2/3 place from startboxes instead, so they skip the check.
# STARTPOS_CHECK=0 overrides. Skips quietly when 7z or the map file isn't there.
if [ "${STARTPOS_CHECK:-1}" = 1 ]; then
	SPT="$(grep -o 'startpostype=[0-9]' "$SCRIPT" | head -1 | cut -d= -f2)"
	SPT="${SPT:-0}"
	if [ "$SPT" = 0 ] || [ "$SPT" = 1 ]; then
		nteams="$(grep -o '\[team[0-9]*\]' "$SCRIPT" | sort -u | wc -l)"
		mapname="$(grep -o 'mapname=[^;]*' "$SCRIPT" | head -1 | cut -d= -f2-)"
		norm="$(printf '%s' "$mapname" | tr '[:upper:]' '[:lower:]' | tr -cd 'a-z0-9')"
		mapfile=
		if [ -n "$norm" ]; then
			for f in "$BAR/maps/"*.sd7; do
				[ -e "$f" ] || break
				fn="$(basename "$f" .sd7 | tr '[:upper:]' '[:lower:]' | tr -cd 'a-z0-9')"
				[ "$fn" = "$norm" ] && { mapfile="$f"; break; }
			done
		fi
		if [ -n "$mapfile" ] && command -v 7z >/dev/null 2>&1; then
			nstarts="$(7z e -so "$mapfile" mapinfo.lua 2>/dev/null | grep -o 'startPos' | wc -l)"
			if [ "$nstarts" -gt 0 ] && [ "$nteams" -gt "$nstarts" ]; then
				echo "run.sh: map \"$mapname\" defines $nstarts start position(s) but the script has $nteams teams (startpostype=$SPT)" >&2
				echo "  the extra teams would start at (0,0) on top of your base. Use startpostype=2 with" >&2
				echo "  startrect boxes (see testenv/script_pinewood2v2.txt), a map with more starts, or" >&2
				echo "  STARTPOS_CHECK=0 to override." >&2
				exit 1
			fi
		fi
	fi
fi
# WIDGET_SRC=/path/to/Widgets runs another version of the widgets (A/B tests)
mkdir -p "$W/LuaUI/Widgets" "$W/LuaUI/Include"
cp "${WIDGET_SRC:-$T/../widget/LuaUI/Widgets}"/gui_subcommanders*.lua "$W/LuaUI/Widgets/"
cp "${WIDGET_SRC:-$T/../widget/LuaUI/Widgets}"/../Include/sc_*.lua "$W/LuaUI/Include/" 2>/dev/null || cp "$T"/../widget/LuaUI/Include/sc_*.lua "$W/LuaUI/Include/"
# the harness and the data logger (testenv/LuaUI/Widgets is their source)
[ "$W" != "$T" ] && cp "$T"/LuaUI/Widgets/zz_*.lua "$W/LuaUI/Widgets/"
# the autopilot scenario plays the team with the Sub-Commanders Autopilot widget (off by default)
[ "$3" = autopilot ] && sed -i 's/enabled = false,/enabled = true,/' "$W/LuaUI/Widgets/gui_subcommanders_autopilot.lua"
[ -n "$3" ] && echo "$3" > "$W/sctest_scenario.txt" && cp "$W/sctest_scenario.txt" "$W/LuaUI/Config/"
# SPEED=10 runs the game that fast (as far as the machine keeps up); LOCKSTEP=1 pauses it while the
# AI strategist is thinking, so it sees the game as often as at normal speed
echo "${SPEED:-} ${LOCKSTEP:-0}" > "$W/sctest_speed.txt" && cp "$W/sctest_speed.txt" "$W/LuaUI/Config/"
# duels last DUEL_MINUTES (default 60: at 45 games were still being decided, some won after 40)
echo "${DUEL_MINUTES:-60}" > "$W/sctest_minutes.txt" && cp "$W/sctest_minutes.txt" "$W/LuaUI/Config/"
cd "$W"
# FAST: BAR's interface widgets off for this game (below); the full widget config is kept aside and comes
# back first thing in every game
CFG="$W/LuaUI/Config/BYAR.lua"
[ -f "$CFG.full" ] && mv "$CFG.full" "$CFG"
# fresh widget state each run: re-enable and forget saved sub-commanders
python3 - "$W/LuaUI/Config/BYAR.lua" <<'PY'
import re, sys
p = sys.argv[1]
try:
    s = open(p).read()
except FileNotFoundError:
    sys.exit()
s = re.sub(r'\n\t\t\["Sub-Commanders"\] = \{.*?\n\t\t\},', '', s, flags=re.S)
s = re.sub(r'\["Sub-Commanders"\] = 0,', '["Sub-Commanders"] = 1001,', s)
# the autopilot's enabled state comes from the widget file (run.sh enables it for its scenario only)
s = re.sub(r'\n\s*\["Sub-Commanders Autopilot"\] = \d+,', '', s)
open(p, "w").write(s)
PY
if [ "${FAST:-0}" = 1 ] && [ -f "$CFG" ]; then
	cp "$CFG" "$CFG.full"
	python3 "$T/speed_widgets.py" "$W" minimal 2>/dev/null
fi
# wall-clock limit: twice the game at the requested speed plus loading, unless given
# (counted at 6x at most: late games with hundreds of units run at 10-15x whatever SPEED asks for, slower
# with several games at once, and a tight limit kills the long even games: a biased batch)
SPEEDX="${SPEED:-3}"
[ "$SPEEDX" -gt 6 ] && SPEEDX=6
LIMIT="${2:-$(( ${DUEL_MINUTES:-60} * 60 * 2 / SPEEDX + 180 ))}"
[ "${LOCKSTEP:-0}" = 1 ] && [ -z "$2" ] && LIMIT=$((LIMIT * 4))
STALL="${STALL:-$([ "${LOCKSTEP:-0}" = 1 ] && echo 600 || echo 120)}"
# engines started within seconds of each other can hang in window setup (watchdog at 30 s, nothing after;
# 5 of 6 replays started 4 s apart): one launch at a time, LAUNCH_GAP (8) seconds apart, whoever runs them
LOCK="$T/.launch.lock"
while ! mkdir "$LOCK" 2>/dev/null; do
	# a lock left by a killed run.sh
	[ $(( $(date +%s) - $(stat -c %Y "$LOCK" 2>/dev/null || date +%s) )) -gt 60 ] && rmdir "$LOCK" 2>/dev/null
	sleep 1
done
( sleep "${LAUNCH_GAP:-8}"; rmdir "$LOCK" 2>/dev/null ) &
# at lower priority (NICE, default 10): the machine stays usable for other work while tests run
SPRING_DATADIR="$ENG:$BAR" BAR_INFOLOG="$W/infolog.txt" nice -n "${NICE:-10}" perl -e 'alarm shift; exec @ARGV' "$LIMIT" \
	"$ENGINE" $WINDOW ${SPRING_ARGS:-} --write-dir "$W" "$SCRIPT" > "$W/run.log" 2>&1 &
pid=$!
# watchdog: the harness writes a line at least every 30 game seconds; nothing new for STALL seconds
# (once the game has started) means it hung
stalled=0
launched=$(date +%s)
while kill -0 "$pid" 2>/dev/null; do
	sleep 5
	# loading hangs too (seen with several games loading at once): no harness output within LOADMAX
	[ -f "$W/LuaUI/Config/sctest_out.txt" ] && [ ! -f "$W/sctest_out.txt" ] && ln -s "LuaUI/Config/sctest_out.txt" "$W/sctest_out.txt"
	if [ ! -f "$W/sctest_out.txt" ] && [ $(( $(date +%s) - launched )) -gt "${LOADMAX:-150}" ]; then
		echo "stalled: the game didn't start within ${LOADMAX:-150}s" >> "$W/run.log"
		kill "$pid" 2>/dev/null
		stalled=1
		break
	fi
	if [ -f "$W/sctest_out.txt" ]; then
		age=$(( $(date +%s) - $(stat -L -c %Y "$W/sctest_out.txt") ))
		if [ "$age" -gt "$STALL" ]; then
			echo "stalled: no harness output for ${age}s" >> "$W/run.log"
			kill "$pid" 2>/dev/null
			pkill -f -- "--write-dir $W " 2>/dev/null
			stalled=1
			break
		fi
	fi
done
wait "$pid" 2>/dev/null
code=$?
# the game saved its (FAST: pruned) widget config on exit: the full one comes back
[ -f "$CFG.full" ] && mv "$CFG.full" "$CFG"
[ "$stalled" = 1 ] && code=124
echo "exit=$code"
