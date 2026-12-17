# ai-renamer

A native Bend CLI that renames files from their contents using Ollama, LM Studio, OpenAI, or an OpenAI-compatible local endpoint. It handles images, videos, documents, and text or source files. It includes the progress bar, ETA, and recursive traversal from [upstream PR #27](https://github.com/ozgrozer/ai-renamer/pull/27).

## Getting started

### Try in your browser

[Open ai-renamer in TryNix](https://trynix.dev/?path=%2Fnix%2Fstore%2F5g6vjvqjbwv6j0zdjvjrs77ymbkbbylj-ai-renamer-2.1.0&cache=https%3A%2F%2Fbarakplasma-ai-renamer.cachix.org+barakplasma-ai-renamer.cachix.org-1%3AhQGXXGbTUxVMT9Q7JZQXYdjFmzbCxjJ3xriPuo8qK9U%3D&engine=unkernel), select **Boot**, and run `ai-renamer --help` in the terminal. The link uses the ARM Linux package built from this project's Nix flake and selects the network-enabled unkernel guest.

For an OpenRouter test, create `~/ai-renamer.json` in the TryNix terminal and replace the placeholder with your key:

```sh
umask 077
cat > "$HOME/ai-renamer.json" <<'EOF'
{
  "defaultProvider": "openai",
  "defaultBaseURL": "https://openrouter.ai/api/v1",
  "defaultModel": "openrouter/free",
  "defaultApiKey": "PASTE_YOUR_OPENROUTER_KEY_HERE"
}
EOF
chmod 600 "$HOME/ai-renamer.json"
```

Then run `ai-renamer /path/to/file.txt` without repeating the settings. The file stores the key in plaintext. A fresh TryNix VM needs its own configuration. The browser guest must be able to reach the model endpoint.

### 1. Install the binary

Download the archive for your machine from [Releases](https://github.com/barakplasma/ai-renamer/releases). Until a release is published, sign in to GitHub and download the matching artifact from the latest successful [CI run on `bend-rewrite`](https://github.com/barakplasma/ai-renamer/actions/workflows/ci-release.yml?query=branch%3Abend-rewrite). Unzip the GitHub artifact first to get the `.tar.gz`. Use `uname -m` if you need to check your architecture.

| Machine | Archive |
| --- | --- |
| macOS, Apple silicon (`arm64`) | `ai-renamer-darwin-arm64.tar.gz` |
| macOS, Intel (`x86_64`) | `ai-renamer-darwin-amd64.tar.gz` |
| Linux, Intel or AMD (`x86_64`) | `ai-renamer-linux-amd64.tar.gz` |
| Linux, ARM (`aarch64`) | `ai-renamer-linux-arm64.tar.gz` |

From the download directory, replace `ARCHIVE.tar.gz` with your archive's filename:

```sh
tar -xzf ARCHIVE.tar.gz
mkdir -p "$HOME/.local/bin"
install -m 755 ai-renamer "$HOME/.local/bin/ai-renamer"
export PATH="$HOME/.local/bin:$PATH"
ai-renamer --version
```

The binary needs no Bend compiler. Linux builds target Ubuntu 24.04 and use the system libcurl and OpenSSL libraries. If those are missing on Ubuntu 24.04, install them with `sudo apt install libcurl4t64 libssl3t64`. Video requires FFmpeg and FFprobe. Local PDF extraction requires Poppler's `pdftotext`.

#### Or install it with pip or pipx

Releases also go to PyPI as one wheel per platform with the same binary inside, so no Python code runs when you use it:

```sh
pipx install ai-renamer   # or: pip install ai-renamer
ai-renamer --version
```

The Linux wheels still use the system libcurl and OpenSSL, as above.

#### Or run it in Docker

Each release also publishes an image for amd64 and arm64 at `ghcr.io/barakplasma/ai-renamer`, with ImageMagick (HEIC, AVIF and WebP), FFmpeg and Poppler inside. Mount the folder at `/files`, run as yourself so renamed files keep their owner, and keep `/home/ai-renamer` in a volume so settings and undo journals outlive the container:

```sh
docker run --rm --user "$(id -u):$(id -g)" -v "$PWD:/files" -v ai-renamer-home:/home/ai-renamer \
  -e OPENAI_API_KEY ghcr.io/barakplasma/ai-renamer /files --provider openai
```

To use Ollama on the same machine, add `--add-host=host.docker.internal:host-gateway` and `--base-url http://host.docker.internal:11434`. `docker build -t ai-renamer .` builds the same image from source.

### 2. Choose a model you can run locally

A model server can run on the same machine or at an address you can reach. Use `--provider=local --base-url=URL` with any server that exposes OpenAI Chat Completions. The CLI queries `/v1/models` when you leave out `--model`. If the server has only a chat endpoint, pass its model ID explicitly. The local provider stores its endpoint, model, and API key separately from the other providers. Changing its endpoint clears the previously saved local model and key unless you explicitly supply replacements.

The examples below use disposable text files. Images and video frames also require a model server that accepts image inputs.

#### Mozilla llamafile

Download Mozilla's [single-file Llama 3.2 1B model](https://huggingface.co/mozilla-ai/Llama-3.2-1B-Instruct-llamafile/tree/main). On Linux or macOS, launch the bundled runtime and model in one terminal:

```sh
curl -fLO https://huggingface.co/mozilla-ai/Llama-3.2-1B-Instruct-llamafile/resolve/main/Llama-3.2-1B-Instruct-Q4_K_M.llamafile
chmod +x Llama-3.2-1B-Instruct-Q4_K_M.llamafile
./Llama-3.2-1B-Instruct-Q4_K_M.llamafile --server --host 127.0.0.1 --port 8080
```

In another terminal, run:

```sh
sample_dir=$(mktemp -d)
printf '%s\n' 'Quarterly sales report for the home appliances division.' > "$sample_dir/sample.txt"
ai-renamer "$sample_dir/sample.txt" --provider=local --base-url=http://127.0.0.1:8080
```

This example model accepts text. On Windows, Mozilla supports running compatible llamafiles as `.exe` files. Use the Windows server from an ai-renamer session in Linux or WSL that can reach its address. See the [llamafile quick-start](https://github.com/mozilla-ai/llamafile/blob/main/docs/quickstart.md).

#### Apple Foundation Models on macOS 27

On a Mac with Apple Intelligence enabled, run `fm serve` in a separate terminal. If prompted, review Apple's terms with `sudo fm license`. The default local endpoint is:

```sh
ai-renamer /path/to/sample.txt --provider=local --base-url=http://127.0.0.1:1976 --model=system
```

Apple's `fm` ships with macOS 27. See [Apple's CLI introduction](https://developer.apple.com/videos/play/wwdc2026/334/) and the [`fm serve` API notes](https://github.com/llostinthesauce/fm-guide/blob/main/docs/serve-api.md).

#### Microsoft Foundry Local on Windows or Linux

Install the current CLI for your platform from the [Foundry Local releases](https://github.com/microsoft/foundry-local/releases). Start its OpenAI-compatible server and load a catalog model:

```sh
foundry server start --port 39839
foundry model load qwen3-0.6b
foundry server status
```

Run this from Linux or WSL, using the server address reachable from that environment:

```sh
ai-renamer /path/to/sample.txt --provider=local --base-url=http://127.0.0.1:39839
```

Foundry Local runs models from its own catalog. See the [Foundry Local CLI reference](https://learn.microsoft.com/en-us/azure/foundry-local/reference/reference-cli).

#### Ollama

Install and start [Ollama](https://ollama.com/download), then download a model and rename a disposable file:

```sh
ollama pull gemma3:4b
sample_dir=$(mktemp -d)
printf '%s\n' 'Quarterly sales report for the home appliances division.' > "$sample_dir/sample.txt"
ai-renamer "$sample_dir/sample.txt" --provider=ollama --base-url=http://127.0.0.1:11434 --model=gemma3:4b
```

The command renames the file in place and prints a run ID. Use `ai-renamer --list-runs` to find it and `ai-renamer --rollback RUN_ID` to restore the original name. To build from source or develop in a Dev Container or BoxD VM, see the [contributor guide](CONTRIBUTING.md).

## Document extraction with Docling

Point the CLI at a running [Docling Serve](https://docling.org/serve/) instance:

```sh
export DOCLING_SERVE_URL=http://localhost:5001
export DOCLING_SERVE_API_KEY=your-key  # Only if the instance requires it
ai-renamer /path/to/documents --include-subdirectories=true
```

Files such as PDFs, Word documents, PowerPoint presentations, Excel workbooks, OpenDocument files, and selected markup formats go to Docling's multipart `/v1/convert/file` endpoint. The model receives the extracted Markdown, up to 65,536 characters. The CLI uploads documents of up to 64 MiB and caps the Docling response at 1 MiB. A failed or empty conversion leaves the original file in place.

### Without Docling

Leave `DOCLING_SERVE_URL` unset to use local file extraction. A model endpoint is still required. Ollama or LM Studio can run locally.

| File type | Behavior without Docling |
| --- | --- |
| Supported text and source files, including Markdown, HTML, and CSV | Reads the file directly and sends its text to the configured model. |
| Supported images: JPEG, PNG, BMP, TIFF, GIF, WebP, AVIF, HEIC and HEIF | Sends the image to a vision-capable model, with its date, camera and place (see [Photos](#photos)). |
| Supported videos | Requires `ffmpeg` and `ffprobe` to extract frames for a vision-capable model. |
| PDFs | Requires Poppler's `pdftotext` and a usable text layer. Image-only scans stay untouched unless OCR text is already embedded or Docling is configured. |
| Word documents, Excel workbooks, PowerPoint presentations, and other Docling-only formats | Leave the files untouched and report that `DOCLING_SERVE_URL` is required. |

Recursive scanning, parallel jobs, collision protection, and rollback work without Docling. File extraction happens locally in this mode. File text, images, or sampled frames still go to the model endpoint you select.

## BendHub packages

All direct imports are pinned by content hash. The first source build may fetch them from BendHub.

| Package | Used for |
| --- | --- |
| [ezjson](https://hub.bend-lang.com/0x597f8af3f77d8983aacfa076df42d235) | Provider requests and responses, Docling responses, and settings |
| [shake](https://hub.bend-lang.com/0x64697f57fea19681b5fa4f87014ce63d) | Argument parsing, option validation, and help |
| [bend-kit-files](https://hub.bend-lang.com/0x5fea041be86f1677bfed779e7579233f) | POSIX filename extension handling |
| [bend-kit-time](https://hub.bend-lang.com/0x0d2a146cd1cbaedf76cc532bcd3594b0) | Monotonic time for progress and ETA |
| [bend-kit-process](https://hub.bend-lang.com/0x92957abd83651a4f5b5d352560a37e03) | Bounded FFprobe execution |
| [bend-kit-bytes](https://hub.bend-lang.com/0xec25e4adfb02e59e4b817801115988ee), [bend-kit-encoding](https://hub.bend-lang.com/0xe0126415561194eca594bb57287bdd1d) | FFprobe output buffers and UTF-8 decoding |
| [bend-mathlib](https://hub.bend-lang.com/0x15432fae482a0916f1cfffa8b5e1a335) | Proof that filename length obeys the configured limit |
| [bend-kit-property](https://hub.bend-lang.com/0xcb49218c6a354d080bcff793a688eccc), [bend-kit-random](https://hub.bend-lang.com/0x46b9429cbffa7a8c1111ce19c60a3d6a) | Reproducible generated filename tests |

## Rename and undo

```sh
ai-renamer /path --provider=ollama --model=llava:latest --jobs=32
ai-renamer /path --provider=lm-studio --base-url=http://127.0.0.1:1234
ai-renamer /path --provider=openai --api-key="$OPENAI_API_KEY" --model=gpt-4o
ai-renamer /path --provider=openrouter
ai-renamer /path --provider=google --model=gemini-2.5-flash
ai-renamer /path --provider=doubleword --model=Qwen/Qwen3-VL-30B-A3B-Instruct-FP8
ai-renamer /path --include-subdirectories=true --case=snakeCase
ai-renamer --list-runs
ai-renamer --rollback RUN_ID
```

### Cloud providers

| `--provider` | Address | Key from | Model without `--model` |
| --- | --- | --- | --- |
| `openai` | `https://api.openai.com` | `OPENAI_API_KEY` | `gpt-4o` |
| `openrouter` | `https://openrouter.ai/api` | `OPENROUTER_API_KEY` | newest `google/gemini-N-flash` it lists |
| `google` | `https://generativelanguage.googleapis.com/v1beta/openai` | `GEMINI_API_KEY`, then `GOOGLE_API_KEY` | newest `gemini-N-flash` it lists |
| `doubleword` | `https://api.doubleword.ai/v1` | `DOUBLEWORD_API_KEY` | first image-reading family it lists |

`--api-key` or a saved key wins over the environment, and a key read from the environment is never written to `~/ai-renamer.json`. `--base-url` replaces the address; one that already ends in a version, like `/v1` or `/v1beta/openai`, is used as it is.

Existing settings in `~/ai-renamer.json` carry over. The worker pool defaults to 16 concurrent jobs and supports 1–64. Files stay in the same directory. Concurrent files with identical suggestions can get numeric suffixes in completion order.

When the name the model gives is taken by another file, the model is asked again, with the taken names in the prompt, for up to three answers in all. After that a number is added, like `beach-sunset1.jpg`. A file the model gives its own name again keeps it. With `--budget` each file gets one answer, so the money set aside for it covers the whole file; without one, a file with a taken name can cost up to two more requests than the estimate counts. Templates skip the extra asks and add the number straight away. The laws for this are in `LAWS.bend`, next to `Retry.bend`.

The CLI prints a run ID before renaming. Before each move, it writes and syncs a journal entry containing both names, the directory and file identity, and a SHA-256 fingerprint. The CLI validates the destination name and uses an atomic rename within the same directory. The operation keeps the existing file and its contents, and refuses to overwrite an occupied destination. The CLI checks the destination's device, inode, size, and modification time before reporting success. On Linux filesystems without `RENAME_NOREPLACE`, such as the 9p mount behind ChromeOS shared folders, the CLI hard-links the new name and then unlinks the old one. That still refuses to overwrite, but it is two steps: a crash between them leaves the file under both names, and rollback removes the new name. If the filesystem supports neither method, the CLI reports an error. The Bend laws model these rename rules, and the integration tests check file identity and bytes on disk.

The journals live at `$XDG_STATE_HOME/ai-renamer` or `~/.local/state/ai-renamer`. Keep them to undo a run, including one interrupted by a crash. Rollback processes the run in reverse order and skips moves it already reversed. It reports conflicts when an original name is occupied or when the renamed file was moved, replaced, or edited. Journals restore names for files that still exist at their recorded locations. They contain no file data.

## Pick files with --pattern

```sh
ai-renamer ~/Downloads --pattern "Screenshot*"
ai-renamer ~/Photos -s true -g "*.{jpg,png}" -g "scans/**/*.pdf"
ai-renamer ~/Downloads -g "/^IMG_\d+/i"
```

A file is renamed when any pattern matches it. A glob with a slash is matched against the path inside the folder, and one without against the filename, so `*.pdf` finds PDFs in every folder the run reads. Letter case is ignored. `*` matches any text but a slash, `**` any text, `**/` zero or more whole folders, `?` one letter, `[abc]`, `[a-z]` and `[!abc]` one listed letter, and `{a,b}` either word. A pattern between slashes is a POSIX extended regular expression, matched against both the path and the filename; `i` after the last slash ignores case, and `\d`, `\w` and `\s` work as usual. An invalid regular expression stops the run before any file is read. Patterns are not saved to `~/ai-renamer.json`. The laws in `LAWS.bend` pin down the glob rules.

## Name files with --template

```sh
ai-renamer ~/Invoices --template "{date}_{company}_{amount}"
ai-renamer ~/Scans -t "{title} ({original})" --date-format DD.MM.YYYY
ai-renamer ~/Downloads -t "{modified}_{original}"
```

A template asks the model only for its fields and puts the name together itself. The model fills in `{title}`, `{date}`, `{company}`, `{person}`, `{amount}`, `{currency}`, `{number}` and `{type}`, and any field of your own such as `{author}` or `{invoice-total}`, which it looks for by its name. `{original}` is the old name, `{taken}` the day a photo was taken, `{modified}` the day the file last changed and `{today}` today's date, so a template of only those needs no model at all. `{date}` falls back to `{taken}`, then `{modified}`, when the model finds no date, and `{taken}` of a file that is not a photo is `{modified}`. Dates are written in `--date-format` (default `YYYY-MM-DD`), built from `YYYY`, `YY`, `MM` and `DD`.

Text between two fields belongs to the field after it, so a field without a value takes it along: `{date}_{company}_{amount}` without a company gives `2024-03-09_12.50`. Brackets and signs right around a field go with it, so `{title} ({original})` without an original name gives just the title. Text fields follow `--case`, the title keeps the `--chars` limit, and values without letters such as `18.58` stay whole. Characters a filename cannot have are removed from every value. When no field has a value, the file is left alone. A template that cannot work, like `{YYMMDD}`, stops the run before any file is read. Templates are not saved to `~/ai-renamer.json`. The laws in `LAWS.bend` pin down these rules.

## Sort into subfolders

```sh
ai-renamer ~/Desktop --subfolders file-type
ai-renamer ~/Photos -s true --subfolders date
ai-renamer ./scans --subfolders company --template "{date}_{title}"
ai-renamer ~/Downloads --subfolders file-type --dry-run
```

`--subfolders` puts each renamed file in a folder next to it:

| Value | Folder |
| --- | --- |
| `file-type` | `images`, `videos`, `documents` (PDFs and what Docling reads) or `text` |
| `date` | A year folder and a month folder, like `2026/12`: the date the model read for `{date}`, else the day a photo was taken, else the day the file last changed |
| A field, like `company` | The model reads the field from each file, like the company of an invoice. Without `--template` it is asked for a title too, which becomes the name. A file without the field stays where it is |

Folder names follow `--case`, and a value with a slash stays one folder. The folder is made in the file's own folder, so with `-s` each folder gets its own subfolders, and a file that is already in its folder stays there on the next run. The move is journaled like a rename: it never writes over a file, `--dry-run` and `--apply` work with it, and `--rollback` puts the files back where they were (the folders it made stay, empty). `--subfolders` is not saved to `~/ai-renamer.json`. The laws are in `LAWS.bend`, next to `Folder.bend`.

## Photos

```sh
ai-renamer ~/Photos -s true --subfolders date
ai-renamer ~/Photos -t "{taken}_{title}"
ai-renamer ~/Photos --hide-location
```

GIF, WebP, AVIF, HEIC and HEIF are sent to the model as a JPEG of at most 2048 pixels a side, because many vision models read only JPEG and PNG. ai-renamer converts them with ImageMagick (`magick` or `convert`), then `sips` on macOS, then `ffmpeg`. AVIF, HEIC and HEIF need one of these; GIF and WebP go as they are when none is installed. Recent iPhone HEIC photos need ImageMagick or `sips`, because ffmpeg 6 cannot read them.

The photo's EXIF goes in the prompt: when it was taken, the camera and lens, the artist, the description and the place, as latitude and longitude to four decimals, so the model can name the beach or the city. `--hide-location` leaves the place out, and takes it out of the image sent to the model as well. `{taken}` and `--subfolders date` use the day the photo was taken. Nothing is written to the photo. The laws are in `LAWS.bend`, next to `Photo.bend`.

## Estimate cost and set a budget

```sh
ai-renamer ~/Photos -p openai -m qwen4-35b-a3b --price alibaba/qwen4-35b-a3b --budget 1.50
ai-renamer ~/Scans -p openai --price-in 0.15 --price-out 0.60 --budget 0.50 --max-output 512
```

With a price, the run prints an estimate before the first request and what it spent after the last. `--price` takes a model id from [models.dev](https://models.dev), as `provider/model` or the model name alone, and reads its price from `https://models.dev/api.json` (set `AI_RENAMER_PRICES_URL` to use another copy). `--price-in` and `--price-out` give the US dollars per million input and output tokens yourself and work offline.

`--budget` is the most the run may spend. Each request sets aside its worst case before it is sent: one token per byte of text, 1,600 per image or video frame, the prompt, and `--max-output` tokens of answer (default 2048, sent to the model as its output limit). When a request comes back, the cost of the tokens the model reports replaces what it set aside. A file whose worst case no longer fits waits for running requests, and is skipped once none are left, keeping its name. A local model costs nothing, so `--budget` with a cloud provider needs a price. None of these options is saved to `~/ai-renamer.json`. The design and its laws are in [ADR 0001](docs/adr/0001-cost-estimates-and-budget.md).

## Send a batch

```sh
ai-renamer ~/Photos --provider doubleword --batch
ai-renamer ~/Scans --provider openai --batch --dry-run
ai-renamer ~/Downloads --provider openrouter -m google/gemini-3-flash --batch
```

`--batch` asks for every name in one go through the provider's batch API, which providers price lower than asking file by file (OpenAI takes half off) but can take up to a day. ai-renamer first prepares each file's request without renaming anything, sends them all, checks on the batch every few seconds and then once a minute, and renames the files once the answers are back. If you stop it while it waits, the batch still runs at the provider and is paid for.

| `--provider` | How the batch is sent | `--batch-window` |
| --- | --- | --- |
| `doubleword` | a JSONL file to `/v1/files`, then `/v1/batches` | `24h` (default) or `1h` |
| `openai` | a JSONL file to `/v1/files`, then `/v1/batches` | `24h` |
| `openrouter` | the requests inline to `/v1/batches` | not used |
| `local` | as OpenAI, for servers that copy its batch API | as the server allows |

Ollama, LM Studio and Google have no batch API here. `--batch` works with `--dry-run`, `--template`, `--subfolders` and `--pattern`, but not with `--watch` or `--budget`. A file whose answer is a name that is already taken is asked about again on its own, at the usual price, and the run says how many requests went that way.

## Watch a folder

`--watch` keeps running and renames files as they come into a folder, like a
Downloads folder. Files already there when it starts are left alone, and so is
any file it renamed itself or that you renamed by hand.

```sh
ai-renamer ~/Downloads --watch                    # Ctrl+C stops
ai-renamer ~/Downloads --watch -g "*.pdf" --budget 1
```

It looks at the folder every 2 seconds (`--watch-every SECONDS` changes that)
and renames a new file only once two looks in a row see the same size and time,
so a download is not renamed halfway. Hidden files and partial downloads like
`.crdownload` or `.part` wait until they get their real name. The whole watch is
one run: one Run ID for `--rollback`, and one `--budget`. The first Ctrl+C
finishes the file in work and stops; a second one stops at once.
`--watch` can't be combined with `--dry-run`.

## Try a dry run first

`--dry-run` asks the model for names and prints what would happen, but renames
nothing. The names are saved as a plan, and `--apply` uses that plan without
asking the model again:

```sh
ai-renamer ~/Downloads --dry-run
# ⚪ Would rename: ~/Downloads/IMG_2041.jpg to beach-sunset.jpg
# Dry run: nothing will be renamed. Plan ID: 20261217T160501Z-5937fd968a9a3831
ai-renamer --apply            # the latest plan
ai-renamer --apply PLAN_ID    # a named plan
```

Apply checks every file again first. A file that changed or moved since the dry
run stays as it is, and so does a planned name that something else took. Running
`--apply` twice is safe: files already renamed are reported and left alone.
`--apply` writes the same recovery journal as a normal run, so `--rollback RUN_ID`
undoes it. `--dry-run` is never saved as a default.

## Checks and releases

```sh
bend PROOF.bend
make test
make verdict  # Optional. Requires Lean v4.34.0 or BENDTT.
```

GitHub Actions checks the Bend laws and runs CLI tests on Linux and macOS, for both amd64 and arm64. Pushing a `v*` tag publishes one executable per platform in its own archive, plus checksums, after those checks pass, and the Docker image to GitHub Container Registry. Running the workflow by hand on a `v*` tag can also stage the npm package and publish the PyPI wheels. Both use trusted publishing (OIDC) from the `npm` and `pypi` environments, so the repository holds no registry tokens. The integration suite uses local mock model and Docling endpoints and tests parallel requests, conversion failures, collisions, interrupted runs, and rollback conflicts.

Based on the GPL-3.0 project [ozgrozer/ai-renamer](https://github.com/ozgrozer/ai-renamer) by Ozgur Ozer.
