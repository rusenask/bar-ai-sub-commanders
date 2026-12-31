package analysis

import (
	"bytes"
	"strings"
	"testing"
)

func TestDebrief(t *testing.T) {
	g, err := ParseGame("game1", strings.NewReader(harnessLog))
	if err != nil {
		t.Fatal(err)
	}
	var b bytes.Buffer
	Debrief(&b, "test batch", []*Game{g}, nil)
	out := b.String()
	for _, want := range []string{
		"# Debrief — test batch",
		"You played 1 game: 1 lost.",
		"| game1 | LOSS |",
		"## What cost you the most",
		"lost 1 of 1 games",
		"## Try this next",
		"Your units trade badly",
		"Early raids cost you too much",
		"make timeline GAME=<log>",
	} {
		if !strings.Contains(out, want) {
			t.Errorf("debrief missing %q:\n%s", want, out)
		}
	}
}

func TestDebriefCleanGames(t *testing.T) {
	g := &Game{Source: "clean", Result: "WIN", Seconds: 1500,
		Stats: map[string]float64{"metalProduced": 1000, "unitsKilled": 10, "unitsDied": 1, "damageDealt": 500, "damageReceived": 100}}
	var b bytes.Buffer
	Debrief(&b, "clean", []*Game{g}, nil)
	out := b.String()
	for _, want := range []string{"You played 1 game: 1 won.", "No findings — a clean set of games"} {
		if !strings.Contains(out, want) {
			t.Errorf("clean debrief missing %q:\n%s", want, out)
		}
	}
	if strings.Contains(out, "Try this next") {
		t.Errorf("clean debrief should not have advice:\n%s", out)
	}
}
