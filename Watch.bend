import Base
import ./Core.bend as Core

# --watch keeps running and renames files that come into a folder. Each look
# at the folder gives every file's path, how it is shown and its stamp,
# device:inode:size:seconds:nanoseconds.
type Found is Data:
  Found{path: String, shown: String, stamp: String}

# A file is known by its device and inode, so renaming it keeps it known.
# A new file is pending, with the stamp it had at the last look, until two
# looks in a row see the same stamp.
type Pending is Data:
  Pending{path: String, stamp: String}

type Watching is Data:
  Watching{known: List<&2, String>, pending: List<&2, Pending>}

type Round is Data:
  Round{ready: List<&2, Found>, next: Watching}

type Action is Data:
  Unwatched{}
  Settling{}
  Settled{}

def part(parts: List<&2, String>, n: Nat) -> String:
  match parts n:
    case Con{head, _} 0n:
      head
    case Con{_, rest} 1n+left:
      part(rest, left)
    case _ _:
      ""

def key(+stamp: String) -> String:
  +parts = String.split(stamp, ':')
  part(parts, 0n) ++ ":" ++ part(parts, 1n)

def empty(+stamp: String) -> Bool:
  String.eq(part(String.split(stamp, ':'), 2n), "0")

def settled(empty: Bool, same: Bool) -> Action:
  match empty same:
    case False{} True{}:
      Settled{}
    case _ _:
      Settling{}

# previous is the stamp at the last look, or "" when there was none.
def judge(known: Bool, +previous: String, +stamp: String) -> Action:
  match known:
    case True{}:
      Unwatched{}
    case False{}:
      settled(empty(stamp), String.eq(previous, stamp))

def last_part(parts: List<&2, String>, +fallback: String) -> String:
  match parts:
    case Nil{}:
      fallback
    case Con{head, rest}:
      last_part(rest, head)

def file_name(+shown: String) -> String:
  last_part(String.split(shown, '/'), "")

def hidden(+shown: String) -> Bool:
  String.starts_with(file_name(shown), ".")

def ext_of(+parts: List<&2, String>) -> String:
  match parts:
    case Con{_, Con{_, _}}:
      last_part(parts, "")
    case _:
      ""

def extension(+shown: String) -> String:
  ext_of(String.split(file_name(shown), '.'))

def supported(kind: Core.FileKind) -> Bool:
  match kind:
    case Core.Unsupported{}:
      False{}
    case _:
      True{}

# Only files a run would rename are watched, so a download that ends in
# .crdownload or .part is new once it gets its real name.
def eligible(+shown: String) -> Bool:
  Bool.not(hidden(shown)) && supported(Core.classify(extension(shown)))

def member(keys: List<&2, String>, +value: String) -> Bool:
  Core.one_of(keys, value)

def previous(pending: List<&2, Pending>, +path: String) -> String:
  match pending:
    case Nil{}:
      ""
    case Con{Pending{seen, stamp}, rest}:
      Core.choose_match(String.eq(seen, path), stamp, previous(rest, path))

def remember(found: Found, known: List<&2, String>) -> List<&2, String>:
  match found:
    case Found{_, +shown, +stamp}:
      Core.choose_match(Bool.not(eligible(shown)) || empty(stamp), "", key(stamp)) <> known

# The first look: files already there are known and left alone. Empty ones,
# like a download that has just started, are renamed once their content comes.
def known_at_start(files: List<&2, Found>) -> List<&2, String>:
  match files:
    case Nil{}:
      []
    case Con{found, rest}:
      remember(found, known_at_start(rest))

def start(files: List<&2, Found>) -> Watching:
  Watching{known_at_start(files), []}

def act(action: Action, +found: Found, round: Round) -> Round:
  match action found round:
    case Unwatched{} _ _:
      round
    case Settling{} Found{path, _, stamp} Round{ready, Watching{known, pending}}:
      Round{ready, Watching{known, Pending{path, stamp} <> pending}}
    case Settled{} Found{path, shown, +stamp} Round{ready, Watching{known, pending}}:
      Round{Found{path, shown, stamp} <> ready, Watching{key(stamp) <> known, pending}}

def look_at(files: List<&2, Found>, +known: List<&2, String>, +pending: List<&2, Pending>) -> Round:
  match files:
    case Nil{}:
      Round{[], Watching{known, []}}
    case Con{Found{+path, +shown, +stamp}, rest}:
      +action = judge(Bool.not(eligible(shown)) || member(known, key(stamp)), previous(pending, path), stamp)
      act(action, Found{path, shown, stamp}, look_at(rest, known, pending))

# One more look: the files that are ready to rename, in the order found, and
# what to remember. A file that left the folder is forgotten.
def step(state: Watching, files: List<&2, Found>) -> Round:
  match state:
    case Watching{known, pending}:
      look_at(files, known, pending)

def paths(files: List<&2, Found>) -> List<&2, String>:
  match files:
    case Nil{}:
      []
    case Con{Found{path, _, _}, rest}:
      path <> paths(rest)

def ready(round: Round) -> List<&2, Found>:
  match round:
    case Round{files, _}:
      files

def ready_paths(round: Round) -> List<&2, String>:
  match round:
    case Round{ready, _}:
      paths(ready)

def next(round: Round) -> Watching:
  match round:
    case Round{_, state}:
      state
