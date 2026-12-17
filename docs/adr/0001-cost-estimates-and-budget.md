# ADR 0001: Cost estimates and a spending budget

- Status: accepted (built in the same pull request)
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
| `--price ID` | models.dev id, `provider/model` (for example `alibaba/qwen4-35b-a3b`) or a bare model id, which is looked up across providers. | No. |
| `--price-in USD`, `--price-out USD` | Manual price per million input and output tokens, given together. Overrides `--price`. Works offline. | No. |
| `--budget USD` | Most this run may spend, for example `0.50`, up to $4,000. | No. It is approved per run. |
| `--max-output N` | Cap on output tokens per request when a budget is set, sent as `max_completion_tokens` (OpenAI), `max_tokens` (other OpenAI-style APIs) or `options.num_predict` (Ollama). Default 2048. | No. |

None of them is saved, so a price or a budget never carries over to a run that didn't ask for it. A cloud run with `--budget` but no price stops before any work with a message that names both ways to give one. Local providers (`ollama`, `lm-studio`, `local`) cost nothing unless a price is given. Without a price and without a budget, the run behaves as before and prints no cost lines.

### Getting the price

A native effect, `price_native(url, id)`, downloads `api.json` with curl (32 MiB cap, 60 s timeout, http and https only) and walks it with a small bounded JSON scanner in C (nesting at most 64 deep). It first tries `id` as `provider/model`, then looks for a model whose key is the whole id under any provider. It returns the provider, `cost.input` and `cost.output` (0 when missing) separated by `\0`, or an error such as `model not found in the price catalog` or `the catalog lists no price for this model`. Bend parses only those three fields. The catalog URL can be overridden with `AI_RENAMER_PRICES_URL`, which the tests use to point at a mock server.

### Money is whole numbers

Bend 2 has no 64-bit integers, so everything is `U32`:

- Prices are **milli-dollars per million tokens** (`0.075` becomes `75`), at most $1,000 per million. Extra decimals round **up** (`0.0375` becomes `38`), so a price is never read as cheaper than it is.
- Amounts of money are **micro-dollars**, at most $4,294. A budget is at most $4,000.
- `cost(tokens, price) = ceil(tokens × price ÷ 1000)` micro-dollars, and a request costs `cost(in, price_in) + cost(out, price_out)`. Every step saturates at the largest `U32` instead of wrapping, so an overflow can only make a cost look higher.

### Measuring real usage

Every model response already passes through `Model.response_value`. It now returns the answer and the usage, separated by `\0`:

- OpenAI-compatible: `usage.prompt_tokens` and `usage.completion_tokens`.
- Ollama: `prompt_eval_count` and `eval_count`.

A response with no usage is charged at its full reservation (below), so missing data can only make the total look higher, never lower. A file that made no request (an unsupported file, a template of file fields only) costs nothing.

### The estimate

After the scan and before the first request, the run prints:

```
Prices: $0.2000 in, $1.0000 out per million tokens (alibaba on models.dev)
Estimate: 240 files, about $0.2100, at most $0.9400 (budget $1.0000)
```

- **About** uses bytes ÷ 4 for text, 800 tokens per image or video frame, the prompt (300 tokens plus the custom prompt) and 60 output tokens.
- **At most** (shown only with a budget) is the sum of reservations: one token per byte for text (a byte-level tokenizer never makes more tokens than bytes), 1,600 tokens per image or frame, the prompt (1,500 tokens plus the custom prompt), and `--max-output` for the answer.

### Keeping to the budget

The budget is enforced where work is handed out, not after the money is spent.

```mermaid
sequenceDiagram
    participant D as Dispatcher
    participant W as Worker pool
    participant M as Model API
    Note over D: spent = 0, reserved = 0
    D->>D: next file, reservation r
    alt spent + reserved + r <= budget
        D->>W: ticket (file, r), reserved += r
        W->>M: request with an output cap
        M-->>W: answer and usage
        W->>D: outcome (report, r)
        D->>D: reserved -= r, spent += real cost
    else requests are still running
        D->>D: wait for an outcome, then try again
    else nothing is running
        D->>D: skip the file
    end
    D->>D: print what was spent
```

- The dispatcher is the only writer of `spent` and `reserved`. Workers send their outcomes back on a channel together with the reservation they held.
- A file is sent only when `spent + reserved + r ≤ budget`. Because every running request holds its reservation, the total can't pass the budget as long as each real cost is at most its reservation.
- If a provider reports usage that costs more than the reservation (for example it ignored the output cap), the dispatcher stops handing out new work at once and skips the rest.
- Skipped files keep their names and nothing is written to the journal for them. Each one is logged with `⏸ Skipped to stay within the budget: NAME`.
- Without a budget, every file is dispatched as before; the ledger only counts.

After the run:

```
Spent: about $0.1830 (budget $1.0000). Skipped 3 files to stay within the budget.
```

### Laws, written first

In a pure module `Cost.bend`, with laws in `LAWS.bend` and proofs in `PROOF.bend`:

1. A price of zero costs nothing for any token counts.
2. Costs add up: two requests cost what their tokens cost together.
3. A cost rounds up to the next micro-dollar, so nothing is free by rounding.
4. More tokens never cost less.
5. A cost too large for the counter is held at the largest amount.
6. Prices are read as dollars per million tokens; extra decimals round up; malformed or negative prices are rejected.
7. Budgets are read as dollars up to $4,000.
8. A file is sent only when its reservation fits; otherwise it waits for running requests, and is skipped when none run.
9. Settling a request releases its reservation and spends its real cost.
10. Without a budget every file is sent, as before.
11. Shown amounts round up to the next hundredth of a cent, so a printed amount is never below the real one.
12. The reservation holds the worst case and the estimate a typical case.
13. A request costs what its reported usage costs; without a report it costs its whole reservation.

Tests (`tests/test_cli.py`): a mock models.dev catalog for `--price` (by `provider/model` and by bare model id, and a missing model), mock models that report usage in both shapes, a run that skips files once the budget is reached, the output cap in each request body, and every validation message.

## Consequences

- Cost becomes visible before and after every cloud run, and a pre-approved budget is a hard ceiling on what a run starts.
- The reservation is deliberately pessimistic, so a tight budget may skip files that would have fit. The summary says so, and `--max-output` lowers the reservation.
- Image token counts vary by provider. 1,600 tokens per image is a conservative default for current models, but it is an assumption. A provider that charges more per image than that, and also ignores the output cap, is caught by the overshoot check, not prevented.
- models.dev is a third-party catalog. Prices can lag a provider's own page, so the prices line names its source (`alibaba on models.dev`) and `--price-in`/`--price-out` remain the override.
- Prices are rounded up to a tenth of a cent per million tokens, so very cheap models are estimated a little high.
- Batch requests (planned) are usually billed at a discount. A provider preset can carry a discount factor that the estimate and the settlement apply.

## Not doing now

- Caching `api.json` between runs.
- Reasoning, cache read and cache write pricing. Reasoning tokens are already counted in the reported output tokens.
- Asking for confirmation interactively. The budget replaces the question.
