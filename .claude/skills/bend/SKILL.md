---
name: bend
description: Write, build, test and ship programs in the Bend language (bendlang/bend 2.x, native C backend). Use when the user wants a Bend CLI/tool, asks to port something to Bend, or edits *.bend files. Distilled from the ai-renamer rewrite; patterns are copied from that repo, not from the language spec.
---

# Bend (2.x) — working notes from ai-renamer

Reference implementation: this repo (`main.bend`, `Core.bend`, `Host.bend`, `effects/`, `LAWS.bend`/`PROOF.bend`, `Makefile`). When unsure of syntax, read those first, then `bend guide` (the compiler's built-in language guide). Do not invent syntax from other languages.

## Toolchain
- Compiler: GitHub release `bendlang/bend` (pinned `2.0.40`). `ci/install-bend.sh <dir>` downloads the per-platform tarball and verifies a SHA-256; reuse it. Set `BEND_HOME` and `BEND_NO_TELEMETRY=1`, put `$BEND_HOME/bin` on `PATH`.
- Native build is two steps (see `Makefile`): `bend main.bend -o .build/bend.c`, then `clang -std=gnu11 -I . -O2 -pthread … -lm -lcurl [-lcrypto -ldl on Linux]`. Result is one static-ish binary, no Bend needed at runtime.
- `bend X.bend` checks/runs a file. `bend PROOF.bend` checks laws; `--verdict` needs Lean or BENDTT (optional).
- `make test` = proofs + build + property test + integration tests. Keep that one command green.

## Packages (BendHub)
- Import by content hash: `import 0x597f…/main.bend as Json`. Stdlib is `import Base`.
- Prefer existing packages over hand-rolling: `ezjson` (JSON), `shake` (CLI args/help), `bend-kit-files|time|process|bytes|encoding`, `bend-mathlib` (proofs), `bend-kit-property|random` (generated tests). The rewrite deleted its own arg parser, extension parsing and JSON once it found these.
- First build fetches them into `~/.bend/lib`. For Nix sandboxes, list every file hash in `nix/bend-deps.json` and symlink that into `$HOME/.bend/lib` (see `flake.nix`); update it whenever an import changes.

## Language patterns used here
- Data: `type T is Data:` with constructors (`Config{a: String, …}`, `Foo{}`).
- Functions are `def f(args) -> T:` with `match x:` / `case Ctor{fields}:`. No if/else: match on `Bool` (`True{}`/`False{}`) or use a small helper like `Core.choose_match(yes, a, b)`. Match several values at once with `match a b:` and `case X{} Y{}:`; `_` is the wildcard.
- Recursion over `Nat` uses `case 0n:` / `case 1n+left:` (see `worker`, `start_workers`). Give loops explicit fuel; don't rely on unbounded recursion.
- Type annotations carry `&1`/`&2` markers (`List<&2, String>`, `Result<&1, &1, …>`) and parameters sometimes carry `+` (`+path: String`). Copy them from neighbouring signatures; the compiler tells you when they are wrong. Check `bend guide` before changing them.
- Strings are cons-lists (`SNil{}`/`SCon{c, rest}`); use `String.*` helpers, not indexing. Avoid heavy string work in hot loops.
- Effects: `do IO<T>:` blocks, `x : T <- action`, `return v`; `IO.pure(T, v)`, `IO.print`, `IO.die(T, code, msg)`, `IO.exit(code)`, `IO.spawn`, `Chan.new/send/recv/close` for a worker pool (see `main.bend`: bounded workers pulling `Target`s, one reporter loop).

## Structure that worked
1. Pure logic in plain `.bend` modules (`Core`, `Rollback.decide`, `RenameSafety`). No IO inside.
2. Thin `Host.bend` wrapper per native effect, each returning `Reply = Output{text} | Error{message}` via one `decode`.
3. Effects in C (`effects/*.c|h`), not a separate process/bridge. A first attempt used a Go bridge; linking C straight into the Bend executable was simpler and gave a single binary.
4. `main.bend` wires options → settings → scan → worker pool → report.

## Writing a native effect
- Bend side: `def foo_native(a: String, …) -> IO(Result<&1, &1, U32 & String, String>):` whose body is exactly `import "./effects/native.c"` and `import "./effects/unsupported.js"`.
- C side: guard with `#ifdef CID(foo_native)` and register in a constructor: `io_eff(CID(foo_native), handler)`. The repo's `ar_start(e, f, w, argc, work)` (see `effects/native.c`) copies args, rejects embedded NULs, runs `work` on a thread via `io_work`, and returns `io_done`/`io_fail`.
- Return multiple values as one string with `\0` separators and split with `String.split(s, '\0')` (`Host.unpack`). Cap buffer sizes (configs 1 MiB, bounded responses) and fail loudly.
- `effects/unsupported.js` registers stubs that fail with code 38 so non-native targets still compile.
- Add a host-side adapter test for each effect through the real binary.

## Laws, proofs and tests
- State guarantees as `law name: for x: T {lhs == rhs : T}` in `LAWS.bend`; discharge them in `PROOF.bend` as `def Laws.name(x): {==}` (use `match` on constructors for universally quantified inputs). Run `bend PROOF.bend`.
- When C and Bend must agree on a table, compute it in Bend (`Rollback.policy()` → `"crcscsccc"`) and pin it with a law; the C code reads the same string.
- Property tests: `tests/FilenameProperties.bend` using `bend-kit-property` + `bend-kit-random` with shrinking and a fixed seed.
- Integration tests: Python `unittest` drives `.build/<binary>` against mock HTTP servers (`ThreadingHTTPServer`). Cover parallelism, failures, collisions, interrupted runs.

## CI / release
- Matrix over `linux-amd64|arm64` (PRs) and add `darwin-*` only on `v*` tags. Steps: install Bend (checksummed) → system deps → `make test` → `tar -czf` the binary → upload artifact → on tag, `gh release create` with `SHA256SUMS`.
- Dev setup: `dev/setup.sh` is shared by the devcontainer Dockerfile and plain Ubuntu 24.04 VMs. Nix flake pins the compiler by hash and builds with `make`.

## Habits
- Journal/sync before irreversible actions, verify after, and make recovery a first-class command.
- Small commits per concern (effects, packages, docs, CI); document the user-facing binary install separately from contributor setup.
- Unverified claims go in the PR: say what you ran (`bend PROOF.bend`, `make test`) and what you didn't.
