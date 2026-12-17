# ADR 0001: Cost estimates and a spending budget

- Status: proposed
- Date: 2026-12-17

## Context

ai-renamer sends one request per file. With a local model (Ollama, LM Studio) that costs nothing. With a cloud model every request is billed by tokens, and a folder of a few thousand photos can cost more than you expect.

We want two things:

1. **A cost estimate** before the run starts, and the real cost after it ends.
2. **A budget you approve in advance.** You give a dollar amount once. The run uses it without asking again and never starts work that could take spending past it.

Prices come from [models.dev](https://models.dev), an open catalog of model prices and limits. A model page such as `https://models.dev/models/alibaba/qwen4-35b-a3b/` has a machine-readable twin in `https://models.dev/api.json`, which is keyed by provider id and then model id. Each model has a `cost` object in **US dollars per million tokens**: `input` and `output` always, and optionally `reasoning`, `cache_read`, `cache_write`, `input_audio`, `output_audio`, and a `context_over_200k` tier with the same shape. `limit.context` and `limit.output` give token limits.

Constraints from the rest of the program:

- The HTTP effect caps response bodies at 1 MiB, and `api.json` is several MiB. Strings in Bend are cons lists, so parsing the whole catalog in Bend would be slow.
- Requests run in a bounded worker pool (`--jobs`, default 16). Several requests are in flight at once.
- Guarantees are stated as laws in `LAWS.bend` and proved in `PROOF.bend` before the code that relies on them.

## Decision

### New options

| Option | Meaning | Saved to `~/ai-renamer.json` |
| --- | --- | --- |
| `--price ID` | models.dev id, `provider/model`, for example `alibaba/qwen4-35b-a3b`. | Yes, with the model it prices. |
| `--price-in USD`, `--price-out USD` | Manual price per million input and output tokens. Overrides `--price`. Works offline. | Yes. |
| `--budget USD` | Most this run may spend, for example `0.50`. | No. It is approved per run. |
| `--max-output N` | Cap on output tokens per request, sent as `max_tokens` (OpenAI style) or `options.num_predict` (Ollama). Default 2048 when a budget is set. | Yes. |

Without a price, a cloud run prints a one-line note that cost is unknown and carries on. Local providers default to a price of zero.

### Getting the price

A new native effect, `price_native(url, provider, model)`, downloads `api.json` with curl (32 MiB cap, 30 s timeout) and walks it with a small bounded JSON scanner in C. It returns `input`, `output`, `reasoning` and `cache_read` as text separated by `\0`, or a clear error such as `models.dev has no model alibaba/qwen4-35b-a3b`. Bend parses only those few numbers. The catalog URL can be overridden with `AI_RENAMER_PRICES_URL`, which the tests use to point at a mock server.

### Money is whole numbers

Prices are stored as **micro-dollars per million tokens** (`0.075` becomes `75000`), and running totals as **tokens × micro-dollars per million**, all `U64`. Division happens only when a total is printed. This keeps every sum exact, so the laws can use plain equality.

`cost(tokens_in, tokens_out) = tokens_in × price_in + tokens_out × price_out`, with reasoning tokens priced at `reasoning` when models.dev lists it and at `output` otherwise.

### Measuring real usage

Every model response already passes through `Model.response_value`. It also reads usage:

- OpenAI-compatible: `usage.prompt_tokens`, `usage.completion_tokens`, and `usage.completion_tokens_details.reasoning_tokens` when present.
- Ollama: `prompt_eval_count` and `eval_count`.

A `Report` gains `tokens_in` and `tokens_out`. A response with no usage is charged at its reservation (below), so missing data can only make the total look higher, never lower.

### The estimate

Before the first request the run prints one line:

```
Estimate: 240 files, about $0.21, at most $0.94 (budget $1.00)
```

- **About** uses UTF-8 bytes ÷ 4 for text, 800 tokens per image or video frame, and the prompt length.
- **At most** is the reservation sum: text bytes (a byte-level tokenizer never makes more tokens than bytes), 1,600 tokens per image or frame, the prompt, and `--max-output` for the answer.

### Keeping to the budget

The budget is enforced where work is handed out, not after the money is spent.

```mermaid
sequenceDiagram
    participant D as Dispatcher
    participant W as Worker pool
    participant M as Model API
    participant R as Reporter
    Note over D: spent = 0, reserved = 0
    D->>D: next file, reservation r
    alt spent + reserved + r <= budget
        D->>W: send file, reserved += r
        W->>M: request with max_tokens
        M-->>W: answer and usage
        W->>R: report with tokens in and out
        R->>D: settle: reserved -= r, spent += real cost
    else does not fit
        D->>R: skip file, "budget reached"
    end
    R->>R: print spent of budget
```

- The dispatcher owns `spent` and `reserved`. The reporter sends each settled cost back on a channel, so there is one writer and no shared state.
- A file is sent only when `spent + reserved + r ≤ budget`. Because every in-flight request holds its reservation, the total of all requests can't pass the budget as long as each real cost is at most its reservation.
- If a provider reports usage above the reservation (for example it ignored `max_tokens`), the dispatcher stops handing out work at once and the summary says by how much the request went over.
- Files that don't fit are skipped, not failed. They keep their names, nothing is written to the journal for them, and the summary lists how many were skipped so the next run can pick them up.
- If the "at most" total already fits, the run behaves exactly as it does today.

The summary line after the run:

```
Spent $0.183 of $1.00: 412,950 tokens in, 18,204 out. Skipped 0 files.
```

### Laws, written first

In a new pure module `Cost.bend`, with laws in `LAWS.bend` and proofs in `PROOF.bend`:

1. A price of zero costs nothing for any token counts.
2. Cost adds up: the cost of two requests equals the cost of their summed tokens.
3. Cost never goes down when tokens go up.
4. `"0.075"` parses to `75000` micro-dollars; malformed or negative prices are rejected with a message.
5. The dispatcher's step keeps `spent + reserved ≤ budget` whenever settled costs are within their reservations.
6. A file whose reservation does not fit is skipped, and skipping changes neither `spent` nor `reserved`.
7. With no budget, every file is dispatched (the old behavior).
8. Display rounds up to the next tenth of a cent, so a printed amount is never below the real one.

Tests: a mock models.dev server for `--price`, mock model servers that return usage (both shapes), a run that stops at the budget with skipped files untouched, and a response that reports more output than `max_tokens`.

## Consequences

- Cost becomes visible before and after every cloud run, and a pre-approved budget is a hard ceiling on what a run starts.
- The reservation is deliberately pessimistic, so a tight budget may skip files that would have fit. The summary says so, and `--max-output` lowers the reservation.
- Image token counts vary by provider. 1,600 tokens per image is a conservative default for current models, but it is an assumption. A provider that charges more per image than that, and also ignores `max_tokens`, is caught by the overshoot check, not prevented.
- models.dev is a third-party catalog. Prices can lag a provider's own page, so the estimate line names its source (`prices: models.dev alibaba/qwen4-35b-a3b`) and `--price-in`/`--price-out` remain the override.
- Batch requests (planned) are usually billed at a discount. A provider preset can carry a discount factor that the estimate and the settlement apply.

## Not doing now

- Caching `api.json` between runs.
- Cache read and write pricing (ai-renamer sends no repeated prefixes worth caching).
- Asking for confirmation interactively. The budget replaces the question.
