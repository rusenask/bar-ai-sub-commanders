package analysis

import (
	"bytes"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"os"
	"strings"
	"time"
)

// Reword sends a deterministic debrief to an OpenAI-compatible chat endpoint and returns the
// coach-voice rewrite. Configuration follows scripts/llm_review.py: LLM_BASE_URL (unset = no model
// pass), LLM_API_KEY (default sk-local for local endpoints), LLM_MODEL (default qwen3.6-35b-a3b).
// Any failure is the caller's signal to keep the deterministic text.
func Reword(baseURL, key, model, note string) (string, error) {
	if baseURL == "" {
		return "", fmt.Errorf("LLM_BASE_URL not set")
	}
	if key == "" {
		key = "sk-local"
	}
	if model == "" {
		model = "qwen3.6-35b-a3b"
	}
	body, err := json.Marshal(map[string]any{
		"model":       model,
		"temperature": 0.4,
		"max_tokens":  1000,
		"messages": []map[string]string{
			{"role": "system", "content": debriefCoachSystem},
			{"role": "user", "content": "Rewrite this post-game debrief for the player:\n\n" + note},
		},
	})
	if err != nil {
		return "", err
	}
	req, err := http.NewRequest(http.MethodPost, strings.TrimRight(baseURL, "/")+"/chat/completions", bytes.NewReader(body))
	if err != nil {
		return "", err
	}
	req.Header.Set("Content-Type", "application/json")
	req.Header.Set("Authorization", "Bearer "+key)
	client := &http.Client{Timeout: 120 * time.Second}
	resp, err := client.Do(req)
	if err != nil {
		return "", err
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		b, _ := io.ReadAll(io.LimitReader(resp.Body, 512))
		return "", fmt.Errorf("%s: %s", resp.Status, bytes.TrimSpace(b))
	}
	var out struct {
		Choices []struct {
			Message struct {
				Content string `json:"content"`
			} `json:"message"`
		} `json:"choices"`
	}
	if err := json.NewDecoder(resp.Body).Decode(&out); err != nil {
		return "", err
	}
	if len(out.Choices) == 0 || strings.TrimSpace(out.Choices[0].Message.Content) == "" {
		return "", fmt.Errorf("model returned no content")
	}
	return out.Choices[0].Message.Content, nil
}

// debriefCoachSystem is the voice of strategist/prompts/subcommander.md applied to a debrief:
// second person, concrete numbers, imperative, no filler.
const debriefCoachSystem = `You are a coach for a Beyond All Reason (BAR) player, reviewing the results of their games with AI sub-commanders.

Rewrite the debrief you are given in your own voice, following these rules:
- Second person, addressing the player directly; imperative for advice.
- Keep every number, minute, map name and result EXACTLY as given — never invent or alter figures.
- Keep the markdown structure: the # title, the results sentence, the table, the numbered findings, the bullet advice.
- Cut filler and hedging; make each line earn its place.
- Sound like a teammate debriefing them, not a report.

Output only the rewritten debrief, nothing else.`

// DebriefEnv reads the model-pass configuration from the environment (llm_review.py conventions).
func DebriefEnv() (baseURL, key, model string) {
	return os.Getenv("LLM_BASE_URL"), os.Getenv("LLM_API_KEY"), os.Getenv("LLM_MODEL")
}
