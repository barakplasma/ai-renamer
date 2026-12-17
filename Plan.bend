import Base
import ./Rollback.bend as Rollback

# --dry-run saves the names it would give; --apply renames the files to them
# later, without asking the model again. Applying looks at the file and at the
# planned name, each Missing, Matching (the same file, unchanged) or Different.
type Step is Data:
  ApplyMove{}
  AlreadyDone{}
  SourceChanged{}
  NameTaken{}

def decide(source: Rollback.PathState, planned: Rollback.PathState) -> Step:
  match source planned:
    case Rollback.Matching{} Rollback.Missing{}:
      ApplyMove{}
    case Rollback.Missing{} Rollback.Matching{}:
      AlreadyDone{}
    case Rollback.Matching{} _:
      NameTaken{}
    case _ _:
      SourceChanged{}

def code(step: Step) -> String:
  match step:
    case ApplyMove{}:
      "m"
    case AlreadyDone{}:
      "a"
    case SourceChanged{}:
      "c"
    case NameTaken{}:
      "t"

# Order shared with the filesystem adapter: missing, matching, different.
def row(+source: Rollback.PathState) -> String:
  code(decide(source, Rollback.Missing{})) ++ code(decide(source, Rollback.Matching{})) ++
    code(decide(source, Rollback.Different{}))

def policy() -> String:
  row(Rollback.Missing{}) ++ row(Rollback.Matching{}) ++ row(Rollback.Different{})

def renamed_prefix() -> String:
  "🟢 Renamed: "

def relabel_if(starts: Bool, +message: String) -> String:
  match starts:
    case True{}:
      "⚪ Would rename: " ++ String.drop(message, String.length(renamed_prefix()))
    case False{}:
      message

# In a dry run nothing is renamed, so a rename report says what would happen.
def relabel(dry: Bool, +message: String) -> String:
  match dry:
    case False{}:
      message
    case True{}:
      relabel_if(String.eq(String.take(message, String.length(renamed_prefix())), renamed_prefix()), message)
