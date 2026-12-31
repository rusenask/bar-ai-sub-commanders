package analysis

import (
	"fmt"
	"io"
	"strings"
)

// Debrief writes a short, player-facing note for a set of games: the results,
// what cost the most, and what to try next.  It is the deterministic first cut
// of the wishlist "post-game debrief" item; a model pass can reword it later.
func Debrief(w io.Writer, title string, games []*Game, b *Benchmark) {
	if len(games) == 0 {
		fmt.Fprintln(w, "No games to debrief.")
		return
	}
	fmt.Fprintf(w, "# Debrief — %s\n\n", title)

	wins, losses, stood := 0, 0, 0
	for _, g := range games {
		switch strings.ToUpper(g.Result) {
		case "WIN":
			wins++
		case "LOSS":
			losses++
		default:
			stood++
		}
	}
	var parts []string
	if wins > 0 {
		parts = append(parts, fmt.Sprintf("%d won", wins))
	}
	if losses > 0 {
		parts = append(parts, fmt.Sprintf("%d lost", losses))
	}
	if stood > 0 {
		parts = append(parts, fmt.Sprintf("%d still standing at the end", stood))
	}
	gamesWord := "games"
	if len(games) == 1 {
		gamesWord = "game"
	}
	fmt.Fprintf(w, "You played %d %s: %s.\n\n", len(games), gamesWord, strings.Join(parts, ", "))

	fmt.Fprintln(w, "| Game | Result | Minutes | Metal | Kills / losses |")
	fmt.Fprintln(w, "|---|---|---|---|---|")
	for _, g := range games {
		s := Summarize(g)
		fmt.Fprintf(w, "| %s | %s | %.0f | %s | %.0f / %.0f |\n", s.Source, s.Result, s.Minutes, fmtNum(s.Metal), s.Killed, s.Died)
	}

	fs := Findings(games, b)
	fmt.Fprintln(w, "\n## What cost you the most")
	if len(fs) == 0 {
		fmt.Fprintln(w, "\nNo findings — a clean set of games.")
	} else {
		n := len(fs)
		if n > 4 {
			n = 4
		}
		for i := 0; i < n; i++ {
			fmt.Fprintf(w, "%d. %s\n", i+1, fs[i].Text)
		}
		fmt.Fprintln(w, "\n## Try this next")
		seen := map[string]bool{}
		for i := 0; i < n; i++ {
			advice := debriefAdvice(fs[i])
			if advice == "" || seen[advice] {
				continue
			}
			seen[advice] = true
			fmt.Fprintf(w, "- %s\n", advice)
		}
	}
	fmt.Fprintln(w, "\nMore detail: `make report` for the full table, `make timeline GAME=<log>` for one game minute by minute.")
}

// debriefAdvice turns a finding's area into one concrete thing to try next.
func debriefAdvice(f Finding) string {
	switch f.Area {
	case "crash":
		return "Fix the widget crash first (`make errors` lists it), then play a game again — these numbers are not about your play."
	case "widget-error":
		return "A caught widget error skipped a step (`make errors` shows where); fix it before trusting the rest."
	case "economy":
		return "Your economy is behind the strong players' pace: give economy first pick of metal and build power (extractors, energy, constructors) before adding factories."
	case "losses":
		switch {
		case strings.Contains(f.Text, "constructor"):
			return "Your constructors are dying: keep them out of raid paths and pull them back when enemies get close."
		case strings.Contains(f.Text, "factor"):
			return "Your factories are dying: protect them, and rebuild the one that was lost — a factory is your production."
		case strings.Contains(f.Text, "commander"):
			return "Your commander died: it should only build inside its zones and fall back from armed enemies."
		}
		return "Keep your builders, factories and commander out of harm's way."
	case "results":
		return "You lost these games: `make timeline GAME=<log>` shows the minute where each one turned."
	case "defense":
		return "Early raids cost you too much: scout the approach and have one light turret or anti-air up before the first raid lands."
	case "army":
		return "Your units trade badly: fight only where you have local odds, regroup before pushing, and do not feed armies in one at a time."
	case "sub-commanders":
		return "A sub-commander keeps reporting a problem: check its zone or posture, or give it a constructor/factory."
	case "harness":
		return "The test harness had errors (see the logs) — fix those before trusting these numbers."
	}
	return "See the report for details."
}
