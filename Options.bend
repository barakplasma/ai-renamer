import Base
import 0x64697f57fea19681b5fa4f87014ce63d/main.bend as Shake

type Parsed is Data:
  Args{path: String, settings: List<&2, String>, run: List<&2, String>}
  Invalid{message: String}
  Help{}
  Version{}
  Rollback{id: String}
  Runs{}
  Apply{id: String}

type Option is Data:
  Option{key: String, short: String, long: String, description: String}

def options() -> List<&2, Option>:
  [Option{"defaultProvider", "p", "provider", "Model provider: ollama, lm-studio, openai, openrouter, google, doubleword, local (default: ollama)"},
   Option{"defaultApiKey", "a", "api-key", "API key for an OpenAI-compatible endpoint"},
   Option{"defaultBaseURL", "u", "base-url", "Provider endpoint"},
   Option{"defaultModel", "m", "model", "Model name (default: automatic selection)"},
   Option{"defaultFrames", "f", "frames", "Maximum video frames (default: 3)"},
   Option{"defaultCase", "c", "case", "Filename case style (default: kebabCase)"},
   Option{"defaultChars", "x", "chars", "Maximum stem length (default: 20)"},
   Option{"defaultLanguage", "l", "language", "Output language (default: English)"},
   Option{"defaultIncludeSubdirectories", "s", "include-subdirectories", "true or false (default: false)"},
   Option{"defaultCustomPrompt", "r", "custom-prompt", "Additional model instructions"},
   Option{"defaultJobs", "j", "jobs", "Parallel requests, 1–64 (default: 16)"}]

def option_args(options: List<&2, Option>) -> List<&2, Shake.Arg>:
  match options:
    case Nil{}:
      []
    case Con{Option{key, short, long, description}, rest}:
      Shake.many(key, Some{short}, Some{long}, description, False{}, None{}, []) <> option_args(rest)

# Not saved to the config file: a pattern is for one run.
def pattern_arg() -> Shake.Arg:
  Shake.many("pattern", Some{"g"}, Some{"pattern"},
    "Only rename matching files: a glob like \"*.png\" or \"photos/**/*.jpg\", or a /regular expression/i. Repeat for more",
    False{}, None{}, [])

# Not saved either: a template and its date format are for one run.
def template_args() -> List<&2, Shake.Arg>:
  [Shake.many("template", Some{"t"}, Some{"template"},
    "Build names from fields, like \"{date}_{company}_{title}\". Fields: title, date, company, person, amount, currency, number, type, original, modified, today, or your own like {author}",
    False{}, None{}, []),
   Shake.many("date-format", None{}, Some{"date-format"}, "How --template writes dates: YYYY, YY, MM and DD, like DD.MM.YYYY (default: YYYY-MM-DD)",
    False{}, None{}, [])]

# Not saved either: what a run may cost is decided for each run.
def cost_args() -> List<&2, Shake.Arg>:
  [Shake.many("price", None{}, Some{"price"},
    "Look up prices on models.dev, like alibaba/qwen4-35b-a3b, and show an estimate", False{}, None{}, []),
   Shake.many("price-in", None{}, Some{"price-in"}, "Input price in US dollars per million tokens, like 0.15", False{}, None{}, []),
   Shake.many("price-out", None{}, Some{"price-out"}, "Output price in US dollars per million tokens, like 0.60", False{}, None{}, []),
   Shake.many("budget", None{}, Some{"budget"},
    "Most this run may spend in US dollars, like 0.50. Files that would go over it are skipped", False{}, None{}, []),
   Shake.many("max-output", None{}, Some{"max-output"}, "Longest answer in tokens with --budget (default: 2048)", False{}, None{}, [])]

def dry_arg() -> Shake.Arg:
  Shake.flag("dry-run", None{}, Some{"dry-run"},
    "Show the new names and save them without renaming; ai-renamer --apply renames the files to them later")

def hide_location_arg() -> Shake.Arg:
  Shake.flag("hide-location", None{}, Some{"hide-location"},
    "Leave out where a photo was taken, in the prompt and in the image sent to the model")

def subfolders_arg() -> Shake.Arg:
  Shake.many("subfolders", None{}, Some{"subfolders"},
    "Put renamed files in a folder next to them: file-type, date (like 2026/12) or a field like company; off by default",
    False{}, None{}, [])

def watch_args() -> List<&2, Shake.Arg>:
  [Shake.flag("watch", Some{"w"}, Some{"watch"}, "Keep running and rename new files as they come into the folder; Ctrl+C stops"),
   Shake.many("watch-every", None{}, Some{"watch-every"}, "Seconds between looks at the folder with --watch (default: 2)",
    False{}, None{}, [])]

def batch_args() -> List<&2, Shake.Arg>:
  [Shake.flag("batch", None{}, Some{"batch"},
    "Send every request at once through the provider's batch API, at batch prices, and rename when the answers come back"),
   Shake.many("batch-window", None{}, Some{"batch-window"}, "How long the provider may take with --batch: 24h (default) or 1h on Doubleword",
    False{}, None{}, [])]

def cost_keys() -> List<&2, String>:
  ["price", "price-in", "price-out", "budget", "max-output"]

def spec() -> Shake.Cli:
  Shake.app("ai-renamer", "Rename files from their contents.", Some{"2.2.0"},
    Shake.pos("path", "File or folder to rename", True{}, None{}, []) <> pattern_arg() <> dry_arg() <> hide_location_arg() <> subfolders_arg() <>
      List.append(&2, Shake.Arg, watch_args(), List.append(&2, Shake.Arg, batch_args(), List.append(&2, Shake.Arg, template_args(),
        List.append(&2, Shake.Arg, cost_args(), option_args(options()))))), [])

def prepend_value(found: List<&2, String>, key: String, rest: List<&2, String>) -> List<&2, String>:
  match found:
    case Nil{}:
      rest
    case Con{value, _}:
      key <> value <> rest

def read_settings(options: List<&2, Option>, +found: Shake.Matched) -> List<&2, String>:
  match options:
    case Nil{}:
      []
    case Con{Option{+key, _, _, _}, rest}:
      prepend_value(Shake.get_all(found, key), key, read_settings(rest, found))

# Every value as key, value pairs.
def pairs(+key: String, values: List<&2, String>, rest: List<&2, String>) -> List<&2, String>:
  match values:
    case Nil{}:
      rest
    case Con{value, more}:
      key <> value <> pairs(key, more, rest)

def last_values(keys: List<&2, String>, +found: Shake.Matched) -> List<&2, String>:
  match keys:
    case Nil{}:
      []
    case Con{+key, rest}:
      prepend_value(List.reverse(&2, String, Shake.get_all(found, key)), key, last_values(rest, found))

def flag_value(on: Bool, +key: String, rest: List<&2, String>) -> List<&2, String>:
  match on:
    case True{}:
      key <> "true" <> rest
    case False{}:
      rest

def run_settings(+found: Shake.Matched) -> List<&2, String>:
  flag_value(Shake.on(found, "dry-run"), "dry-run", flag_value(Shake.on(found, "hide-location"), "hide-location", flag_value(Shake.on(found, "watch"), "watch",
    flag_value(Shake.on(found, "batch"), "batch", prepend_value(Shake.get_all(found, "batch-window"), "batch-window",
    prepend_value(Shake.get_all(found, "watch-every"), "watch-every", pairs("pattern", Shake.get_all(found, "pattern"),
    prepend_value(Shake.get_all(found, "template"), "template", prepend_value(Shake.get_all(found, "subfolders"), "subfolders", prepend_value(Shake.get_all(found, "date-format"), "date-format",
      last_values(cost_keys(), found)))))))))))

def read_match(path: Maybe<&2, String>, +found: Shake.Matched) -> Parsed:
  match path:
    case Some{value}:
      Args{value, read_settings(options(), found), run_settings(found)}
    case None{}:
      Invalid{"Please provide a file or folder path."}

def read_error(help: Maybe<&2, List<&2, String>>, version: Maybe<&2, String>, err: Shake.ParseErr) -> Parsed:
  match help version:
    case Some{_} _:
      Help{}
    case _ Some{_}:
      Version{}
    case _ _:
      Invalid{Shake.err_text(spec(), err)}

def read_parse(answer: Result<&2, &2, Shake.ParseErr, Shake.Matched>) -> Parsed:
  match answer:
    case Done{+found}:
      read_match(Shake.get(found, "path"), found)
    case Fail{+err}:
      read_error(Shake.help_path(err), Shake.version_of(spec(), err), err)

def rollback_only(args: List<&2, String>) -> Parsed:
  match args:
    case Con{id, Nil{}}:
      Rollback{id}
    case _:
      Invalid{"Usage: ai-renamer --rollback RUN_ID"}

def apply_only(args: List<&2, String>) -> Parsed:
  match args:
    case Nil{}:
      Apply{""}
    case Con{id, Nil{}}:
      Apply{id}
    case _:
      Invalid{"Usage: ai-renamer --apply [PLAN_ID]"}

def is_special(+operation: String) -> U32:
  (Bool.to_u32(String.eq(operation, "--rollback")) + 2 * Bool.to_u32(String.eq(operation, "--list-runs")) +
    3 * Bool.to_u32(String.eq(operation, "--apply")) : U32)

def list_only(args: List<&2, String>) -> Parsed:
  match args:
    case Nil{}:
      Runs{}
    case _:
      Invalid{"Usage: ai-renamer --list-runs"}

def parse_entry(mode: U32, operation: String, rest: List<&2, String>) -> Parsed:
  match mode:
    case 1:
      rollback_only(rest)
    case 2:
      list_only(rest)
    case 3:
      apply_only(rest)
    case _:
      read_parse(Shake.parse(spec(), operation <> rest))

def parse(args: List<&2, String>) -> Parsed:
  match args:
    case Nil{}:
      Invalid{"Please provide a file or folder path."}
    case Con{+head, tail}:
      parse_entry(is_special(head), head, tail)

def value_at(found: Bool, value: String, fallback: String) -> String:
  match found:
    case True{}:
      value
    case False{}:
      fallback

def get(options: List<&2, String>, +key: String) -> String:
  match options:
    case Con{name, Con{value, tail}}:
      value_at(String.eq(name, key), value, get(tail, key))
    case _:
      ""

def value_if(found: Bool, value: String, rest: List<&2, String>) -> List<&2, String>:
  match found:
    case True{}:
      value <> rest
    case False{}:
      rest

# Every value of a key that may repeat, in order.
def get_all(options: List<&2, String>, +key: String) -> List<&2, String>:
  match options:
    case Con{name, Con{value, tail}}:
      value_if(String.eq(name, key), value, get_all(tail, key))
    case _:
      []

def argv() -> IO(List<&2, String>):
  Shake.argv()

def help() -> String:
  Shake.help(spec(), []) ++ "\nDocuments:\n  Set DOCLING_SERVE_URL and optionally DOCLING_SERVE_API_KEY.\n\nFolders:\n  ai-renamer FOLDER --subfolders file-type\n\nWatching:\n  ai-renamer FOLDER --watch\n\nBatches:\n  ai-renamer FOLDER --provider doubleword --batch\n\nDry runs:\n  ai-renamer PATH --dry-run\n  ai-renamer --apply [PLAN_ID]\n\nRecovery:\n  ai-renamer --rollback RUN_ID\n  ai-renamer --list-runs"
