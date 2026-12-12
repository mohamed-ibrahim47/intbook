# M10 Claude API Key Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** People who will pay for better posts paste a Claude Console API key, pick Haiku 5.5, Sonnet 5.5 or Opus 5.5 (shown with ≈ cost per book, nothing preselected), and IntBook writes with the Anthropic Messages API over raw HTTP; Library shows what they have spent.

**Architecture:** `app/lib/engine/claude_provider.dart` implements `AiProvider` over `POST https://api.anthropic.com/v1/messages` (Dart has no official Anthropic SDK, so raw HTTP). `engine/models.json` gains a `claude` block (model ids + $/MTok). `app/lib/core/cost.dart` turns token counts into dollars and estimates a book. `KeySetup` becomes provider-aware; Settings/onboarding enable "Claude API key" with the model picker.

**Tech Stack:** Dart, http, existing `AiProvider`/`QuotaPlanner`-style usage recording (`repo.addUsage`).

**Spec:** `docs/design.md` §5.1/§5.2 (Claude API key: Console key page, one line that the API is billed separately from a Claude plan, model picker with ≈ cost per book, "≈ $X per book" before adding a book; keys only in secure storage), §5.4 history (Claude API web search only if the user enables it, billed extra), PLAN.md M10 (no preselected default; usage shown in Library).

## Global Constraints

- Models (exact ids): `claude-haiku-5-5` ($0.10 in / $0.50 out per MTok), `claude-sonnet-5-5` ($2 / $10), `claude-opus-5-5` ($4 / $20). No default: Save is disabled until one is picked.
- Headers: `x-api-key`, `anthropic-version: 2023-06-01`, `content-type: application/json`. The key never appears in errors or logs (scrubbed like Gemini's).
- No `temperature`/`top_p`/`top_k`, no `thinking` field (adaptive by default on all three), `output_config.effort`: `low` for the cheap tier, `medium` for the writer tier. `max_tokens` 16000.
- Sonnet 5.5 and Opus 5.5 send `anthropic-beta: server-side-fallback-2026-07-01` and `"fallbacks": "default"`; Haiku 5.5 doesn't (no server-side fallback).
- Always check `stop_reason` before reading content: `refusal` → ProviderError "Claude declined this request."; `max_tokens` → ProviderError transient=false.
- History web search only when setting `claude_web_search` = '1': tool `{"type":"web_search_20260318","name":"web_search","max_uses":3}`; sources from `web_search_tool_result` blocks, spans from text blocks' `citations` (`web_search_result_location`).
- Key check costs nothing: `GET https://api.anthropic.com/v1/models` (200 = valid, 401/403 = rejected).

## Review Focus

- **401 mid-fill (key revoked / no credit):** the fill stops with "Claude refused the API key…" (keyRejected), not a retry loop. A 400 "credit balance is too low" reads as a billing line. Task 1 test.
- **529 overloaded / 429 rate limit:** retried with backoff (retry-after honoured, capped), then a transient error line. Task 1 test.
- **A response with thinking blocks and several text blocks:** only text is joined and parsed as JSON. Task 1 test.
- **Switching provider Gemini ↔ Claude:** the right key and model are used; the Gemini quota line isn't shown for Claude; usage is recorded under provider `claude`. Task 3 test.
- **No model picked:** Check and save stays disabled; a stored key with no model can't happen. Task 3 test.

---

### Task 1: ClaudeProvider

**Files:** Modify `engine/models.json` (add `"claude": {"models": {"claude-haiku-5-5": {"name": "Haiku 5.5", "in": 0.10, "out": 0.50}, "claude-sonnet-5-5": {…2, 10}, "claude-opus-5-5": {…4, 20}}}`), `app/lib/app/models_config.dart` (`claudeModels: Map<String, ({String name, double inPerM, double outPerM})>`). Create `app/lib/engine/claude_provider.dart`: `ClaudeProvider({required String apiKey, required String model, required Repository repo, http.Client? client, bool webSearch = false, backoff, now})` with `id` 'claude', `complete(AiRequest)` (body: model, max_tokens, system, messages, output_config.effort; fallbacks for sonnet/opus; web search tool when `r.webSearch && webSearch`), `validateKey()`; records usage via `repo.addUsage('claude', model, <UTC month key>, …)`. Tests `app/test/engine/claude_provider_test.dart` (MockClient).
- [ ] Tests: request shape (headers, no sampling params, effort per tier, fallbacks only for sonnet/opus); text blocks joined, thinking ignored, JSON extracted; refusal and max_tokens stop reasons; 401 → keyRejected-recognised error with key scrubbed; 400 credit-balance message; 429/529 retried then transient; web search on: tool sent, sources + spans parsed; off: no tool; validateKey 200/401; usage recorded.
- [ ] FAIL → implement → PASS; sync engine; gate; commit `feat(engine): claude provider`.

### Task 2: Cost

**Files:** Create `app/lib/core/cost.dart`: `double dollars(int inputTokens, int outputTokens, double inPerM, double outPerM)`; `double estimateBook(int units, double inPerM, double outPerM)` (per unit ≈ 500 text tokens; input ≈ 2.2 × text tokens, output ≈ 1300 tokens per 2.5 units — documented in the doc comment); `String money(double d)` ("$0.13", "<$0.01"). Modify `app/lib/data/repository.dart` (`usageTotals(provider)` → per model tokens). Modify `app/lib/app/app_state.dart` (`spentLine`: "Claude · ≈ $1.42 spent this month" when provider is claude; `bookCostLine(BookRow)`), `app/lib/ui/library_screen.dart` (provider card shows model + spent line; each not-ready book row shows "≈ $X to read with Sonnet 5.5"). Tests `app/test/core/cost_test.dart`, `app/test/app/claude_usage_test.dart`.
- [ ] Tests: dollars/money rounding; a 300-unit book estimate per model within the ranges ≈ $0.10–0.20 / $2–3.5 / $4–7; spent line from recorded usage; Library card + book line in Claude mode, none in Gemini mode.
- [ ] FAIL → implement → PASS; gate; commit `feat: claude cost and usage`.

### Task 3: Key setup, model picker, wiring

**Files:** Modify `app/lib/ui/key_setup.dart` (`KeySetup({provider = 'gemini', onSaved})`; claude: "Get a key" opens `https://platform.claude.com/settings/keys`, hint `sk-ant-…`, the line "The Claude API is billed separately from a Claude plan.", the model picker (three tiles with ≈ cost per 300-page book, none selected; Check and save disabled until picked), the web-search switch for history ("Web sources for history cards (billed extra by Anthropic)")), `app/lib/app/app_state.dart` (`saveKey('claude', raw, model:)` validates with `ClaudeProvider.validateKey`, stores key + settings `provider`=claude, `claude_model`; `claudeModel`, `setClaudeWebSearch`), `app/lib/app/services.dart` (`provider()` case 'claude'; `claudeFor(key, model)`), `app/lib/ui/settings_screen.dart` + `onboarding.dart` (Claude API key selectable; selected shows model + Change model + Remove), `app/lib/app/app_state.dart` `errorText` per provider ("Claude refused the API key…"). Tests `app/test/app/claude_key_test.dart`, `app/test/ui/claude_key_setup_test.dart` (+ golden).
- [ ] Tests: no model → button disabled; pick + save → key in key store, provider claude, model stored, fill uses ClaudeProvider (MockClient hit api.anthropic.com); Gemini ↔ Claude switch uses the right key; Claude mode Library shows no Gemini quota line; settings shows model and Change model; golden.
- [ ] FAIL → implement → PASS; gate; PROGRESS; commit `feat: claude api key`.
