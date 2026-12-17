import Base

type Reply is Data:
  Output{text: String}
  Error{message: String}

def decode(result: Result<&1, &1, U32 & String, String>) -> Reply:
  match result:
    case Done{text}:
      Output{text}
    case Fail{(_, message)}:
      Error{message}

def load_config_native(lock: String) -> IO(Result<&1, &1, U32 & String, String>):
  import "./effects/native.c"
  import "./effects/unsupported.js"

def load_config(lock: String) -> IO(Reply):
  do IO<Reply>:
    result : Result<&1, &1, U32 & String, String> <- load_config_native(lock)
    return decode(result)

def save_config_native(json: String) -> IO(Result<&1, &1, U32 & String, String>):
  import "./effects/native.c"
  import "./effects/unsupported.js"

def save_config(json: String) -> IO(Reply):
  do IO<Reply>:
    result : Result<&1, &1, U32 & String, String> <- save_config_native(json)
    return decode(result)

def scan_native(path: String, recursive: String) -> IO(Result<&1, &1, U32 & String, String>):
  import "./effects/native.c"
  import "./effects/unsupported.js"

def scan(path: String, recursive: String) -> IO(Reply):
  do IO<Reply>:
    result : Result<&1, &1, U32 & String, String> <- scan_native(path, recursive)
    return decode(result)

# mode "plan" starts a dry run: renames are saved to a plan, not made.
def begin_run_native(mode: String) -> IO(Result<&1, &1, U32 & String, String>):
  import "./effects/native.c"
  import "./effects/unsupported.js"

def begin_run(mode: String) -> IO(Reply):
  do IO<Reply>:
    result : Result<&1, &1, U32 & String, String> <- begin_run_native(mode)
    return decode(result)

def apply_plan_native(id: String, policy: String) -> IO(Result<&1, &1, U32 & String, String>):
  import "./effects/native.c"
  import "./effects/unsupported.js"

def apply_plan(id: String, policy: String) -> IO(Reply):
  do IO<Reply>:
    result : Result<&1, &1, U32 & String, String> <- apply_plan_native(id, policy)
    return decode(result)

def rename_file_native(path: String, name: String, shown: String, stamp: String) -> IO(Result<&1, &1, U32 & String, String>):
  import "./effects/native.c"
  import "./effects/unsupported.js"

def rename_file(path: String, name: String, shown: String, stamp: String) -> IO(Reply):
  do IO<Reply>:
    result : Result<&1, &1, U32 & String, String> <- rename_file_native(path, name, shown, stamp)
    return decode(result)

def rollback_native(id: String, policy: String) -> IO(Result<&1, &1, U32 & String, String>):
  import "./effects/native.c"
  import "./effects/unsupported.js"

def rollback(id: String, policy: String) -> IO(Reply):
  do IO<Reply>:
    result : Result<&1, &1, U32 & String, String> <- rollback_native(id, policy)
    return decode(result)

def runs_native() -> IO(Result<&1, &1, U32 & String, String>):
  import "./effects/native.c"
  import "./effects/unsupported.js"

def runs() -> IO(Reply):
  do IO<Reply>:
    result : Result<&1, &1, U32 & String, String> <- runs_native()
    return decode(result)

def http_native(url: String, key: String, body: String) -> IO(Result<&1, &1, U32 & String, String>):
  import "./effects/native.c"
  import "./effects/unsupported.js"

def http(url: String, key: String, body: String) -> IO(Reply):
  do IO<Reply>:
    result : Result<&1, &1, U32 & String, String> <- http_native(url, key, body)
    return decode(result)

def batch_native(op: String, url: String, key: String, extra: String) -> IO(Result<&1, &1, U32 & String, String>):
  import "./effects/native.c"
  import "./effects/unsupported.js"

# --batch: collect requests, send them, read the answers, then replay them. See effects/batch.h.
def batch(op: String, url: String, key: String, extra: String) -> IO(Reply):
  do IO<Reply>:
    result : Result<&1, &1, U32 & String, String> <- batch_native(op, url, key, extra)
    return decode(result)

def photo_fields(reply: Reply) -> List<&2, String>:
  match reply:
    case Output{text}:
      String.split(text, '\0')
    case Error{_}:
      []

def material_native(kind: String, frames: String, path: String, duration: String) -> IO(Result<&1, &1, U32 & String, String>):
  import "./effects/native.c"
  import "./effects/unsupported.js"

def material(kind: String, frames: String, path: String, duration: String) -> IO(Reply):
  do IO<Reply>:
    result : Result<&1, &1, U32 & String, String> <- material_native(kind, frames, path, duration)
    return decode(result)

def photo_info_native(path: String) -> IO(Result<&1, &1, U32 & String, String>):
  import "./effects/native.c"
  import "./effects/unsupported.js"

# A photo's EXIF fields as Photo.details reads them; none when it cannot be read.
def photo_info(path: String) -> IO(List<&2, String>):
  do IO<List<&2, String>>:
    result : Result<&1, &1, U32 & String, String> <- photo_info_native(path)
    return photo_fields(decode(result))

def unpack(s: String) -> List<&2, String>:
  String.split(s, '\0')


def docling_native(url: String, key: String, path: String) -> IO(Result<&1, &1, U32 & String, String>):
  import "./effects/native.c"
  import "./effects/unsupported.js"

def docling(url: String, key: String, path: String) -> IO(Reply):
  do IO<Reply>:
    result : Result<&1, &1, U32 & String, String> <- docling_native(url, key, path)
    return decode(result)

def regex_native(body: String, flags: String, shown: String) -> IO(Result<&1, &1, U32 & String, String>):
  import "./effects/native.c"
  import "./effects/unsupported.js"

# Whether a --pattern regular expression matches a path or its filename: "1" or "0".
def regex(body: String, flags: String, shown: String) -> IO(Reply):
  do IO<Reply>:
    result : Result<&1, &1, U32 & String, String> <- regex_native(body, flags, shown)
    return decode(result)

def name_check_native(path: String, stem: String) -> IO(Result<&1, &1, U32 & String, String>):
  import "./effects/native.c"
  import "./effects/unsupported.js"

# Whether the name a stem would give the file is "taken", "same" or "free".
def name_check(path: String, stem: String) -> IO(Reply):
  do IO<Reply>:
    result : Result<&1, &1, U32 & String, String> <- name_check_native(path, stem)
    return decode(result)

def watch_wait_native(ms: String) -> IO(Result<&1, &1, U32 & String, String>):
  import "./effects/native.c"
  import "./effects/unsupported.js"

# Waits up to ms milliseconds between looks at a watched folder. The answer is
# "stop" once Ctrl+C or SIGTERM came, else "".
def watch_wait(ms: String) -> IO(Reply):
  do IO<Reply>:
    result : Result<&1, &1, U32 & String, String> <- watch_wait_native(ms)
    return decode(result)

def date_native(seconds: String) -> IO(Result<&1, &1, U32 & String, String>):
  import "./effects/native.c"
  import "./effects/unsupported.js"

# A time in seconds since 1970, or "" for now, as YYYY-MM-DD in local time.
def date(seconds: String) -> IO(Reply):
  do IO<Reply>:
    result : Result<&1, &1, U32 & String, String> <- date_native(seconds)
    return decode(result)

def price_native(url: String, id: String) -> IO(Result<&1, &1, U32 & String, String>):
  import "./effects/native.c"
  import "./effects/unsupported.js"

# Reads one model's input and output price, in dollars per million tokens, from a models.dev style catalog.
# The answer is provider, input and output separated by NUL.
def price(url: String, id: String) -> IO(Reply):
  do IO<Reply>:
    result : Result<&1, &1, U32 & String, String> <- price_native(url, id)
    return decode(result)
