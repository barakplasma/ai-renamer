import Base
import ./Core.bend as Core
import ./Template.bend as Template

# --subfolders: the folder a renamed file goes into. It is made next to the
# file, so a file already in its folder stays there on the next run.
type Mode is Data:
  Off{}
  ByType{}
  ByDate{}
  ByField{key: String}

def choose_mode(yes: Bool, value: Mode, fallback: Mode) -> Mode:
  match yes:
    case True{}:
      value
    case False{}:
      fallback

def read_mode(+text: String) -> Mode:
  choose_mode(String.is_empty(text) || String.eq(text, "off"), Off{},
    choose_mode(String.eq(text, "file-type"), ByType{},
      choose_mode(String.eq(text, "date"), ByDate{}, ByField{text})))

# The field the model is asked for with --subfolders FIELD, else "".
def field_key(mode: Mode) -> String:
  match mode:
    case ByField{key}:
      key
    case _:
      ""

def type_name(kind: Core.FileKind) -> String:
  match kind:
    case Core.Image{}:
      "Images"
    case Core.Video{}:
      "Videos"
    case Core.PDF{}:
      "Documents"
    case Core.TextFile{}:
      "Text"
    case Core.Unsupported{}:
      ""

# The kind a file is read as; documents Docling reads count as documents.
def choose_kind(yes: Bool, value: Core.FileKind, fallback: Core.FileKind) -> Core.FileKind:
  match yes:
    case True{}:
      value
    case False{}:
      fallback

def kind_named(+name: String) -> Core.FileKind:
  choose_kind(String.eq(name, "image"), Core.Image{},
    choose_kind(String.eq(name, "video"), Core.Video{},
      choose_kind(String.eq(name, "text"), Core.TextFile{}, Core.PDF{})))

def date_of(ok: Bool, +date: String) -> String:
  match ok:
    case True{}:
      String.take(date, 4n) ++ "/" ++ String.take(String.drop(date, 5n), 2n)
    case False{}:
      ""

# A date written YYYY-MM-DD as a year folder and a month folder.
def date_name(+date: String) -> String:
  date_of(Template.is_date(date), date)

def dash_if(slash: Bool, c: Char) -> Char:
  match slash:
    case True{}:
      '-'
    case False{}:
      c

def unslash_char(+c: Char) -> Char:
  dash_if(Char.is_eq(c, '/'), c)

def unslash(s: String) -> String:
  match s:
    case SNil{}:
      ""
    case SCon{head, tail}:
      SCon{unslash_char(head), unslash(tail)}

# One folder in the --case style; path case keeps it one folder.
def folder_name(+text: String, +style: String) -> String:
  unslash(Core.filename(text, style, 60n))

def folder(mode: Mode, kind: Core.FileKind, +date: String, +field: String, +style: String) -> String:
  match mode:
    case Off{}:
      ""
    case ByType{}:
      folder_name(type_name(kind), style)
    case ByDate{}:
      date_name(date)
    case ByField{_}:
      folder_name(field, style)

def drop_first(xs: List<&2, String>) -> List<&2, String>:
  match xs:
    case Nil{}:
      []
    case Con{_, rest}:
      rest

# The folder a shown path sits in, "" at the top.
def dir_of(+shown: String) -> String:
  String.join(List.reverse(&2, String, drop_first(List.reverse(&2, String, String.split(shown, '/')))), "/")

def already_in(+folder: String, +dir: String) -> Bool:
  String.eq(dir, folder) || String.ends_with(dir, "/" ++ folder)

def place_if(skip: Bool, +folder: String) -> String:
  match skip:
    case True{}:
      ""
    case False{}:
      folder ++ "/"

# What goes before the new name: the folder and a slash, or nothing when
# there is no folder or the file is in it already.
def place(+folder: String, +shown: String) -> String:
  place_if(String.is_empty(folder) || already_in(folder, dir_of(shown)), folder)
