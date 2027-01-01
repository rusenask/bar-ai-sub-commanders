package analysis

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
)

func TestRewordSuccess(t *testing.T) {
	var gotBody map[string]any
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path != "/chat/completions" {
			t.Errorf("path = %s", r.URL.Path)
		}
		if auth := r.Header.Get("Authorization"); auth != "Bearer sk-local" {
			t.Errorf("auth = %q", auth)
		}
		if err := json.NewDecoder(r.Body).Decode(&gotBody); err != nil {
			t.Errorf("bad body: %v", err)
		}
		json.NewEncoder(w).Encode(map[string]any{
			"choices": []map[string]any{{"message": map[string]string{"content": "# Debrief — coached\n\nYou lost one."}}},
		})
	}))
	defer srv.Close()

	out, err := Reword(srv.URL, "", "", "| Game | Result |\n|---|---|\n| 1.txt | LOSS |")
	if err != nil {
		t.Fatalf("Reword: %v", err)
	}
	if !strings.Contains(out, "coached") {
		t.Errorf("out = %q", out)
	}
	if gotBody["model"] != "qwen3.6-35b-a3b" {
		t.Errorf("model default = %v", gotBody["model"])
	}
	msgs := gotBody["messages"].([]any)
	if len(msgs) != 2 {
		t.Fatalf("messages = %d", len(msgs))
	}
	user := msgs[1].(map[string]any)["content"].(string)
	if !strings.Contains(user, "LOSS") {
		t.Errorf("note not passed through: %q", user)
	}
}

func TestRewordUnsetBaseURL(t *testing.T) {
	if _, err := Reword("", "", "", "note"); err == nil {
		t.Error("want error when LLM_BASE_URL unset")
	}
}

func TestRewordServerError(t *testing.T) {
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		http.Error(w, "overloaded", http.StatusServiceUnavailable)
	}))
	defer srv.Close()

	if _, err := Reword(srv.URL, "k", "m", "note"); err == nil {
		t.Error("want error on 503")
	}
}

func TestRewordEmptyContent(t *testing.T) {
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		json.NewEncoder(w).Encode(map[string]any{"choices": []any{}})
	}))
	defer srv.Close()

	if _, err := Reword(srv.URL, "k", "m", "note"); err == nil {
		t.Error("want error on empty choices")
	}
}
