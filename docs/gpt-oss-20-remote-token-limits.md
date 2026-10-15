# Token limits for remote `gpt-oss:20b` audits

**Status:** DECIDED (2026-10-15). These notes explain why this appliance sets a default `num_predict` limit of `24000` for `gpt-oss:20b`, and document the matching client-side limits used when calling it over the LAN.

## Recommended client limits

| Setting | Value | Before | Why |
|---|---|---|---|
| `context_window_tokens` | 65,536 | 131,072 | Matches `OLLAMA_CONTEXT_LENGTH=65536` served by the appliance |
| `initial_output_tokens` | 24,000 | 65,536 | Below the window; normal code-review/audit calls need 4–12k |
| `max_output_tokens` | 24,000 | 65,536 | Same; retries after truncation get no larger budget |
| `safety_margin_tokens` | 8,192 | 8,192 | Headroom inside the context window |
| `max_input_tokens` | 33,344 | 57,344 | 65,536 − 24,000 − 8,192, so input plus output cannot fill the window |
| `reasoning_effort` | medium | medium | Unchanged |

Notes:
- Configure a local fallback model if desired so a failed or cut-off remote call can be retried automatically.
- Keep the client's hard cap at or below `65,536`.

## Serving setup

| | Remote (`ollama-stack-1.local`) | Local |
|---|---|---|
| Alias | `gpt-oss-20-remote` | `gpt-oss-20` |
| Model | `gpt-oss:20b`, MXFP4 | `gpt-oss:20b`, MXFP4 |
| Ollama | 0.40.4 | 0.34.4 |
| Context served | 65,536 | 131,072 |
| Context shift | on (`--context-shift --keep 4`, observed on the remote console) | not checked |
| API metadata | 65,536 in / 32,768 out | 65,536 in / 32,768 out |

## Why the limits changed (OBSERVED 2026-10-15)

During a parallel code-review run, two of five remote calls reasoned without ever producing a final answer, until prompt plus output filled the 65,536-token window:

| Call | Prompt | Output (all reasoning) | Time | Result |
|---|---|---|---|---|
| Audit 1, attempt 1 | 6,519 | 59,017 | 2,548 s | cut off (`finish=length`) |
| Final audit | 3,066 | 62,470 | 2,691 s | cut off |
| Other remote audits | 4,437–6,581 | 7,670–11,752 | 303–470 s | normal |
| Same final-audit prompt, local | 3,066 | 10,402 | 307 s | normal |
| Same final-audit prompt, remote replay | 3,066 | 3,604 | 143 s | normal |

- The runaway is intermittent: the prompt that ran away finished normally when replayed.
- It started long before the window was full, so context shift did not cause it. However, with a 65,536-token output budget, a call could only end when the window was full, and with context shift enabled it could have kept running past it.
- **Not known:** what triggers the runaway. No partial reasoning text from a cut-off call has been captured yet.

## What the new limits do

- A runaway ends after 24,000 output tokens (~17 minutes at ~23 tokens/s instead of ~45 minutes).
- Input plus output always fits the 65,536-token window, preventing context shift in these calls.
- Normal calls fit easily: 4–12k output, at most 19k observed.

## Check that the limit reaches Ollama (OBSERVED 2026-10-15)

A request with `max_tokens: 50` sent through LiteLLM stopped at exactly 50 output tokens with `finish=length` on both the remote (`ollama-stack-1.local`, 3 s) and local (20 s) instances. LiteLLM passes `max_tokens` through to Ollama as `num_predict`.

## Repeat test (OBSERVED 2026-10-15)

Both prompts that had run away were replayed 4 times each on the remote and local models in parallel, through LiteLLM, at medium reasoning effort with `max_tokens: 24,000`:

| | Remote (`ollama-stack-1.local`) | Local |
|---|---|---|
| Runaways | 0 / 8 | 0 / 8 |
| Output tokens | 1,003–10,696 (median ~5.7k) | 2,949–12,848 (median ~4.2k) |
| Time per call | 50–412 s | 87–382 s |
| Verdicts | 7 pass, 1 fail | 8 pass |

- The runaway did not reproduce. Including the earlier replay, the two prompts ran 10 times on the remote and 9 times on the local model without a runaway.
- Every call stayed well below the 24,000 cap (largest: 12,848).
- The single remote `fail` was a false finding caused by diff-only context missing an import line in the reviewed file.

## Appliance mitigation

The appliance applies `OLLAMA_NUM_PREDICT=24000` by default (configurable in `profile/airootfs/etc/ollama/stateless.env`) so even clients that omit `num_predict`/`max_tokens` are protected from runaway generations. Client-specified values always take precedence.

## Open

- Root cause of the intermittent runaway (requires saving partial reasoning text on cut-off calls).
