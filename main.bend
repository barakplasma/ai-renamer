import Base
import 0x5fea041be86f1677bfed779e7579233f/files.bend as Files
import 0x0d2a146cd1cbaedf76cc532bcd3594b0/time.bend as Time
import ./Core.bend as Core
import ./Host.bend as Host
import ./Model.bend as Model
import ./Prefs.bend as Prefs
import ./Options.bend as Options
import ./Rollback.bend as Rollback
import ./Pattern.bend as Pattern
import ./Template.bend as Template
import ./JsonData.bend as JsonData
import 0x597f8af3f77d8983aacfa076df42d235/main.bend as Json
import 0x597f8af3f77d8983aacfa076df42d235/src/value.bend as Value

type Settings is Data:
  Config{provider: String, base: String, key: String, model: String, frames: Nat, style: String,
    chars: Nat, language: String, recursive: String, custom: String, jobs: Nat, patterns: List<&2, String>,
    template: String, date_format: String}

type Target is Data:
  Target{path: String, shown: String, stamp: String}

type Scan is Data:
  Scan{files: List<&2, Target>, directories: List<&2, String>, warnings: List<&2, String>}

type Report is Data:
  Report{message: String, failed: Bool}

def default_url(+provider: String) -> String:
  Core.choose_match(String.eq(provider, "ollama"), "http://127.0.0.1:11434",
    Core.choose_match(String.eq(provider, "lm-studio"), "http://127.0.0.1:1234",
      Core.choose_match(String.eq(provider, "local"), "http://127.0.0.1:8080", "https://api.openai.com")))

def bounded(number: Maybe<&2, Nat>, fallback: Nat, max: Nat) -> Nat:
  match number:
    case None{}:
      fallback
    case Some{value}:
      Nat.max(1n, Nat.min(max, value))

def setting_number(raw: String, fallback: Nat, max: Nat) -> Nat:
  bounded(Nat.read(raw), fallback, max)

def provider_setting(provider: String, fields: List<&2, String>, +key: String) -> String:
  Options.get(fields, Core.choose_match(String.eq(provider, "local"), Prefs.local_key(key), key))

def assemble(+fields: List<&2, String>, +provider: String, model: String) -> Settings:
  Config{provider, Core.or_default(provider_setting(provider, fields, "defaultBaseURL"), default_url(provider)),
    provider_setting(provider, fields, "defaultApiKey"), model, setting_number(Options.get(fields, "defaultFrames"), 3n, 64n),
    Core.or_default(Options.get(fields, "defaultCase"), "kebabCase"), setting_number(Options.get(fields, "defaultChars"), 20n, 255n),
    Core.or_default(Options.get(fields, "defaultLanguage"), "English"), Options.get(fields, "defaultIncludeSubdirectories"),
    Options.get(fields, "defaultCustomPrompt"), setting_number(Options.get(fields, "defaultJobs"), 16n, 64n),
    Options.get_all(fields, "pattern"), Options.get(fields, "template"),
    Core.or_default(Options.get(fields, "date-format"), "YYYY-MM-DD")}

def keep_file(is_file: Bool, path: String, shown: String, stamp: String, acc: List<&2, Target>) -> List<&2, Target>:
  match is_file:
    case True{}:
      Target{path, shown, stamp} <> acc
    case False{}:
      acc

def record_file(tag: String, path: String, +shown: String, stamp: String, acc: List<&2, Target>) -> List<&2, Target>:
  keep_file(String.eq(tag, "file") && Bool.not(String.eq(shown, ".DS_Store") || String.ends_with(shown, "/.DS_Store")),
    path, shown, stamp, acc)

def keep_line(keep: Bool, line: String, acc: List<&2, String>) -> List<&2, String>:
  match keep:
    case True{}:
      line <> acc
    case False{}:
      acc

def record_dir(tag: String, shown: String, acc: List<&2, String>) -> List<&2, String>:
  keep_line(String.eq(tag, "dir"), shown, acc)

def record_warn(tag: String, shown: String, acc: List<&2, String>) -> List<&2, String>:
  keep_line(String.eq(tag, "warn"), shown, acc)

def read_records(fields: List<&2, String>, files: List<&2, Target>, dirs: List<&2, String>, warnings: List<&2, String>) -> Scan:
  match fields:
    case Con{+tag, Con{path, Con{+shown, Con{stamp, rest}}}}:
      read_records(rest, record_file(tag, path, shown, stamp, files), record_dir(tag, shown, dirs), record_warn(tag, shown, warnings))
    case _:
      Scan{List.reverse(&2, Target, files), List.reverse(&2, String, dirs), List.reverse(&2, String, warnings)}

def log_nonempty(+text: String, empty: Bool) -> IO(Unit):
  match empty:
    case True{}:
      IO.pure(Unit, Unit{})
    case False{}:
      IO.print(text)

def log_all(lines: List<&2, String>, +prefix: String) -> IO(Unit):
  match lines:
    case Nil{}:
      IO.pure(Unit, Unit{})
    case Con{line, rest}:
      do IO<Unit>:
        IO.print(prefix ++ line)
        log_all(rest, prefix)

def renamed(reply: Host.Reply, shown: String) -> Report:
  match reply:
    case Host.Output{target}:
      Report{"🟢 Renamed: " ++ shown ++ " to " ++ target, False{}}
    case Host.Error{message}:
      Report{"🔴 Rename error: " ++ shown ++ ": " ++ message, True{}}

def apply_name(+name: String, path: String, +shown: String, stamp: String, empty: Bool) -> IO(Report):
  match empty:
    case True{}:
      IO.pure(Report, Report{"🔴 Model returned no usable filename: " ++ shown, True{}})
    case False{}:
      do IO<Report>:
        result : Host.Reply <- Host.rename_file(path, name, shown, stamp)
        return renamed(result, shown)

def proposed(result: Host.Reply, path: String, shown: String, stamp: String, style: String, chars: Nat) -> IO(Report):
  match result:
    case Host.Output{text}:
      +name = Core.filename(Core.clean_model_text(text), style, chars)
      apply_name(name, path, shown, stamp, String.is_empty(name))
    case Host.Error{message}:
      IO.pure(Report, Report{"🔴 Processing error: " ++ shown ++ ": " ++ message, True{}})

def suggest_name(provider: String, base: String, key: String, model: String, frames: Nat, +style: String, +chars: Nat,
  language: String, custom: String, +path: String, shown: String, stamp: String, kind: String) -> IO(Report):
  do IO<Report>:
    result : Host.Reply <- Model.suggest(provider, base, key, model, kind,
      Nat.show(frames), path, Core.prompt(style, chars, language), custom)
    report : Report <- proposed(result, path, shown, stamp, style, chars)
    return report

# --template: the model fills in fields, the file and the clock the rest.
def json_text(+value: Value.Json) -> String:
  Core.or_default(JsonData.string(value), Json.print(value))

def json_fields(+json: Value.Json, keys: List<&2, String>) -> List<&2, Template.Value>:
  match keys:
    case Nil{}:
      []
    case Con{+key, rest}:
      Template.Value{key, Template.clean_value(json_text(Json.get(json, key)))} <> json_fields(json, rest)

def model_values(parsed: Maybe<&2, Value.Json>, +keys: List<&2, String>, answer: String) -> List<&2, Template.Value>:
  match parsed:
    case Some{json}:
      json_fields(json, keys)
    case None{}:
      Template.answer_values(answer, keys)

def reply_text(reply: Host.Reply) -> String:
  match reply:
    case Host.Output{text}:
      text
    case Host.Error{_}:
      ""

def fourth(parts: List<&2, String>) -> String:
  match parts:
    case Con{_, Con{_, Con{_, Con{seconds, _}}}}:
      seconds
    case _:
      "unknown"

# The stamp is device:inode:size:seconds:nanoseconds of the last change.
def stamp_seconds(stamp: String) -> String:
  fourth(String.split(stamp, ':'))

def ask_fields(skip: Bool, provider: String, base: String, key: String, model: String, kind: String, frames: Nat,
  path: String, prompt: String, custom: String) -> IO(Host.Reply):
  match skip:
    case True{}:
      IO.pure(Host.Reply, Host.Output{""})
    case False{}:
      Model.suggest(provider, base, key, model, kind, Nat.show(frames), path, prompt, custom)

def apply_template(+name: String, path: String, +shown: String, stamp: String, empty: Bool) -> IO(Report):
  match empty:
    case True{}:
      IO.pure(Report, Report{"🔴 No template field had a value: " ++ shown, True{}})
    case False{}:
      do IO<Report>:
        result : Host.Reply <- Host.rename_file(path, name, shown, stamp)
        return renamed(result, shown)

def templated(answer: Host.Reply, +keys: List<&2, String>, files: List<&2, Template.Value>, template: String, style: String,
  chars: Nat, format: String, path: String, +shown: String, stamp: String) -> IO(Report):
  match answer:
    case Host.Output{+text}:
      +name = Template.name(template, List.append(&2, Template.Value, model_values(Json.parse(Template.json_slice(text)), keys, text), files),
        style, chars, format)
      apply_template(name, path, shown, stamp, String.is_empty(name))
    case Host.Error{message}:
      IO.pure(Report, Report{"🔴 Processing error: " ++ shown ++ ": " ++ message, True{}})

def suggest_fields(provider: String, base: String, key: String, model: String, frames: Nat, style: String, +chars: Nat,
  language: String, custom: String, +template: String, format: String, +path: String, +shown: String, +stamp: String, kind: String) -> IO(Report):
  +keys = Template.model_keys(Template.keys(template), [])
  do IO<Report>:
    answer : Host.Reply <- ask_fields(List.is_empty(&2, String, keys), provider, base, key, model, kind, frames, path,
      Template.prompt(keys, language, chars), custom)
    modified : Host.Reply <- Host.date(stamp_seconds(stamp))
    today : Host.Reply <- Host.date("")
    report : Report <- templated(answer, keys, [Template.Value{"original", Template.stem(shown)},
      Template.Value{"modified", reply_text(modified)}, Template.Value{"today", reply_text(today)}],
      template, style, chars, format, path, shown, stamp)
    return report

def suggest_by(plain: Bool, provider: String, base: String, key: String, model: String, frames: Nat, style: String, chars: Nat,
  language: String, custom: String, template: String, format: String, path: String, shown: String, stamp: String, kind: String) -> IO(Report):
  match plain:
    case True{}:
      suggest_name(provider, base, key, model, frames, style, chars, language, custom, path, shown, stamp, kind)
    case False{}:
      suggest_fields(provider, base, key, model, frames, style, chars, language, custom, template, format, path, shown, stamp, kind)

def suggest(settings: Settings, path: String, shown: String, stamp: String, kind: String) -> IO(Report):
  match settings:
    case Config{provider, base, key, model, frames, style, chars, language, _, custom, _, _, +template, format}:
      suggest_by(String.is_empty(template), provider, base, key, model, frames, style, chars, language, custom, template, format,
        path, shown, stamp, kind)

def process_kind(kind: Core.FileKind, settings: Settings, path: String, shown: String, stamp: String) -> IO(Report):
  match kind:
    case Core.Image{}:
      suggest(settings, path, shown, stamp, "image")
    case Core.Video{}:
      suggest(settings, path, shown, stamp, "video")
    case Core.PDF{}:
      suggest(settings, path, shown, stamp, "pdf")
    case Core.TextFile{}:
      suggest(settings, path, shown, stamp, "text")
    case Core.Unsupported{}:
      IO.pure(Report, Report{"🟡 Unsupported file: " ++ shown, False{}})

def process_extension(convert: Bool, ext: String, settings: Settings, path: String, shown: String, stamp: String) -> IO(Report):
  match convert:
    case True{}:
      suggest(settings, path, shown, stamp, "docling")
    case False{}:
      process_kind(Core.classify(ext), settings, path, shown, stamp)

def process_path(+ext: String, settings: Settings, path: String, shown: String, stamp: String) -> IO(Report):
  process_extension(Core.docling_extension(ext), ext, settings, path, shown, stamp)

def process_target(target: Target, settings: Settings) -> IO(Report):
  match target:
    case Target{+path, shown, stamp}:
      process_path(Files.path.extension(path), settings, path, shown, stamp)

def send_result(out: Chan(Report), report: Report, next: IO(Unit)) -> IO(Unit):
  do IO<Unit>:
    _ : Result<&1, &1, Report, Unit> <- Chan.send(Report, out, report)
    next

def use_task(item: Maybe<&1, Target>, out: Chan(Report), settings: Settings, next: IO(Unit)) -> IO(Unit):
  match item:
    case None{}:
      IO.pure(Unit, Unit{})
    case Some{target}:
      do IO<Unit>:
        report : Report <- process_target(target, settings)
        send_result(out, report, next)

def worker(fuel: Nat, +inbox: Chan(Target), +out: Chan(Report), +settings: Settings) -> IO(Unit):
  match fuel:
    case 0n:
      IO.pure(Unit, Unit{})
    case 1n+left:
      do IO<Unit>:
        item : Maybe<&1, Target> <- Chan.recv(Target, inbox)
        use_task(item, out, settings, worker(left, inbox, out, settings))

def start_workers(jobs: Nat, +total: Nat, +inbox: Chan(Target), +out: Chan(Report), +settings: Settings) -> IO(Unit):
  match jobs:
    case 0n:
      IO.pure(Unit, Unit{})
    case 1n+left:
      do IO<Unit>:
        IO.spawn(Unit, worker(total, inbox, out, settings))
        start_workers(left, total, inbox, out, settings)

def enqueue(files: List<&2, Target>, +inbox: Chan(Target)) -> IO(Unit):
  match files:
    case Nil{}:
      Chan.close(Target, inbox)
    case Con{target, rest}:
      do IO<Unit>:
        _ : Result<&1, &1, Target, Unit> <- Chan.send(Target, inbox, target)
        enqueue(rest, inbox)

def report_failed(report: Report) -> Bool:
  match report:
    case Report{_, failed}:
      failed

def show_report(report: Report) -> IO(Unit):
  match report:
    case Report{+message, _}:
      log_nonempty(message, String.is_empty(message))

def ensure_report(item: Maybe<&1, Report>) -> IO(Report):
  match item:
    case None{}:
      IO.die(Report, 1, "Result queue closed before all files completed.")
    case Some{value}:
      IO.pure(Report, value)

def render_progress(done: Nat, total: Nat, started: Nat) -> IO(Unit):
  do IO<Unit>:
    now : Nat <- Time.mono.ms()
    IO.print(Core.progress(done, total, Nat.div(Nat.sub(now, started), 1000n)))

def finish(failed: Bool) -> IO(Unit):
  match failed:
    case False{}:
      IO.pure(Unit, Unit{})
    case True{}:
      IO.exit(1)

def report_loop(left: Nat, +done: Nat, +total: Nat, +started: Nat, +out: Chan(Report), +failed: Bool) -> IO(Unit):
  match left:
    case 0n:
      do IO<Unit>:
        Chan.close(Report, out)
        finish(failed)
    case 1n+rest:
      do IO<Unit>:
        item : Maybe<&1, Report> <- Chan.recv(Report, out)
        +report : Report <- ensure_report(item)
        show_report(report)
        render_progress(1n+done, total, started)
        report_loop(rest, 1n+done, total, started, out, failed || report_failed(report))

def announce_journal(result: Host.Reply) -> IO(Unit):
  match result:
    case Host.Error{message}:
      IO.die(Unit, 1, "Cannot start the recovery journal: " ++ message)
    case Host.Output{+id}:
      do IO<Unit>:
        IO.print("Run ID: " ++ id)
        IO.print("Undo this run: ai-renamer --rollback " ++ id)

def start_scan(scan: Scan, +settings: Settings, jobs: Nat) -> IO(Unit):
  match scan:
    case Scan{+files, dirs, +warnings}:
      +total = List.length(&2, Target, files)
      +workers = Nat.min(total, jobs)
      do IO<Unit>:
        journal : Host.Reply <- Host.begin_run()
        announce_journal(journal)
        log_all(dirs, "Processing directory: ")
        log_all(warnings, "🟡 Directory error: ")
        +started : Nat <- Time.mono.ms()
        render_progress(0n, total, started)
        +inbox : Chan(Target) <- Chan.new(Target, U32.from_nat(workers))
        +out : Chan(Report) <- Chan.new(Report, U32.from_nat(workers))
        IO.spawn(Unit, enqueue(files, inbox))
        start_workers(workers, total, inbox, out, settings)
        report_loop(total, 0n, total, started, out, Bool.not(List.is_empty(&2, String, warnings)))

def reply_hit(reply: Host.Reply) -> Bool:
  match reply:
    case Host.Output{text}:
      String.eq(text, "1")
    case Host.Error{_}:
      False{}

def regex_any(regexes: List<&2, Pattern.Regex>, +shown: String) -> IO(Bool):
  match regexes:
    case Nil{}:
      IO.pure(Bool, False{})
    case Con{Pattern.Regex{body, flags}, rest}:
      do IO<Bool>:
        reply : Host.Reply <- Host.regex(body, flags, shown)
        later : Bool <- regex_any(rest, shown)
        return reply_hit(reply) || later

def picked(glob: Bool, regexes: List<&2, Pattern.Regex>, shown: String) -> IO(Bool):
  match glob:
    case True{}:
      IO.pure(Bool, True{})
    case False{}:
      regex_any(regexes, shown)

def keep_target(keep: Bool, target: Target, acc: List<&2, Target>) -> List<&2, Target>:
  match keep:
    case True{}:
      target <> acc
    case False{}:
      acc

def pick_files(files: List<&2, Target>, +patterns: List<&2, String>, +regexes: List<&2, Pattern.Regex>,
  acc: List<&2, Target>) -> IO(List<&2, Target>):
  match files:
    case Nil{}:
      IO.pure(List<&2, Target>, List.reverse(&2, Target, acc))
    case Con{Target{path, +shown, stamp}, rest}:
      do IO<List<&2, Target>>:
        keep : Bool <- picked(Pattern.matches(patterns, shown), regexes, shown)
        kept : List<&2, Target> <- pick_files(rest, patterns, regexes, keep_target(keep, Target{path, shown, stamp}, acc))
        return kept

def pick_scan(scan: Scan, +patterns: List<&2, String>) -> IO(Scan):
  match scan:
    case Scan{files, dirs, warnings}:
      do IO<Scan>:
        kept : List<&2, Target> <- pick_files(files, patterns, Pattern.regexes(patterns), [])
        return Scan{kept, dirs, warnings}

def on_scan(result: Host.Reply, +settings: Settings, patterns: List<&2, String>, jobs: Nat) -> IO(Unit):
  match result:
    case Host.Error{message}:
      IO.die(Unit, 1, message)
    case Host.Output{content}:
      do IO<Unit>:
        scan : Scan <- pick_scan(read_records(Host.unpack(content), [], [], []), patterns)
        start_scan(scan, settings, jobs)

def run(path: String, +settings: Settings) -> IO(Unit):
  match settings:
    case Config{+provider, +base, _, +model, _, _, _, _, +recursive, _, +jobs, +patterns, +template, _}:
      do IO<Unit>:
        IO.print("Provider: " ++ provider ++ "  Model: " ++ model ++ "  Endpoint: " ++ base ++ "  Jobs: " ++ Nat.show(jobs))
        log_nonempty("Pattern: " ++ String.join(patterns, ", "), List.is_empty(&2, String, patterns))
        log_nonempty("Template: " ++ template, String.is_empty(template))
        scanned : Host.Reply <- Host.scan(path, recursive)
        on_scan(scanned, settings, patterns, jobs)

def on_model(model: String, path: String, fields: List<&2, String>, provider: String) -> IO(Unit):
  match model:
    case SNil{}:
      IO.die(Unit, 1, "No suitable model found.")
    case SCon{head, tail}:
      run(path, assemble(fields, provider, SCon{head, tail}))

def on_models(result: Host.Reply, path: String, fields: List<&2, String>, provider: String) -> IO(Unit):
  match result:
    case Host.Error{message}:
      IO.die(Unit, 1, "Model discovery: " ++ message)
    case Host.Output{+models}:
      do IO<Unit>:
        IO.print("Available models: " ++ String.join(Host.unpack(models), ", "))
        on_model(Core.choose_model(Host.unpack(models)), path, fields, provider)

def discover(is_openai: Bool, path: String, +fields: List<&2, String>, +provider: String) -> IO(Unit):
  match is_openai:
    case True{}:
      on_model("gpt-4o", path, fields, provider)
    case False{}:
      do IO<Unit>:
        result : Host.Reply <- Model.models(provider,
          Core.or_default(provider_setting(provider, fields, "defaultBaseURL"), default_url(provider)), provider_setting(provider, fields, "defaultApiKey"))
        on_models(result, path, fields, provider)

def resolve(model: String, path: String, fields: List<&2, String>, +provider: String) -> IO(Unit):
  match model:
    case SNil{}:
      discover(String.eq(provider, "openai"), path, fields, provider)
    case SCon{head, tail}:
      on_model(SCon{head, tail}, path, fields, provider)

def validate(allowed: Bool, path: String, +fields: List<&2, String>, +provider: String) -> IO(Unit):
  match allowed:
    case True{}:
      resolve(provider_setting(provider, fields, "defaultModel"), path, fields, provider)
    case False{}:
      IO.die(Unit, 1, "Supported providers are ollama, lm-studio, openai, and local.")

def select_provider(path: String, fields: List<&2, String>, +provider: String) -> IO(Unit):
  validate(Core.one_of(["ollama", "lm-studio", "openai", "local"], provider), path, fields, provider)

def with_fields(path: String, +fields: List<&2, String>) -> IO(Unit):
  select_provider(path, fields, Core.or_default(Options.get(fields, "defaultProvider"), "ollama"))

# Settings for this run only are added after the saved ones.
def on_config(config: Host.Reply, path: String, run: List<&2, String>) -> IO(Unit):
  match config:
    case Host.Error{message}:
      IO.die(Unit, 1, "Config: " ++ message)
    case Host.Output{raw}:
      with_fields(path, List.append(&2, String, Host.unpack(raw), run))

def print_host(result: Host.Reply) -> IO(Unit):
  match result:
    case Host.Output{text}:
      IO.print(text)
    case Host.Error{message}:
      IO.die(Unit, 1, message)

def run_rollback(id: String) -> IO(Unit):
  do IO<Unit>:
    result : Host.Reply <- Host.rollback(id, Rollback.policy())
    print_host(result)

def list_runs() -> IO(Unit):
  do IO<Unit>:
    result : Host.Reply <- Host.runs()
    print_host(result)

def die_on_error(reply: Host.Reply) -> IO(Unit):
  match reply:
    case Host.Error{message}:
      IO.die(Unit, 1, message)
    case Host.Output{_}:
      IO.pure(Unit, Unit{})

# A regular expression that does not compile stops the run before it starts.
def check_regexes(regexes: List<&2, Pattern.Regex>) -> IO(Unit):
  match regexes:
    case Nil{}:
      IO.pure(Unit, Unit{})
    case Con{Pattern.Regex{body, flags}, rest}:
      do IO<Unit>:
        reply : Host.Reply <- Host.regex(body, flags, "")
        die_on_error(reply)
        check_regexes(rest)

def die_with(error: Maybe<&2, String>) -> IO(Unit):
  match error:
    case None{}:
      IO.pure(Unit, Unit{})
    case Some{message}:
      IO.die(Unit, 1, message)

def template_error(none: Bool, error: Maybe<&2, String>) -> Maybe<&2, String>:
  match none:
    case True{}:
      None{}
    case False{}:
      error

def format_error(ok: Bool, +format: String, later: Maybe<&2, String>) -> Maybe<&2, String>:
  match ok:
    case True{}:
      later
    case False{}:
      Some{"--date-format " ++ format ++ " is not a date format. Use YYYY, YY, MM and DD, like DD.MM.YYYY"}

# A template or date format that cannot work stops the run before it starts.
def check_template(+template: String, +format: String) -> IO(Unit):
  +used = Core.or_default(format, "YYYY-MM-DD")
  die_with(format_error(Template.date_format_ok(used), used, template_error(String.is_empty(template), Template.check(template))))

def start(args: Options.Parsed) -> IO(Unit):
  match args:
    case Options.Rollback{id}:
      run_rollback(id)
    case Options.Runs{}:
      list_runs()
    case Options.Help{}:
      IO.print(Options.help())
    case Options.Version{}:
      IO.print("ai-renamer 2.1.0")
    case Options.Invalid{message}:
      IO.die(Unit, 1, message)
    case Options.Args{path, settings, +run}:
      do IO<Unit>:
        check_regexes(Pattern.regexes(Options.get_all(run, "pattern")))
        check_template(Options.get(run, "template"), Options.get(run, "date-format"))
        config : Host.Reply <- Prefs.load(settings)
        on_config(config, path, run)

def main() -> IO(Unit):
  do IO<Unit>:
    args : List<&2, String> <- Options.argv()
    start(Options.parse(args))
