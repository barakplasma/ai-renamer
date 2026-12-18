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
import ./Cost.bend as Cost
import ./Plan.bend as Plan
import ./Watch.bend as Watch
import ./Retry.bend as Retry
import ./Folder.bend as Folder
import ./Photo.bend as Photo
import ./Providers.bend as Providers
import ./Batch.bend as Batch
import 0x597f8af3f77d8983aacfa076df42d235/main.bend as Json
import 0x597f8af3f77d8983aacfa076df42d235/src/value.bend as Value

type Settings is Data:
  Config{provider: String, base: String, key: String, model: String, frames: Nat, style: String,
    chars: Nat, language: String, recursive: String, custom: String, jobs: Nat, patterns: List<&2, String>,
    template: String, date_format: String, limit: String, dry: Bool, subfolders: String, place: Bool}

type Target is Data:
  Target{path: String, shown: String, stamp: String}

type Scan is Data:
  Scan{files: List<&2, Target>, directories: List<&2, String>, warnings: List<&2, String>}

type Report is Data:
  Report{message: String, failed: Bool, usage: String}

# What a request used, as Model.usage gives it: "" when no request was made.
def with_usage(report: Report, +usage: String) -> Report:
  match report:
    case Report{message, failed, _}:
      Report{message, failed, usage}

def default_url(+provider: String) -> String:
  Providers.url(provider)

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

# --budget caps each answer's length, by --max-output or 2,048 tokens.
def limit_setting(+fields: List<&2, String>) -> String:
  Core.choose_match(String.is_empty(Options.get(fields, "budget")), "", Core.or_default(Options.get(fields, "max-output"), "2048"))

def assemble(+fields: List<&2, String>, +provider: String, model: String) -> Settings:
  Config{provider, Core.or_default(provider_setting(provider, fields, "defaultBaseURL"), default_url(provider)),
    provider_setting(provider, fields, "defaultApiKey"), model, setting_number(Options.get(fields, "defaultFrames"), 3n, 64n),
    Core.or_default(Options.get(fields, "defaultCase"), "kebabCase"), setting_number(Options.get(fields, "defaultChars"), 20n, 255n),
    Core.or_default(Options.get(fields, "defaultLanguage"), "English"), Options.get(fields, "defaultIncludeSubdirectories"),
    Options.get(fields, "defaultCustomPrompt"), setting_number(Options.get(fields, "defaultJobs"), 16n, 64n),
    Options.get_all(fields, "pattern"), Options.get(fields, "template"),
    Core.or_default(Options.get(fields, "date-format"), "YYYY-MM-DD"), limit_setting(fields), String.eq(Options.get(fields, "dry-run"), "true"),
    Options.get(fields, "subfolders"), Bool.not(String.eq(Options.get(fields, "hide-location"), "true"))}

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
      Report{"🟢 Renamed: " ++ shown ++ " to " ++ target, False{}, ""}
    case Host.Error{message}:
      Report{"🔴 Rename error: " ++ shown ++ ": " ++ message, True{}, ""}

def apply_name(+name: String, path: String, +shown: String, stamp: String, empty: Bool) -> IO(Report):
  match empty:
    case True{}:
      IO.pure(Report, Report{"🔴 Model returned no usable filename: " ++ shown, True{}, ""})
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
      IO.pure(Report, Report{"🔴 Processing error: " ++ shown ++ ": " ++ message, True{}, ""})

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

# One ask of the model, and where it leaves the file: renamed, failed, or
# asked again because the name is taken by another file.
type Turn is Data:
  Asking{asked: Nat, taken: List<&2, String>, used: String}
  Answered{report: Report}

def turn_done(+report: Report, +used: String) -> IO(Turn):
  IO.pure(Turn, Answered{with_usage(report, used)})

def decided(next: Retry.Next, +name: String, +prefix: String, asked: Nat, taken: List<&2, String>, +used: String, path: String,
  +shown: String, stamp: String) -> IO(Turn):
  match next:
    case Retry.RenameNow{}:
      do IO<Turn>:
        result : Host.Reply <- Host.rename_file(path, prefix ++ name, shown, stamp)
        return Answered{with_usage(renamed(result, shown), used)}
    case Retry.AskAgain{}:
      IO.pure(Turn, Asking{asked, List.append(&2, String, taken, [name]), used})

def checked(empty: Bool, +name: String, +prefix: String, +asked: Nat, most: Nat, taken: List<&2, String>, +used: String,
  +path: String, +shown: String, stamp: String) -> IO(Turn):
  match empty:
    case True{}:
      turn_done(Report{"🔴 Model returned no usable filename: " ++ shown, True{}, ""}, used)
    case False{}:
      do IO<Turn>:
        reply : Host.Reply <- Host.name_check(path, prefix ++ name)
        turn : Turn <- decided(Retry.next(Retry.read_check(reply_text(reply)), asked, most), name, prefix, asked, taken, used,
          path, shown, stamp)
        return turn

def answered(answer: Host.Reply, +prefix: String, asked: Nat, most: Nat, taken: List<&2, String>, +used: String, path: String,
  +shown: String, stamp: String, +style: String, +chars: Nat) -> IO(Turn):
  match answer:
    case Host.Output{text}:
      +name = Core.filename(Core.clean_model_text(text), style, chars)
      checked(String.is_empty(name), name, prefix, asked, most, taken, used, path, shown, stamp)
    case Host.Error{message}:
      turn_done(Report{"🔴 Processing error: " ++ shown ++ ": " ++ message, True{}, ""}, used)

def ask_once(+prefix: String, +asked: Nat, most: Nat, +taken: List<&2, String>, +spent: String, provider: String, base: String, key: String,
  model: String, frames: String, +style: String, +chars: Nat, language: String, custom: String, +path: String, shown: String,
  stamp: String, kind: String, limit: String, details: String) -> IO(Turn):
  do IO<Turn>:
    +result : Host.Reply <- Model.suggest(provider, base, key, model, kind,
      frames, path, Core.prompt(style, chars, language) ++ details ++ Retry.taken_line(taken), custom, limit)
    turn : Turn <- answered(Model.answer(result), prefix, Nat.add(asked, 1n), most, taken,
      Retry.add_usage(spent, Model.usage(result)), path, shown, stamp, style, chars)
    return turn

# Fuel is the most asks, so the loop always ends; the last ask renames.
def ask_name(fuel: Nat, turn: Turn, +prefix: String, +most: Nat, +provider: String, +base: String, +key: String, +model: String,
  +frames: String, +style: String, +chars: Nat, +language: String, +custom: String, +path: String, +shown: String,
  +stamp: String, +kind: String, +limit: String, +details: String) -> IO(Report):
  match fuel turn:
    case _ Answered{report}:
      IO.pure(Report, report)
    case 0n Asking{_, _, used}:
      IO.pure(Report, Report{"🔴 Model kept giving taken names: " ++ shown, True{}, used})
    case 1n+left Asking{asked, taken, used}:
      do IO<Report>:
        next : Turn <- ask_once(prefix, asked, most, taken, used, provider, base, key, model, frames, style, chars,
          language, custom, path, shown, stamp, kind, limit, details)
        report : Report <- ask_name(left, next, prefix, most, provider, base, key, model, frames, style, chars, language,
          custom, path, shown, stamp, kind, limit, details)
        return report

# A photo is dated by the day it was taken, anything else by the day it changed.
def suggest_name(provider: String, base: String, key: String, model: String, frames: String, +style: String, +chars: Nat,
  language: String, custom: String, +path: String, +shown: String, +stamp: String, +kind: String, +limit: String,
  mode: Folder.Mode, details: String, day: String) -> IO(Report):
  +most = Retry.asks(Bool.not(String.is_empty(limit)))
  do IO<Report>:
    modified : Host.Reply <- Host.date(stamp_seconds(stamp))
    +prefix : String = Folder.place(Folder.folder(mode, Folder.kind_named(kind), Core.or_default(day, reply_text(modified)), "", style),
      path)
    report : Report <- ask_name(most, Asking{0n, [], ""}, prefix, most, provider, base, key, model, frames, style, chars,
      language, custom, path, shown, stamp, kind, limit, details)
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

# With no field for the model to fill, nothing is asked and nothing is used.
def ask_fields(skip: Bool, provider: String, base: String, key: String, model: String, kind: String, frames: String,
  path: String, prompt: String, custom: String, limit: String) -> IO(Host.Reply):
  match skip:
    case True{}:
      IO.pure(Host.Reply, Host.Output{"\0"})
    case False{}:
      Model.suggest(provider, base, key, model, kind, frames, path, prompt, custom, limit)

def apply_template(+name: String, path: String, +shown: String, stamp: String, empty: Bool) -> IO(Report):
  match empty:
    case True{}:
      IO.pure(Report, Report{"🔴 No template field had a value: " ++ shown, True{}, ""})
    case False{}:
      do IO<Report>:
        result : Host.Reply <- Host.rename_file(path, name, shown, stamp)
        return renamed(result, shown)

# --subfolders date: the date the model read, else the day the photo was taken, else the day the file changed.
def folder_date(+values: List<&2, Template.Value>) -> String:
  +found = Template.lookup(values, "date")
  Core.choose_match(Template.is_date(found), found, Template.day_of(values))

def templated(answer: Host.Reply, +keys: List<&2, String>, files: List<&2, Template.Value>, template: String, +style: String,
  chars: Nat, format: String, +path: String, +shown: String, stamp: String, mode: Folder.Mode, kind: String,
  +field: String) -> IO(Report):
  match answer:
    case Host.Output{+text}:
      +values = List.append(&2, Template.Value, model_values(Json.parse(Template.json_slice(text)), keys, text), files)
      +name = Template.name(template, values, style, chars, format)
      +folder = Folder.folder(mode, Folder.kind_named(kind), folder_date(values), Template.lookup(values, field), style)
      apply_template(Folder.place(folder, path) ++ name, path, shown, stamp, String.is_empty(name))
    case Host.Error{message}:
      IO.pure(Report, Report{"🔴 Processing error: " ++ shown ++ ": " ++ message, True{}, ""})

def field_list(empty: Bool, field: String) -> List<&2, String>:
  match empty:
    case True{}:
      []
    case False{}:
      [field]

def suggest_fields(provider: String, base: String, key: String, model: String, frames: String, +style: String, +chars: Nat,
  language: String, custom: String, +template: String, format: String, +path: String, +shown: String, +stamp: String,
  +kind: String, limit: String, mode: Folder.Mode, +field: String, details: String, day: String) -> IO(Report):
  +keys = Template.model_keys(List.append(&2, String, Template.keys(template), field_list(String.is_empty(field), field)), [])
  do IO<Report>:
    +answer : Host.Reply <- ask_fields(List.is_empty(&2, String, keys), provider, base, key, model, kind, frames, path,
      Template.prompt(keys, language, chars) ++ details, custom, limit)
    modified : Host.Reply <- Host.date(stamp_seconds(stamp))
    today : Host.Reply <- Host.date("")
    report : Report <- templated(Model.answer(answer), keys, [Template.Value{"original", Template.stem(shown)},
      Template.Value{"taken", day}, Template.Value{"modified", reply_text(modified)}, Template.Value{"today", reply_text(today)}],
      template, style, chars, format, path, shown, stamp, mode, kind, field)
    return with_usage(report, Model.usage(answer))

def suggest_by(plain: Bool, provider: String, base: String, key: String, model: String, frames: String, style: String, chars: Nat,
  language: String, custom: String, template: String, format: String, path: String, shown: String, stamp: String, kind: String,
  limit: String, mode: Folder.Mode, field: String, details: String, day: String) -> IO(Report):
  match plain:
    case True{}:
      suggest_name(provider, base, key, model, frames, style, chars, language, custom, path, shown, stamp, kind, limit, mode,
        details, day)
    case False{}:
      suggest_fields(provider, base, key, model, frames, style, chars, language, custom, template, format, path, shown, stamp, kind,
        limit, mode, field, details, day)

# Only photos are read for their EXIF.
def photo_info(image: Bool, path: String) -> IO(List<&2, String>):
  match image:
    case True{}:
      Host.photo_info(path)
    case False{}:
      IO.pure(List<&2, String>, [])

# --subfolders FIELD without a template asks for a title as well, the new name.
# With --hide-location the material reader also takes the place out of the image.
def suggest(settings: Settings, +path: String, shown: String, stamp: String, +kind: String) -> IO(Report):
  match settings:
    case Config{provider, base, key, model, frames, style, chars, language, _, custom, _, _, +template, format, limit, _, +subfolders,
      +place}:
      +mode = Folder.read_mode(subfolders)
      +field = Folder.field_key(mode)
      +plain = String.is_empty(template) && String.is_empty(field)
      +image = String.eq(kind, "image")
      do IO<Report>:
        +info : List<&2, String> <- photo_info(image, path)
        report : Report <- suggest_by(plain, provider, base, key, model,
          Core.choose_match(image && Bool.not(place), "hide-location", Nat.show(frames)), style, chars, language, custom,
          Core.choose_match(String.is_empty(template), "{title}", template), format, path, shown, stamp, kind, limit, mode, field,
          Photo.details(info, place), Photo.taken_day(info))
        return report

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
      IO.pure(Report, Report{"🟡 Unsupported file: " ++ shown, False{}, ""})

def process_extension(convert: Bool, ext: String, settings: Settings, path: String, shown: String, stamp: String) -> IO(Report):
  match convert:
    case True{}:
      suggest(settings, path, shown, stamp, "docling")
    case False{}:
      process_kind(Core.classify(ext), settings, path, shown, stamp)

def process_path(+ext: String, settings: Settings, path: String, shown: String, stamp: String) -> IO(Report):
  process_extension(Core.docling_extension(ext), ext, settings, path, shown, stamp)

def settings_dry(settings: Settings) -> Bool:
  match settings:
    case Config{_, _, _, _, _, _, _, _, _, _, _, _, _, _, _, dry, _, _}:
      dry

def relabeled(dry: Bool, report: Report) -> Report:
  match report:
    case Report{message, failed, usage}:
      Report{Plan.relabel(dry, message), failed, usage}

def process_target(target: Target, +settings: Settings) -> IO(Report):
  match target:
    case Target{+path, shown, stamp}:
      do IO<Report>:
        report : Report <- process_path(Files.path.extension(path), settings, path, shown, stamp)
        return relabeled(settings_dry(settings), report)

# A file sent to a worker, with the money held back for it.
type Ticket is Data:
  Ticket{target: Target, held: U32}

type Outcome is Data:
  Outcome{report: Report, held: U32}

# Prices and limits for one run. Without --budget the budget is the largest amount and every file goes.
type Meter is Data:
  Meter{price: Cost.Price, budget: U32, frames: U32, extra: U32, limit: U32, shown: Bool}

type Dispatch is Data:
  Dispatch{files: List<&2, Target>, running: Nat, ledger: Cost.Ledger, done: Nat, failed: Bool, skipped: Nat, over: Bool}

def send_result(out: Chan(Outcome), outcome: Outcome, next: IO(Unit)) -> IO(Unit):
  do IO<Unit>:
    _ : Result<&1, &1, Outcome, Unit> <- Chan.send(Outcome, out, outcome)
    next

def use_task(item: Maybe<&1, Ticket>, out: Chan(Outcome), settings: Settings, next: IO(Unit)) -> IO(Unit):
  match item:
    case None{}:
      IO.pure(Unit, Unit{})
    case Some{Ticket{target, held}}:
      do IO<Unit>:
        report : Report <- process_target(target, settings)
        send_result(out, Outcome{report, held}, next)

def worker(fuel: Nat, +inbox: Chan(Ticket), +out: Chan(Outcome), +settings: Settings) -> IO(Unit):
  match fuel:
    case 0n:
      IO.pure(Unit, Unit{})
    case 1n+left:
      do IO<Unit>:
        item : Maybe<&1, Ticket> <- Chan.recv(Ticket, inbox)
        use_task(item, out, settings, worker(left, inbox, out, settings))

def start_workers(jobs: Nat, +total: Nat, +inbox: Chan(Ticket), +out: Chan(Outcome), +settings: Settings) -> IO(Unit):
  match jobs:
    case 0n:
      IO.pure(Unit, Unit{})
    case 1n+left:
      do IO<Unit>:
        IO.spawn(Unit, worker(total, inbox, out, settings))
        start_workers(left, total, inbox, out, settings)

def ensure_outcome(item: Maybe<&1, Outcome>) -> IO(Outcome):
  match item:
    case None{}:
      IO.die(Outcome, 1, "Result queue closed before all files completed.")
    case Some{value}:
      IO.pure(Outcome, value)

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

def meter_price(meter: Meter) -> Cost.Price:
  match meter:
    case Meter{price, _, _, _, _, _}:
      price

def meter_budget(meter: Meter) -> U32:
  match meter:
    case Meter{_, budget, _, _, _, _}:
      budget

def stamp_part(parts: List<&2, String>) -> String:
  match parts:
    case Con{_, Con{_, Con{size, _}}}:
      size
    case _:
      ""

# The stamp is device:inode:size:seconds:nanoseconds, so the size is the third part.
def stamp_size(stamp: String) -> U32:
  Cost.tokens(stamp_part(String.split(stamp, ':')))

def choose_kind(docling: Bool, +ext: String) -> Core.FileKind:
  match docling:
    case True{}:
      Core.TextFile{}
    case False{}:
      Core.classify(ext)

def cost_kind(+path: String) -> Core.FileKind:
  +ext = Files.path.extension(path)
  choose_kind(Core.docling_extension(ext), ext)

# An unsupported file is never sent, so nothing is held back for it.
def reserve_kind(kind: Core.FileKind, meter: Meter, size: U32) -> U32:
  match kind:
    case Core.Unsupported{}:
      0
    case _:
      match meter:
        case Meter{price, _, frames, extra, limit, _}:
          Cost.reservation(price, kind, size, frames, extra, limit)

def reserve(+meter: Meter, target: Target) -> U32:
  match target:
    case Target{path, _, stamp}:
      reserve_kind(cost_kind(path), meter, stamp_size(stamp))

def typical_kind(kind: Core.FileKind, meter: Meter, size: U32) -> U32:
  match kind:
    case Core.Unsupported{}:
      0
    case _:
      match meter:
        case Meter{price, _, frames, extra, _, _}:
          Cost.typical(price, kind, size, frames, extra)

def typical_of(+meter: Meter, target: Target) -> U32:
  match target:
    case Target{path, _, stamp}:
      typical_kind(cost_kind(path), meter, stamp_size(stamp))

def sum_reserved(files: List<&2, Target>, +meter: Meter, +acc: U32) -> U32:
  match files:
    case Nil{}:
      acc
    case Con{target, rest}:
      sum_reserved(rest, meter, Cost.sat_add(acc, reserve(meter, target)))

def sum_typical(files: List<&2, Target>, +meter: Meter, +acc: U32) -> U32:
  match files:
    case Nil{}:
      acc
    case Con{target, rest}:
      sum_typical(rest, meter, Cost.sat_add(acc, typical_of(meter, target)))

def budget_note(+budget: U32) -> String:
  Core.choose_match(U32.is_eq(budget, Cost.most()), "", " (budget " ++ Cost.show(budget) ++ ")")

# "At most" is a real limit only with --budget, which caps every answer's length.
def most_note(+budget: U32, +files: List<&2, Target>, +meter: Meter) -> String:
  Core.choose_match(U32.is_eq(budget, Cost.most()), "", ", at most " ++ Cost.show(sum_reserved(files, meter, 0)) ++ budget_note(budget))

def count_files(+n: Nat) -> String:
  Nat.show(n) ++ Core.choose_match(Nat.is_eq(n, 1n), " file", " files")

def show_estimate(shown: Bool, +files: List<&2, Target>, +meter: Meter) -> IO(Unit):
  match shown:
    case False{}:
      IO.pure(Unit, Unit{})
    case True{}:
      IO.print("Estimate: " ++ count_files(List.length(&2, Target, files)) ++ ", about " ++ Cost.show(sum_typical(files, meter, 0)) ++
        most_note(meter_budget(meter), files, meter))

def meter_shown(meter: Meter) -> Bool:
  match meter:
    case Meter{_, _, _, _, _, shown}:
      shown

def skipped_note(+skipped: Nat) -> String:
  Core.choose_match(Nat.is_le(skipped, 0n), "", " Skipped " ++ count_files(skipped) ++ " to stay within the budget.")

def show_spent(shown: Bool, ledger: Cost.Ledger, +budget: U32, +skipped: Nat) -> IO(Unit):
  match shown:
    case False{}:
      IO.pure(Unit, Unit{})
    case True{}:
      IO.print("Spent: about " ++ Cost.show(Cost.spent(ledger)) ++ budget_note(budget) ++ "." ++ skipped_note(skipped))

def settled(report: Report, +held: U32, state: Dispatch, +meter: Meter, total: Nat, started: Nat) -> IO(Dispatch):
  match report state:
    case Report{+message, bad, +usage} Dispatch{files, running, ledger, +done, failed, skipped, over}:
      +actual = Cost.actual(usage, meter_price(meter), held)
      do IO<Dispatch>:
        log_nonempty(message, String.is_empty(message))
        render_progress(1n+done, total, started)
        return Dispatch{files, Nat.sub(running, 1n), Cost.settle(ledger, held, actual), 1n+done, failed || bad, skipped,
          over || U32.is_lt(held, actual)}

def settle_outcome(outcome: Outcome, state: Dispatch, +meter: Meter, total: Nat, started: Nat) -> IO(Dispatch):
  match outcome:
    case Outcome{report, held}:
      settled(report, held, state, meter, total, started)

def receive(state: Dispatch, +out: Chan(Outcome), +meter: Meter, total: Nat, started: Nat) -> IO(Dispatch):
  do IO<Dispatch>:
    item : Maybe<&1, Outcome> <- Chan.recv(Outcome, out)
    outcome : Outcome <- ensure_outcome(item)
    settle_outcome(outcome, state, meter, total, started)

def skip_file(target: Target, rest: List<&2, Target>, running: Nat, ledger: Cost.Ledger, +done: Nat, failed: Bool, +skipped: Nat,
  over: Bool, total: Nat, started: Nat) -> IO(Dispatch):
  match target:
    case Target{_, shown, _}:
      do IO<Dispatch>:
        IO.print("⏸ Skipped to stay within the budget: " ++ shown)
        render_progress(1n+done, total, started)
        return Dispatch{rest, running, ledger, 1n+done, failed, 1n+skipped, over}

def send_ticket(target: Target, +held: U32, rest: List<&2, Target>, +running: Nat, ledger: Cost.Ledger, done: Nat, failed: Bool,
  skipped: Nat, over: Bool, +inbox: Chan(Ticket)) -> IO(Dispatch):
  do IO<Dispatch>:
    _ : Result<&1, &1, Ticket, Unit> <- Chan.send(Ticket, inbox, Ticket{target, held})
    return Dispatch{rest, 1n+running, ledger, done, failed, skipped, over}

def admitted(admit: Cost.Admit, target: Target, +held: U32, rest: List<&2, Target>, +running: Nat, +ledger: Cost.Ledger, done: Nat,
  failed: Bool, skipped: Nat, over: Bool, +inbox: Chan(Ticket), +out: Chan(Outcome), +meter: Meter, total: Nat, started: Nat) -> IO(Dispatch):
  match admit:
    case Cost.Go{next}:
      send_ticket(target, held, rest, running, next, done, failed, skipped, over, inbox)
    case Cost.Hold{}:
      receive(Dispatch{target <> rest, running, ledger, done, failed, skipped, over}, out, meter, total, started)
    case Cost.Drop{}:
      skip_file(target, rest, running, ledger, done, failed, skipped, over, total, started)

def offer(+target: Target, rest: List<&2, Target>, +running: Nat, +ledger: Cost.Ledger, done: Nat, failed: Bool, skipped: Nat, over: Bool,
  +inbox: Chan(Ticket), +out: Chan(Outcome), +meter: Meter, total: Nat, started: Nat) -> IO(Dispatch):
  +held = reserve(meter, target)
  admitted(Cost.admit(ledger, held, meter_budget(meter)), target, held, rest, running, ledger, done, failed, skipped, over,
    inbox, out, meter, total, started)

# No slot is free, or a request cost more than was held for it: wait for one to finish,
# and once nothing is running, skip what is left.
def blocked(idle: Bool, target: Target, rest: List<&2, Target>, running: Nat, ledger: Cost.Ledger, done: Nat, failed: Bool, skipped: Nat,
  over: Bool, +out: Chan(Outcome), +meter: Meter, total: Nat, started: Nat) -> IO(Dispatch):
  match idle:
    case True{}:
      skip_file(target, rest, running, ledger, done, failed, skipped, over, total, started)
    case False{}:
      receive(Dispatch{target <> rest, running, ledger, done, failed, skipped, over}, out, meter, total, started)

def next_file(free: Bool, +target: Target, rest: List<&2, Target>, +running: Nat, +ledger: Cost.Ledger, done: Nat, failed: Bool,
  skipped: Nat, over: Bool, +inbox: Chan(Ticket), +out: Chan(Outcome), +meter: Meter, total: Nat, started: Nat) -> IO(Dispatch):
  match free:
    case True{}:
      offer(target, rest, running, ledger, done, failed, skipped, over, inbox, out, meter, total, started)
    case False{}:
      blocked(Nat.is_le(running, 0n), target, rest, running, ledger, done, failed, skipped, over, out, meter, total, started)

def drain(idle: Bool, state: Dispatch, +out: Chan(Outcome), +meter: Meter, total: Nat, started: Nat) -> IO(Dispatch):
  match idle:
    case True{}:
      IO.pure(Dispatch, state)
    case False{}:
      receive(state, out, meter, total, started)

def on_files(files: List<&2, Target>, free: Bool, +running: Nat, +ledger: Cost.Ledger, done: Nat, failed: Bool, skipped: Nat, over: Bool,
  +inbox: Chan(Ticket), +out: Chan(Outcome), +meter: Meter, total: Nat, started: Nat) -> IO(Dispatch):
  match files:
    case Nil{}:
      drain(Nat.is_le(running, 0n), Dispatch{[], running, ledger, done, failed, skipped, over}, out, meter, total, started)
    case Con{target, rest}:
      next_file(free, target, rest, running, ledger, done, failed, skipped, over, inbox, out, meter, total, started)

def step(state: Dispatch, +slots: Nat, +inbox: Chan(Ticket), +out: Chan(Outcome), +meter: Meter, total: Nat, started: Nat) -> IO(Dispatch):
  match state:
    case Dispatch{files, +running, ledger, done, failed, skipped, +over}:
      on_files(files, Nat.is_lt(running, slots) && Bool.not(over), running, ledger, done, failed, skipped, over,
        inbox, out, meter, total, started)

# Every step sends, skips or settles one file, so two steps per file are enough.
def drive(fuel: Nat, state: Dispatch, +slots: Nat, +inbox: Chan(Ticket), +out: Chan(Outcome), +meter: Meter, +total: Nat,
  +started: Nat) -> IO(Dispatch):
  match fuel:
    case 0n:
      IO.pure(Dispatch, state)
    case 1n+left:
      do IO<Dispatch>:
        next : Dispatch <- step(state, slots, inbox, out, meter, total, started)
        drive(left, next, slots, inbox, out, meter, total, started)

def wrap_up(state: Dispatch, +meter: Meter) -> IO(Unit):
  match state:
    case Dispatch{_, _, ledger, _, failed, skipped, _}:
      do IO<Unit>:
        show_spent(meter_shown(meter), ledger, meter_budget(meter), skipped)
        finish(failed)

# Sends files to a pool of workers and waits for all of them. What was spent,
# skipped or failed before carries on, so a watch keeps one budget.
def run_batch(+files: List<&2, Target>, ledger: Cost.Ledger, failed: Bool, skipped: Nat, over: Bool, +settings: Settings,
  +meter: Meter, jobs: Nat) -> IO(Dispatch):
  +total = List.length(&2, Target, files)
  +workers = Nat.min(total, jobs)
  do IO<Dispatch>:
    +started : Nat <- Time.mono.ms()
    render_progress(0n, total, started)
    +inbox : Chan(Ticket) <- Chan.new(Ticket, U32.from_nat(workers))
    +out : Chan(Outcome) <- Chan.new(Outcome, U32.from_nat(workers))
    start_workers(workers, total, inbox, out, settings)
    last : Dispatch <- drive(Nat.add(2n, Nat.mul(2n, total)), Dispatch{files, 0n, ledger, 0n, failed, skipped, over},
      workers, inbox, out, meter, total, started)
    Chan.close(Ticket, inbox)
    Chan.close(Outcome, out)
    return last

def announce_id(dry: Bool, +id: String) -> IO(Unit):
  match dry:
    case True{}:
      do IO<Unit>:
        IO.print("Dry run: nothing will be renamed. Plan ID: " ++ id)
        IO.print("Rename the files to these names: ai-renamer --apply " ++ id)
    case False{}:
      do IO<Unit>:
        IO.print("Run ID: " ++ id)
        IO.print("Undo this run: ai-renamer --rollback " ++ id)

def announce_journal(result: Host.Reply, dry: Bool) -> IO(Unit):
  match result:
    case Host.Error{message}:
      IO.die(Unit, 1, "Cannot start the recovery journal: " ++ message)
    case Host.Output{+id}:
      announce_id(dry, id)

def run_scan(scan: Scan, +settings: Settings, +meter: Meter, jobs: Nat) -> IO(Dispatch):
  match scan:
    case Scan{+files, dirs, +warnings}:
      do IO<Dispatch>:
        journal : Host.Reply <- Host.begin_run(Core.choose_match(settings_dry(settings), "plan", ""))
        announce_journal(journal, settings_dry(settings))
        log_all(dirs, "Processing directory: ")
        log_all(warnings, "🟡 Directory error: ")
        show_estimate(meter_shown(meter), files, meter)
        last : Dispatch <- run_batch(files, Cost.Ledger{0, 0}, Bool.not(List.is_empty(&2, String, warnings)), 0n, False{},
          settings, meter, jobs)
        return last

def start_scan(scan: Scan, +settings: Settings, +meter: Meter, jobs: Nat) -> IO(Unit):
  do IO<Unit>:
    last : Dispatch <- run_scan(scan, settings, meter, jobs)
    wrap_up(last, meter)

# --batch: every file is first processed with the model's answers held back,
# which collects the requests. They go to the provider's batch API in one go;
# once the answers are back, the files are processed again and each request is
# answered from the batch. A request the batch never saw, like a second ask for
# a name that was taken, is sent on its own.
def collect(files: List<&2, Target>, +settings: Settings) -> IO(Unit):
  match files:
    case Nil{}:
      IO.pure(Unit, Unit{})
    case Con{target, rest}:
      do IO<Unit>:
        report : Report <- process_target(target, settings)
        collect(rest, settings)

def batch_text(reply: Host.Reply, +what: String) -> IO(String):
  match reply:
    case Host.Error{message}:
      IO.die(String, 1, what ++ " failed: " ++ message)
    case Host.Output{text}:
      IO.pure(String, text)

def json_ok(ok: Bool, parsed: Maybe<&2, Value.Json>, +status: String, +body: String, +what: String) -> IO(Value.Json):
  match ok parsed:
    case True{} Some{json}:
      IO.pure(Value.Json, json)
    case _ _:
      IO.die(Value.Json, 1, what ++ " failed with HTTP " ++ status ++ ": " ++ String.take(body, 400n))

def http_json(parts: List<&2, String>, +what: String) -> IO(Value.Json):
  match parts:
    case Con{+status, tail}:
      +body = String.join(tail, "\0")
      json_ok(String.starts_with(status, "2"), Json.parse(body), status, body, what)
    case Nil{}:
      IO.die(Value.Json, 1, what ++ " failed: no HTTP response.")

def field(+json: Value.Json, key: String) -> String:
  JsonData.string(Json.get(json, key))

def count_field(+json: Value.Json, key: String) -> String:
  Core.or_default(JsonData.number(Json.get(Json.get(json, "request_counts"), key)), "0")

type Polled is Data:
  BatchPending{status: String}
  BatchReady{answer: String}

def batch_ended(+id: String, +status: String) -> IO(Polled):
  IO.die(Polled, 1, "Batch " ++ id ++ " ended as " ++ status ++ ". Nothing was renamed.")

# Files: the answer is the output file's ID and the error file's ID.
def files_state(state: Batch.State, +id: String, +status: String, +json: Value.Json) -> IO(Polled):
  match state:
    case Batch.Finished{}:
      IO.pure(Polled, BatchReady{field(json, "output_file_id") ++ "\0" ++ field(json, "error_file_id")})
    case Batch.Stopped{}:
      batch_ended(id, status)
    case Batch.Waiting{}:
      IO.pure(Polled, BatchPending{status ++ " (" ++ count_field(json, "completed") ++ " of " ++ count_field(json, "total") ++ " done)"})

# OpenRouter: the answers come with the batch once it is completed.
def inline_state(state: Batch.State, +id: String, +status: String, +read: String) -> IO(Polled):
  match state:
    case Batch.Finished{}:
      IO.pure(Polled, BatchReady{read})
    case Batch.Stopped{}:
      batch_ended(id, status)
    case Batch.Waiting{}:
      IO.pure(Polled, BatchPending{status})

def inline_reply(ok: Bool, +code: String, +status: String, +read: String, rest: List<&2, String>, +id: String) -> IO(Polled):
  match ok:
    case True{}:
      inline_state(Batch.state(status), id, status, read)
    case False{}:
      IO.die(Polled, 1, "Checking batch " ++ id ++ " failed with HTTP " ++ code ++ ": " ++ String.join(rest, ""))

def inline_parts(parts: List<&2, String>, +id: String) -> IO(Polled):
  match parts:
    case Con{+code, Con{+status, Con{+read, rest}}}:
      inline_reply(String.starts_with(code, "2"), code, status, read, rest, id)
    case _:
      IO.die(Polled, 1, "Checking batch " ++ id ++ " failed: no HTTP response.")

def check_batch(inline: Bool, +base: String, +key: String, +id: String) -> IO(Polled):
  match inline:
    case True{}:
      do IO<Polled>:
        reply : Host.Reply <- Host.batch("fetch", Model.endpoint(base, "/v1/batches/" ++ id), key, "results")
        text : String <- batch_text(reply, "Checking batch " ++ id)
        polled : Polled <- inline_parts(Host.unpack(text), id)
        return polled
    case False{}:
      do IO<Polled>:
        reply : Host.Reply <- Host.http(Model.endpoint(base, "/v1/batches/" ++ id), key, "")
        text : String <- batch_text(reply, "Checking batch " ++ id)
        +json : Value.Json <- http_json(Host.unpack(text), "Checking batch " ++ id)
        +status : String = field(json, "status")
        polled : Polled <- files_state(Batch.state(status), id, status, json)
        return polled

# Fuel covers more than a day of looks at the longest wait.
def poll(fuel: Nat, polled: Polled, +before: String, +wait: U32, +inline: Bool, +base: String, +key: String, +id: String) -> IO(String):
  match fuel polled:
    case _ BatchReady{answer}:
      IO.pure(String, answer)
    case 0n BatchPending{_}:
      IO.die(String, 1, "Stopped waiting for batch " ++ id ++ ". It may still finish at the provider.")
    case 1n+left BatchPending{+status}:
      do IO<String>:
        log_nonempty("Batch status: " ++ status, String.eq(status, before))
        IO.sleep(wait)
        next : Polled <- check_batch(inline, base, key, id)
        answer : String <- poll(left, next, status, Batch.next_wait(wait), inline, base, key, id)
        return answer

def batch_line(+id: String) -> IO(Unit):
  IO.print("Batch " ++ id ++ " sent. Waiting for the answers; if you stop ai-renamer, the batch still runs and is paid for.")

def read_reply(ok: Bool, +code: String, read: String, rest: List<&2, String>) -> IO(Unit):
  match ok:
    case True{}:
      IO.print("Read " ++ read ++ " answers from the batch.")
    case False{}:
      IO.die(Unit, 1, "Reading the batch answers failed with HTTP " ++ code ++ ": " ++ String.join(rest, ""))

def read_parts(parts: List<&2, String>) -> IO(Unit):
  match parts:
    case Con{+code, Con{_, Con{read, rest}}}:
      read_reply(String.starts_with(code, "2"), code, read, rest)
    case _:
      IO.die(Unit, 1, "Reading the batch answers failed: no HTTP response.")

def read_output(none: Bool, +base: String, +key: String, +file: String) -> IO(Unit):
  match none:
    case True{}:
      IO.pure(Unit, Unit{})
    case False{}:
      do IO<Unit>:
        reply : Host.Reply <- Host.batch("fetch", Model.endpoint(base, "/v1/files/" ++ file ++ "/content"), key, "jsonl")
        text : String <- batch_text(reply, "Reading the batch answers")
        read_parts(Host.unpack(text))

def read_outputs(ids: List<&2, String>, +base: String, +key: String) -> IO(Unit):
  match ids:
    case Nil{}:
      IO.pure(Unit, Unit{})
    case Con{+file, rest}:
      do IO<Unit>:
        read_output(String.is_empty(file), base, key, file)
        read_outputs(rest, base, key)

def send_files(+base: String, +key: String, +window: String) -> IO(Unit):
  do IO<Unit>:
    uploaded : Host.Reply <- Host.batch("upload", Model.endpoint(base, "/v1/files"), key, "")
    text : String <- batch_text(uploaded, "Uploading the batch file")
    +file : Value.Json <- http_json(Host.unpack(text), "Uploading the batch file")
    created : Host.Reply <- Host.http(Model.endpoint(base, "/v1/batches"), key, Batch.create_body(field(file, "id"), window))
    made : String <- batch_text(created, "Creating the batch")
    +json : Value.Json <- http_json(Host.unpack(made), "Creating the batch")
    +id : String = field(json, "id")
    batch_line(id)
    outputs : String <- poll(4000n, BatchPending{field(json, "status")}, "", Batch.first_wait(), False{}, base, key, id)
    read_outputs(String.split(outputs, '\0'), base, key)

def send_inline(+base: String, +key: String, +model: String) -> IO(Unit):
  do IO<Unit>:
    sent : Host.Reply <- Host.batch("inline", Model.endpoint(base, "/v1/batches"), key, model)
    text : String <- batch_text(sent, "Sending the batch")
    +json : Value.Json <- http_json(Host.unpack(text), "Sending the batch")
    +id : String = field(json, "id")
    batch_line(id)
    read : String <- poll(4000n, BatchPending{field(json, "status")}, "", Batch.first_wait(), True{}, base, key, id)
    IO.print("Read " ++ read ++ " answers from the batch.")

def send_style(inline: Bool, +base: String, +key: String, +model: String, +window: String) -> IO(Unit):
  match inline:
    case True{}:
      send_inline(base, key, model)
    case False{}:
      send_files(base, key, window)

def send_batch(empty: Bool, +settings: Settings, +window: String) -> IO(Unit):
  match empty settings:
    case True{} _:
      IO.print("Nothing to send in a batch.")
    case False{} Config{+provider, +base, +key, +model, _, _, _, _, _, _, _, _, _, _, _, _, _, _}:
      send_style(String.eq(Batch.style(provider), "inline"), base, key, model, window)

def misses_line(+count: String) -> IO(Unit):
  log_nonempty(count ++ " requests were not in the batch and were sent on their own.", String.eq(count, "0") || String.is_empty(count))

def batch_scan(+scan: Scan, +settings: Settings, +meter: Meter, jobs: Nat, +window: String) -> IO(Unit):
  match scan:
    case Scan{+files, dirs, warnings}:
      do IO<Unit>:
        collecting : Host.Reply <- Host.batch("mode", "collect", "", "")
        IO.print("Preparing " ++ Nat.show(List.length(&2, Target, files)) ++ " files for the batch...")
        collect(files, settings)
        counted : Host.Reply <- Host.batch("count", "", "", "")
        +count : String = reply_text(counted)
        IO.print("Collected " ++ count ++ " requests.")
        send_batch(String.eq(count, "0"), settings, window)
        replaying : Host.Reply <- Host.batch("mode", "replay", "", "")
        last : Dispatch <- run_scan(Scan{files, dirs, warnings}, settings, meter, jobs)
        misses : Host.Reply <- Host.batch("misses", "", "", "")
        misses_line(reply_text(misses))
        wrap_up(last, meter)

def scan_now(window: String, +scan: Scan, +settings: Settings, +meter: Meter, jobs: Nat) -> IO(Unit):
  match window:
    case SNil{}:
      start_scan(scan, settings, meter, jobs)
    case SCon{c, rest}:
      batch_scan(scan, settings, meter, jobs, SCon{c, rest})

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

# window is "" without --batch.
def on_scan(result: Host.Reply, +settings: Settings, +meter: Meter, patterns: List<&2, String>, jobs: Nat, window: String) -> IO(Unit):
  match result:
    case Host.Error{message}:
      IO.die(Unit, 1, message)
    case Host.Output{content}:
      do IO<Unit>:
        scan : Scan <- pick_scan(read_records(Host.unpack(content), [], [], []), patterns)
        scan_now(window, scan, settings, meter, jobs)

def found_of(files: List<&2, Target>) -> List<&2, Watch.Found>:
  match files:
    case Nil{}:
      []
    case Con{Target{path, shown, stamp}, rest}:
      Watch.Found{path, shown, stamp} <> found_of(rest)

def targets_of(found: List<&2, Watch.Found>) -> List<&2, Target>:
  match found:
    case Nil{}:
      []
    case Con{Watch.Found{path, shown, stamp}, rest}:
      Target{path, shown, stamp} <> targets_of(rest)

type Watcher is Data:
  Watcher{state: Watch.Watching, run: Dispatch}

def watch_batch(quiet: Bool, +ready: List<&2, Target>, run: Dispatch, +settings: Settings, +meter: Meter, jobs: Nat) -> IO(Dispatch):
  match quiet run:
    case True{} _:
      IO.pure(Dispatch, run)
    case False{} Dispatch{_, _, ledger, _, failed, skipped, over}:
      run_batch(ready, ledger, failed, skipped, over, settings, meter, jobs)

def watch_round(scan: Scan, state: Watch.Watching, run: Dispatch, +settings: Settings, +meter: Meter, jobs: Nat) -> IO(Watcher):
  match scan:
    case Scan{files, _, _}:
      +round = Watch.step(state, found_of(files))
      +ready = targets_of(Watch.ready(round))
      do IO<Watcher>:
        next : Dispatch <- watch_batch(List.is_empty(&2, Target, ready), ready, run, settings, meter, jobs)
        return Watcher{Watch.next(round), next}

# A folder that cannot be read for a moment is looked at again next time.
def look_again(result: Host.Reply, watcher: Watcher, +patterns: List<&2, String>, +settings: Settings, +meter: Meter,
  jobs: Nat) -> IO(Watcher):
  match result watcher:
    case Host.Error{message} _:
      do IO<Watcher>:
        IO.print("🟡 Cannot read the folder: " ++ message)
        return watcher
    case Host.Output{content} Watcher{state, run}:
      do IO<Watcher>:
        scan : Scan <- pick_scan(read_records(Host.unpack(content), [], [], []), patterns)
        watch_round(scan, state, run, settings, meter, jobs)

def maybe_look(stop: Bool, watcher: Watcher, +path: String, +recursive: String, +patterns: List<&2, String>, +settings: Settings,
  +meter: Meter, jobs: Nat) -> IO(Watcher):
  match stop:
    case True{}:
      IO.pure(Watcher, watcher)
    case False{}:
      do IO<Watcher>:
        scanned : Host.Reply <- Host.scan(path, recursive)
        look_again(scanned, watcher, patterns, settings, meter, jobs)

def stop_asked(reply: Host.Reply) -> Bool:
  match reply:
    case Host.Output{text}:
      String.eq(text, "stop")
    case Host.Error{_}:
      True{}

# The fuel is about 250 years of looks two seconds apart.
def watch_loop(fuel: Nat, over: Bool, watcher: Watcher, +every: String, +path: String, +recursive: String,
  +patterns: List<&2, String>, +settings: Settings, +meter: Meter, +jobs: Nat) -> IO(Watcher):
  match fuel over:
    case _ True{}:
      IO.pure(Watcher, watcher)
    case 0n False{}:
      IO.pure(Watcher, watcher)
    case 1n+left False{}:
      do IO<Watcher>:
        reply : Host.Reply <- Host.watch_wait(every)
        +stop : Bool = stop_asked(reply)
        next : Watcher <- maybe_look(stop, watcher, path, recursive, patterns, settings, meter, jobs)
        watch_loop(left, stop, next, every, path, recursive, patterns, settings, meter, jobs)

def watch_end(watcher: Watcher, +meter: Meter) -> IO(Unit):
  match watcher:
    case Watcher{_, run}:
      do IO<Unit>:
        IO.print("Stopped watching.")
        wrap_up(run, meter)

def watch_folder(folder: Bool, +files: List<&2, Target>, +warnings: List<&2, String>, +every: String, +path: String,
  +recursive: String, +patterns: List<&2, String>, +settings: Settings, +meter: Meter, +jobs: Nat) -> IO(Unit):
  match folder:
    case False{}:
      IO.die(Unit, 1, "--watch needs a folder, and " ++ path ++ " is a file.")
    case True{}:
      do IO<Unit>:
        journal : Host.Reply <- Host.begin_run("")
        announce_journal(journal, False{})
        log_all(warnings, "🟡 Directory error: ")
        IO.print("⚪ Watching " ++ path ++ " for new files. Press Ctrl+C to stop.")
        last : Watcher <- watch_loop(Nat.mul(1000000n, 4000n), False{}, Watcher{Watch.start(found_of(files)),
            Dispatch{[], 0n, Cost.Ledger{0, 0}, 0n, Bool.not(List.is_empty(&2, String, warnings)), 0n, False{}}},
          every, path, recursive, patterns, settings, meter, jobs)
        watch_end(last, meter)

def watch_scan(scan: Scan, +every: String, +path: String, +recursive: String, +patterns: List<&2, String>,
  +settings: Settings, +meter: Meter, +jobs: Nat) -> IO(Unit):
  match scan:
    case Scan{files, dirs, warnings}:
      watch_folder(Bool.not(List.is_empty(&2, String, dirs)), files, warnings, every, path, recursive, patterns, settings,
        meter, jobs)

def watch_start(result: Host.Reply, +every: String, +path: String, +recursive: String, +patterns: List<&2, String>,
  +settings: Settings, +meter: Meter, +jobs: Nat) -> IO(Unit):
  match result:
    case Host.Error{message}:
      IO.die(Unit, 1, message)
    case Host.Output{content}:
      do IO<Unit>:
        scan : Scan <- pick_scan(read_records(Host.unpack(content), [], [], []), patterns)
        watch_scan(scan, every, path, recursive, patterns, settings, meter, jobs)

def watch_ms(+fields: List<&2, String>) -> String:
  Nat.show(Nat.mul(1000n, setting_number(Options.get(fields, "watch-every"), 2n, 3600n)))

def batch_window(+fields: List<&2, String>) -> String:
  Core.choose_match(String.eq(Options.get(fields, "batch"), "true"), Batch.window(Options.get(fields, "batch-window")), "")

def scan_or_watch(watch: Bool, +path: String, +fields: List<&2, String>, +settings: Settings, +meter: Meter, +recursive: String,
  +patterns: List<&2, String>, +jobs: Nat) -> IO(Unit):
  match watch:
    case True{}:
      do IO<Unit>:
        scanned : Host.Reply <- Host.scan(path, recursive)
        watch_start(scanned, watch_ms(fields), path, recursive, patterns, settings, meter, jobs)
    case False{}:
      do IO<Unit>:
        scanned : Host.Reply <- Host.scan(path, recursive)
        on_scan(scanned, settings, meter, patterns, jobs, batch_window(fields))

# Prices are checked in check_cost before the run starts, so here a bad one cannot occur.
def money(found: Maybe<&2, U32>, +fallback: U32) -> U32:
  match found:
    case Some{value}:
      value
    case None{}:
      fallback

def catalog_part(parts: List<&2, String>, +n: Nat) -> String:
  match parts:
    case Nil{}:
      ""
    case Con{part, rest}:
      match n:
        case 0n:
          part
        case 1n+left:
          catalog_part(rest, left)

def make_meter(+price: Cost.Price, +fields: List<&2, String>, frames: Nat, +custom: String, +shown: Bool) -> Meter:
  Meter{price, money(Cost.budget(Options.get(fields, "budget")), Cost.most()), U32.from_nat(frames),
    U32.from_nat(String.length(custom)), Cost.tokens(Core.or_default(Options.get(fields, "max-output"), "2048")), shown}

def catalog_prices(input: Maybe<&2, U32>, output: Maybe<&2, U32>, +source: String, +id: String, +fields: List<&2, String>, frames: Nat, +custom: String) -> IO(Meter):
  match input output:
    case Some{+low} Some{+high}:
      do IO<Meter>:
        IO.print("Prices: " ++ Cost.show(U32.mul(low, 1000)) ++ " in, " ++ Cost.show(U32.mul(high, 1000)) ++
          " out per million tokens (" ++ source ++ " on models.dev)")
        return make_meter(Cost.Price{low, high}, fields, frames, custom, True{})
    case _ _:
      IO.die(Meter, 1, "Cannot use the catalog's prices for " ++ id ++ ": they are above $1000 per million tokens.")

def catalog_meter(reply: Host.Reply, +id: String, +fields: List<&2, String>, frames: Nat, +custom: String) -> IO(Meter):
  match reply:
    case Host.Error{message}:
      IO.die(Meter, 1, "Cannot read prices for " ++ id ++ ": " ++ message)
    case Host.Output{text}:
      +parts = String.split(text, '\0')
      catalog_prices(Cost.price(catalog_part(parts, 1n)), Cost.price(catalog_part(parts, 2n)), catalog_part(parts, 0n),
        id, fields, frames, custom)

def local_provider(+provider: String) -> Bool:
  Core.one_of(["ollama", "lm-studio", "local"], provider)

# No price was given: a model on this computer costs nothing, and --budget needs a price for anything else.
def free_meter(free: Bool, +budgeted: Bool, +fields: List<&2, String>, frames: Nat, +custom: String) -> IO(Meter):
  match free budgeted:
    case False{} True{}:
      IO.die(Meter, 1, "--budget needs a price: add --price PROVIDER/MODEL from models.dev, or --price-in and --price-out.")
    case _ _:
      IO.pure(Meter, make_meter(Cost.Price{0, 0}, fields, frames, custom, False{}))

def catalog_or_free(none: Bool, +id: String, +provider: String, +fields: List<&2, String>, frames: Nat, +custom: String) -> IO(Meter):
  match none:
    case True{}:
      free_meter(local_provider(provider), Bool.not(String.is_empty(Options.get(fields, "budget"))), fields, frames, custom)
    case False{}:
      do IO<Meter>:
        reply : Host.Reply <- Host.price("", id)
        catalog_meter(reply, id, fields, frames, custom)

def price_meter(manual: Bool, +provider: String, +fields: List<&2, String>, frames: Nat, +custom: String) -> IO(Meter):
  match manual:
    case True{}:
      IO.pure(Meter, make_meter(Cost.Price{money(Cost.price(Options.get(fields, "price-in")), 0), money(Cost.price(Options.get(fields, "price-out")), 0)},
        fields, frames, custom, True{}))
    case False{}:
      catalog_or_free(String.is_empty(Options.get(fields, "price")), Options.get(fields, "price"), provider, fields, frames, custom)

def batch_check(bad: Bool) -> IO(Unit):
  match bad:
    case True{}:
      IO.die(Unit, 1, "--batch works with the openai, doubleword and openrouter providers, and with local servers that have a batch API.")
    case False{}:
      IO.pure(Unit, Unit{})

def run(path: String, +fields: List<&2, String>, +settings: Settings) -> IO(Unit):
  match settings:
    case Config{+provider, +base, _, +model, +frames, _, _, _, +recursive, +custom, +jobs, +patterns, +template, _, _, _, _, _}:
      do IO<Unit>:
        batch_check(String.eq(Options.get(fields, "batch"), "true") && String.is_empty(Batch.style(provider)))
        IO.print("Provider: " ++ provider ++ "  Model: " ++ model ++ "  Endpoint: " ++ base ++ "  Jobs: " ++ Nat.show(jobs))
        log_nonempty("Pattern: " ++ String.join(patterns, ", "), List.is_empty(&2, String, patterns))
        log_nonempty("Template: " ++ template, String.is_empty(template))
        meter : Meter <- price_meter(Bool.not(String.is_empty(Options.get(fields, "price-in"))), provider, fields, frames, custom)
        scan_or_watch(String.eq(Options.get(fields, "watch"), "true"), path, fields, settings, meter, recursive, patterns, jobs)

def on_model(model: String, path: String, +fields: List<&2, String>, provider: String) -> IO(Unit):
  match model:
    case SNil{}:
      IO.die(Unit, 1, "No suitable model found. Pick one with --model.")
    case SCon{head, tail}:
      run(path, fields, assemble(fields, provider, SCon{head, tail}))

def on_models(result: Host.Reply, path: String, fields: List<&2, String>, +provider: String) -> IO(Unit):
  match result:
    case Host.Error{message}:
      IO.die(Unit, 1, "Model discovery: " ++ message)
    case Host.Output{+models}:
      do IO<Unit>:
        IO.print("Available models: " ++ Providers.shown(Host.unpack(models)))
        on_model(Providers.choose(provider, Host.unpack(models)), path, fields, provider)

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
      IO.die(Unit, 1, "Supported providers are " ++ String.join(Providers.names(), ", ") ++ ".")

def env_text(found: Result<&1, &1, U32 & String, String>) -> String:
  match found:
    case Done{value}:
      String.trim(value)
    case Fail{_}:
      ""

# The values of the environment variables that may hold a provider's key.
def env_keys(names: List<&2, String>) -> IO(List<&2, String>):
  match names:
    case Nil{}:
      IO.pure(List<&2, String>, [])
    case Con{name, rest}:
      do IO<List<&2, String>>:
        found : Result<&1, &1, U32 & String, String> <- IO.get_env(name)
        others : List<&2, String> <- env_keys(rest)
        return env_text(found) <> others

def first_text(texts: List<&2, String>) -> String:
  match texts:
    case Nil{}:
      ""
    case Con{+text, rest}:
      Core.or_default(text, first_text(rest))

def keyed_fields(none: Bool, key: String, fields: List<&2, String>) -> List<&2, String>:
  match none:
    case True{}:
      fields
    case False{}:
      "defaultApiKey" <> key <> fields

def with_env_key(+key: String, fields: List<&2, String>) -> List<&2, String>:
  keyed_fields(String.is_empty(key), key, fields)

def with_key(saved: Bool, path: String, +fields: List<&2, String>, +provider: String) -> IO(Unit):
  match saved:
    case True{}:
      validate(Core.one_of(Providers.names(), provider), path, fields, provider)
    case False{}:
      do IO<Unit>:
        keys : List<&2, String> <- env_keys(String.split(Providers.key_names(provider), ' '))
        validate(Core.one_of(Providers.names(), provider), path, with_env_key(first_text(keys), fields), provider)

# A cloud provider's key comes from its environment variable, like OPENROUTER_API_KEY, when none is given or saved.
def select_provider(path: String, +fields: List<&2, String>, +provider: String) -> IO(Unit):
  with_key(Bool.not(String.is_empty(provider_setting(provider, fields, "defaultApiKey"))) || String.eq(provider, "local"),
    path, fields, provider)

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

def run_apply(id: String) -> IO(Unit):
  do IO<Unit>:
    journal : Host.Reply <- Host.begin_run("")
    announce_journal(journal, False{})
    result : Host.Reply <- Host.apply_plan(id, Plan.policy())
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

def error_if(bad: Bool, +message: String, later: Maybe<&2, String>) -> Maybe<&2, String>:
  match bad:
    case True{}:
      Some{message}
    case False{}:
      later

def bad_money(+text: String, found: Maybe<&2, U32>) -> Bool:
  match found:
    case Some{_}:
      False{}
    case None{}:
      Bool.not(String.is_empty(text))

def differ(a: Bool, b: Bool) -> Bool:
  match a b:
    case True{} False{}:
      True{}
    case False{} True{}:
      True{}
    case _ _:
      False{}

def bad_count(+text: String) -> Bool:
  Bool.not(String.is_empty(text)) && Bool.not(Cost.all_digits(text) && Cost.any_nonzero(text) && Nat.is_le(String.length(text), 6n))

# Prices, a budget or a length limit that cannot be read stop the run before it starts.
def check_cost(+run: List<&2, String>) -> IO(Unit):
  +price_in = Options.get(run, "price-in")
  +price_out = Options.get(run, "price-out")
  +budget = Options.get(run, "budget")
  die_with(error_if(bad_money(price_in, Cost.price(price_in)), "--price-in takes US dollars per million tokens, like 0.15",
    error_if(bad_money(price_out, Cost.price(price_out)), "--price-out takes US dollars per million tokens, like 0.60",
      error_if(differ(String.is_empty(price_in), String.is_empty(price_out)), "Give --price-in and --price-out together.",
        error_if(bad_money(budget, Cost.budget(budget)), "--budget takes US dollars, like 0.50, up to 4000",
          error_if(bad_count(Options.get(run, "max-output")), "--max-output takes a whole number of tokens, like 2048", None{}))))))

# --watch runs until stopped, so it cannot make a plan to apply later.
def check_watch(+run: List<&2, String>) -> IO(Unit):
  +watch = String.eq(Options.get(run, "watch"), "true")
  +batch = String.eq(Options.get(run, "batch"), "true")
  die_with(error_if(watch && String.eq(Options.get(run, "dry-run"), "true"), "--watch and --dry-run cannot be used together.",
    error_if(bad_count(Options.get(run, "watch-every")), "--watch-every takes whole seconds, like 2",
      error_if(watch && batch, "--watch and --batch cannot be used together.",
        error_if(batch && Bool.not(String.is_empty(Options.get(run, "budget"))),
          "--budget cannot be used with --batch: a batch is paid for as a whole once it is sent.", None{})))))

def check_subfolders(+run: List<&2, String>) -> IO(Unit):
  +field = Folder.field_key(Folder.read_mode(Options.get(run, "subfolders")))
  die_with(error_if(Bool.not(String.is_empty(field) || Template.is_key(field)),
    "--subfolders takes off, file-type, date or a field like company", None{}))

def start(args: Options.Parsed) -> IO(Unit):
  match args:
    case Options.Rollback{id}:
      run_rollback(id)
    case Options.Runs{}:
      list_runs()
    case Options.Apply{id}:
      run_apply(id)
    case Options.Help{}:
      IO.print(Options.help())
    case Options.Version{}:
      IO.print("ai-renamer 2.2.0")
    case Options.Invalid{message}:
      IO.die(Unit, 1, message)
    case Options.Args{path, settings, +run}:
      do IO<Unit>:
        check_regexes(Pattern.regexes(Options.get_all(run, "pattern")))
        check_template(Options.get(run, "template"), Options.get(run, "date-format"))
        check_cost(run)
        check_watch(run)
        check_subfolders(run)
        config : Host.Reply <- Prefs.load(settings)
        on_config(config, path, run)

def main() -> IO(Unit):
  do IO<Unit>:
    args : List<&2, String> <- Options.argv()
    start(Options.parse(args))
