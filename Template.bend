import Base
import ./Core.bend as Core

# --template: a name built from fields, like "{date}_{company}_{title}".
# The model fills in the fields it reads from the file; {original},
# {modified} and {today} come from the file and the clock, so a template of
# only those needs no model. Text between two fields belongs to the field
# after it: a field left empty takes the text in front of it along, or the
# text after it when it is the first one with a value. Brackets and signs
# right around a field, like "({original})" or "${amount}", go with it.

type Piece is Data:
  Gap{text: String}
  Slot{key: String}

# Text and key are kept backwards while reading.
type Reader is Data:
  Out{pieces: List<&2, Piece>, text: String}
  In{pieces: List<&2, Piece>, text: String, key: String}

type Value is Data:
  Value{key: String, text: String}

# A field with the gap of text before it and the signs that stick to it.
type Field is Data:
  Field{before: String, prefix: String, key: String, suffix: String}

type Built is Data:
  Built{fields: List<&2, Field>, tail: String}

type Layout is Data:
  Layout{head: String, fields: List<&2, Field>, tail: String}

def choose_nat(yes: Bool, value: Nat, fallback: Nat) -> Nat:
  match yes:
    case True{}:
      value
    case False{}:
      fallback

def choose_char(yes: Bool, value: Char, fallback: Char) -> Char:
  match yes:
    case True{}:
      value
    case False{}:
      fallback

def brace(+c: Char) -> U32:
  (Bool.to_u32(Char.is_eq(c, '{')) + 2 * Bool.to_u32(Char.is_eq(c, '}')) : U32)

def read_out(pieces: List<&2, Piece>, text: String, c: Char, code: U32) -> Reader:
  match code:
    case 1:
      In{pieces, text, ""}
    case _:
      Out{pieces, SCon{c, text}}

def read_in(pieces: List<&2, Piece>, text: String, key: String, c: Char, code: U32) -> Reader:
  match code:
    case 1:
      In{pieces, key ++ SCon{'{', text}, ""}
    case 2:
      Out{Slot{String.to_lower(String.trim(String.reverse(key)))} <> Gap{String.reverse(text)} <> pieces, ""}
    case _:
      In{pieces, text, SCon{c, key}}

def read_char(reader: Reader, +c: Char) -> Reader:
  match reader:
    case Out{pieces, text}:
      read_out(pieces, text, c, brace(c))
    case In{pieces, text, key}:
      read_in(pieces, text, key, c, brace(c))

def read(s: String, reader: Reader) -> Reader:
  match s:
    case SNil{}:
      reader
    case SCon{c, rest}:
      read(rest, read_char(reader, c))

# An unclosed brace is plain text.
def close(reader: Reader) -> List<&2, Piece>:
  match reader:
    case Out{pieces, text}:
      List.reverse(&2, Piece, Gap{String.reverse(text)} <> pieces)
    case In{pieces, text, key}:
      List.reverse(&2, Piece, Gap{String.reverse(key ++ SCon{'{', text})} <> pieces)

# Gaps and fields in turn, starting and ending with a gap.
def pieces(template: String) -> List<&2, Piece>:
  close(read(template, Out{[], ""}))

def keys_of(pieces: List<&2, Piece>) -> List<&2, String>:
  match pieces:
    case Nil{}:
      []
    case Con{Slot{key}, rest}:
      key <> keys_of(rest)
    case Con{Gap{_}, rest}:
      keys_of(rest)

# The fields of a template in order, without letter case.
def keys(template: String) -> List<&2, String>:
  keys_of(pieces(template))

def gaps_of(pieces: List<&2, Piece>) -> String:
  match pieces:
    case Nil{}:
      ""
    case Con{Slot{_}, rest}:
      gaps_of(rest)
    case Con{Gap{text}, rest}:
      text ++ gaps_of(rest)

def is_in(+c: Char, set: String) -> Bool:
  match set:
    case SNil{}:
      False{}
    case SCon{x, rest}:
      Char.is_eq(c, x) || is_in(c, rest)

def any_in(s: String, +set: String) -> Bool:
  match s:
    case SNil{}:
      False{}
    case SCon{c, rest}:
      is_in(c, set) || any_in(rest, set)

def all_in(s: String, +set: String) -> Bool:
  match s:
    case SNil{}:
      True{}
    case SCon{c, rest}:
      is_in(c, set) && all_in(rest, set)

def count_more(hit: Bool, more: Nat) -> Nat:
  match hit:
    case True{}:
      1n+more
    case False{}:
      0n

# How many characters at the start are in the set (inside) or not in it.
def lead_count(s: String, +set: String, +inside: Bool) -> Nat:
  match s:
    case SNil{}:
      0n
    case SCon{c, rest}:
      count_more(Bool.not(Bool.xor(is_in(c, set), inside)), lead_count(rest, set, inside))

def illegal(+c: Char) -> Bool:
  (Char.to_u32(c) < 32 : U32) || is_in(c, "/\\:*?\"<>|")

def any_illegal(s: String) -> Bool:
  match s:
    case SNil{}:
      False{}
    case SCon{c, rest}:
      illegal(c) || any_illegal(rest)

def has_wide(s: String) -> Bool:
  match s:
    case SNil{}:
      False{}
    case SCon{c, rest}:
      (Char.to_u32(c) >= 160 : U32) || has_wide(rest)

def keep_char(drop: Bool, c: Char, rest: String) -> String:
  match drop:
    case True{}:
      rest
    case False{}:
      SCon{c, rest}

def without_illegal(s: String) -> String:
  match s:
    case SNil{}:
      ""
    case SCon{+c, rest}:
      keep_char(illegal(c), c, without_illegal(rest))

def key_rest(s: String) -> Bool:
  match s:
    case SNil{}:
      True{}
    case SCon{+c, rest}:
      (Char.is_lower(c) || Char.is_digit(c) || Char.is_eq(c, '-')) && key_rest(rest)

# A field name: a lowercase letter, then lowercase letters, numbers and dashes.
def is_key(s: String) -> Bool:
  match s:
    case SNil{}:
      False{}
    case SCon{c, rest}:
      Char.is_lower(c) && key_rest(rest)

# {YYMMDD} or {DD.MM.YYYY} meant {date} in a date format.
def is_date_key(+key: String) -> Bool:
  all_in(key, "ymd._- ") && any_in(key, "ymd") && Nat.is_ge(String.length(key), 2n)

def wrong_key(date: Bool, valid: Bool, +key: String, later: Maybe<&2, String>) -> Maybe<&2, String>:
  match date valid:
    case True{} _:
      Some{"{" ++ String.to_upper(key) ++ "} is a date format, not a field. Use {date} with --date-format " ++ String.to_upper(key)}
    case False{} False{}:
      Some{"{" ++ key ++ "} is not a field name. Use lowercase letters, numbers and dashes, like {invoice-total}"}
    case False{} True{}:
      later

def first_wrong(keys: List<&2, String>) -> Maybe<&2, String>:
  match keys:
    case Nil{}:
      None{}
    case Con{+key, rest}:
      wrong_key(is_date_key(key), is_key(key), key, first_wrong(rest))

def checked(empty: Bool, bad: Bool, wrong: Maybe<&2, String>, +template: String) -> Maybe<&2, String>:
  match empty bad:
    case True{} _:
      Some{"The template \"" ++ template ++ "\" has no {fields}. Use a pattern like \"{date}_{title}\""}
    case False{} True{}:
      Some{"The template \"" ++ template ++ "\" has a character a filename can't have: / \\ : * ? \" < > |"}
    case False{} False{}:
      wrong

# Why a template cannot be used, or None when it can.
def check(+template: String) -> Maybe<&2, String>:
  +parsed = pieces(template)
  checked(List.is_empty(&2, String, keys_of(parsed)), any_illegal(gaps_of(parsed)), first_wrong(keys_of(parsed)), template)

# Date formats: YYYY, YY, MM and DD, with any other signs between them.
def token(+s: String) -> U32:
  (Bool.to_u32(String.starts_with(s, "YYYY")) +
    2 * Bool.to_u32(Bool.not(String.starts_with(s, "YYYY")) && String.starts_with(s, "YY")) +
    3 * Bool.to_u32(String.starts_with(s, "MM")) + 4 * Bool.to_u32(String.starts_with(s, "DD")) : U32)

def token_length(code: U32) -> Nat:
  match code:
    case 0:
      0n
    case 1:
      3n
    case _:
      1n

def token_text(code: U32, c: Char, +year: String, +month: String, +day: String) -> String:
  match code:
    case 0:
      SCon{c, ""}
    case 1:
      year
    case 2:
      String.drop(year, 2n)
    case 3:
      month
    case _:
      day

def format_go(s: String, skip: Nat, +year: String, +month: String, +day: String) -> String:
  match s skip:
    case SNil{} _:
      ""
    case SCon{_, rest} 1n+left:
      format_go(rest, left, year, month, day)
    case SCon{+c, +rest} 0n:
      +code = token(SCon{c, rest})
      token_text(code, c, year, month, day) ++ format_go(rest, token_length(code), year, month, day)

def format_with(+format: String, year: String, month: String, day: String) -> String:
  format_go(String.to_upper(format), 0n, year, month, day)

# A format with at least one of YYYY, YY, MM, DD and no other letters.
def date_format_ok(+format: String) -> Bool:
  +bare = format_with(format, "", "", "")
  Bool.not(any_illegal(format)) && Bool.not(any_in(String.to_lower(bare), "abcdefghijklmnopqrstuvwxyz")) &&
    Nat.is_lt(String.length(bare), String.length(format))

def is_date(s: String) -> Bool:
  match s:
    case SCon{a, SCon{b, SCon{c, SCon{d, SCon{e, SCon{f, SCon{g, SCon{h, SCon{i, SCon{j, _}}}}}}}}}}:
      Char.is_digit(a) && Char.is_digit(b) && Char.is_digit(c) && Char.is_digit(d) && Char.is_eq(e, '-') &&
        Char.is_digit(f) && Char.is_digit(g) && Char.is_eq(h, '-') && Char.is_digit(i) && Char.is_digit(j)
    case _:
      False{}

def date_in(ok: Bool, +text: String, format: String) -> String:
  match ok:
    case True{}:
      format_with(format, String.take(text, 4n), String.take(String.drop(text, 5n), 2n), String.take(String.drop(text, 8n), 2n))
    case False{}:
      ""

# A date written YYYY-MM-DD in the date format; anything else is left out.
def format_date(+text: String, format: String) -> String:
  date_in(is_date(text), text, format)

# 0 text, 1 written as it is (numbers), 2 date, 3 the original name.
def kind(+key: String) -> U32:
  (Bool.to_u32(Core.one_of(["number", "amount", "currency"], key)) +
    2 * Bool.to_u32(Core.one_of(["date", "taken", "modified", "today"], key)) +
    3 * Bool.to_u32(String.eq(key, "original")) : U32)

def joiner(+style: String) -> String:
  Core.choose_match(Core.one_of(["snakeCase", "constantCase", "pascalSnakeCase"], style), "_",
    Core.choose_match(String.eq(style, "dotCase"), ".",
      Core.choose_match(Core.one_of(["noCase", "capitalCase", "sentenceCase"], style), " ", "-")))

def keep_word(drop: Bool, word: String, rest: List<&2, String>) -> List<&2, String>:
  match drop:
    case True{}:
      rest
    case False{}:
      word <> rest

def nonempty(xs: List<&2, String>) -> List<&2, String>:
  match xs:
    case Nil{}:
      []
    case Con{+x, rest}:
      keep_word(String.is_empty(x), x, nonempty(rest))

def raw_value(+text: String, +style: String) -> String:
  String.join(nonempty(String.split(text, ' ')), joiner(style))

# A date stays a date and a value without letters, like 18.58, stays whole.
def text_value(date: Bool, words: Bool, +text: String, +style: String, limit: Nat, format: String) -> String:
  match date words:
    case True{} _:
      format_date(text, format)
    case False{} True{}:
      Core.filename(text, style, limit)
    case False{} False{}:
      raw_value(text, style)

def format_clean(kind: U32, +key: String, +clean: String, +style: String, +chars: Nat, +format: String) -> String:
  match kind:
    case 1:
      raw_value(clean, style)
    case 2:
      format_date(clean, format)
    case 3:
      clean
    case _:
      text_value(is_date(clean), any_in(String.to_lower(clean), "abcdefghijklmnopqrstuvwxyz") || has_wide(clean), clean, style,
        choose_nat(String.eq(key, "title"), chars, 255n), format)

def format_value(kind: U32, +key: String, text: String, +style: String, +chars: Nat, +format: String) -> String:
  format_clean(kind, key, String.trim(without_illegal(text)), style, chars, format)

def lookup(values: List<&2, Value>, +key: String) -> String:
  match values:
    case Nil{}:
      ""
    case Con{Value{name, text}, rest}:
      Core.choose_match(String.eq(name, key), text, lookup(rest, key))

# The day a photo was taken, else the day the file changed.
def day_of(+values: List<&2, Value>) -> String:
  Core.or_default(lookup(values, "taken"), lookup(values, "modified"))

def fallback_of(dated: Bool, +values: List<&2, Value>) -> String:
  match dated:
    case True{}:
      day_of(values)
    case False{}:
      ""

# {date} without a date the model could read, and {taken} for a file that is not a photo, use day_of.
def value_of(+values: List<&2, Value>, +key: String) -> String:
  Core.or_default(lookup(values, key), fallback_of(String.eq(key, "date") || String.eq(key, "taken"), values))

def format_all(keys: List<&2, String>, +values: List<&2, Value>, +style: String, +chars: Nat, +format: String) -> List<&2, String>:
  match keys:
    case Nil{}:
      []
    case Con{+key, rest}:
      format_value(kind(key), key, value_of(values, key), style, chars, format) <> format_all(rest, values, style, chars, format)

def opening() -> String:
  "([{$#€£¥"

def closing() -> String:
  ")]}%"

def cons_field(field: Field, built: Built) -> Built:
  match built:
    case Built{fields, tail}:
      Built{field <> fields, tail}

def fields_from(pieces: List<&2, Piece>, +before: String, +prefix: String) -> Built:
  match pieces:
    case Con{Slot{key}, Con{Gap{+gap}, more}}:
      +close = lead_count(gap, closing(), True{})
      +back = String.reverse(String.drop(gap, close))
      +open = lead_count(back, opening(), True{})
      cons_field(Field{before, prefix, key, String.take(gap, close)},
        fields_from(more, String.reverse(String.drop(back, open)), String.reverse(String.take(back, open))))
    case _:
      Built{[], before ++ prefix}

def with_head(head: String, built: Built) -> Layout:
  match built:
    case Built{fields, tail}:
      Layout{head, fields, tail}

def layout_from(pieces: List<&2, Piece>) -> Layout:
  match pieces:
    case Con{Gap{gap}, more}:
      +back = String.reverse(gap)
      +open = lead_count(back, opening(), True{})
      +head = String.reverse(String.drop(back, open))
      with_head(head, fields_from(more, head, String.reverse(String.take(back, open))))
    case _:
      Layout{"", [], ""}

# A value that has its sign already, like "$18.58" after "$", gets no second one.
def add_signs(+prefix: String, +part: String, +suffix: String) -> String:
  Core.choose_match(Bool.not(any_in(prefix, "([{")) && String.starts_with(part, prefix), "", prefix) ++ part ++
    Core.choose_match(Bool.not(any_in(suffix, ")]}")) && String.ends_with(part, suffix), "", suffix)

def join_part(empty: Bool, kept: Bool, before: String, prefix: String, part: String, suffix: String, rest: String) -> String:
  match empty:
    case True{}:
      rest
    case False{}:
      Core.choose_match(kept, before, "") ++ add_signs(prefix, part, suffix) ++ rest

def join_fields(fields: List<&2, Field>, parts: List<&2, String>, +kept: Bool) -> String:
  match fields parts:
    case Con{Field{before, prefix, _, suffix}, more} Con{+part, rest}:
      +empty = String.is_empty(part)
      join_part(empty, kept, before, prefix, part, suffix, join_fields(more, rest, kept || Bool.not(empty)))
    case _ _:
      ""

def render(layout: Layout, parts: List<&2, String>) -> String:
  match layout:
    case Layout{head, fields, tail}:
      head ++ join_fields(fields, parts, False{}) ++ tail

def all_empty(parts: List<&2, String>) -> Bool:
  match parts:
    case Nil{}:
      True{}
    case Con{part, rest}:
      String.is_empty(part) && all_empty(rest)

def trim_start(+s: String) -> String:
  String.drop(s, lead_count(s, " ._-", True{}))

def tidy(empty: Bool, text: String) -> String:
  match empty:
    case True{}:
      ""
    case False{}:
      String.take(String.reverse(trim_start(String.reverse(trim_start(text)))), 250n)

# The name a template gives, without the extension; empty when no field has a value.
def name(+template: String, +values: List<&2, Value>, +style: String, +chars: Nat, +format: String) -> String:
  +parsed = pieces(template)
  +parts = format_all(keys_of(parsed), values, style, chars, format)
  tidy(all_empty(parts), render(layout_from(parsed), parts))

# Reading the model's answer.

# Reasoning models put their thinking first; it can hold braces too.
def after_last(s: String, +marker: String, found: String) -> String:
  match s:
    case SNil{}:
      found
    case SCon{+c, +rest}:
      after_last(rest, marker,
        Core.choose_match(String.starts_with(SCon{c, rest}, marker), String.drop(rest, Nat.sub(String.length(marker), 1n)), found))

def answer_text(+answer: String) -> String:
  String.trim(after_last(answer, "</think>", answer))

# The JSON object in an answer, from its first { to its last }.
def json_slice(+answer: String) -> String:
  +text = answer_text(answer)
  +rest = String.drop(text, lead_count(text, "{", False{}))
  +back = String.reverse(rest)
  String.reverse(String.drop(back, lead_count(back, "}", False{})))

# Without quotes, stars, a comma at the end or a "null" for no value.
def clean_value(text: String) -> String:
  +t = String.trim(text)
  +back = String.reverse(String.drop(t, lead_count(t, "\"'`* ", True{})))
  +value = String.trim(String.reverse(String.drop(back, lead_count(back, "\"'`*,; ", True{}))))
  Core.choose_match(Core.one_of(["null", "nil", "none", "n/a", "na", "undefined", "unknown", "not found", "not available", "-", "--", "?", "..."],
    String.to_lower(value)), "", value)

def letters_only(s: String) -> String:
  match s:
    case SNil{}:
      ""
    case SCon{+c, rest}:
      keep_char(Bool.not(Char.is_lower(c) || Char.is_digit(c)), c, letters_only(rest))

# "invoice_total", "Invoice Total" and "invoice-total" are the same key.
def same_key(+a: String, +b: String) -> Bool:
  String.eq(letters_only(String.to_lower(a)), letters_only(String.to_lower(b)))

def matching_key(keys: List<&2, String>, +name: String) -> String:
  match keys:
    case Nil{}:
      ""
    case Con{+key, rest}:
      Core.choose_match(same_key(key, name), key, matching_key(rest, name))

def pair_if(skip: Bool, key: String, value: String) -> List<&2, Value>:
  match skip:
    case True{}:
      []
    case False{}:
      [Value{key, value}]

def pair(+key: String, value: String, no_value: Bool) -> List<&2, Value>:
  pair_if(no_value || String.is_empty(key), key, value)

def line_value(+keys: List<&2, String>, +line: String) -> List<&2, Value>:
  +n = lead_count(line, ":=", False{})
  +rest = String.drop(line, n)
  pair(matching_key(keys, String.take(line, n)), clean_value(String.drop(rest, 1n)), String.is_empty(rest))

def line_values(lines: List<&2, String>, +keys: List<&2, String>) -> List<&2, Value>:
  match lines:
    case Nil{}:
      []
    case Con{line, rest}:
      List.append(&2, Value, line_value(keys, line), line_values(rest, keys))

def first_line(lines: List<&2, String>) -> String:
  match lines:
    case Nil{}:
      ""
    case Con{+line, rest}:
      Core.choose_match(String.is_empty(String.trim(line)), first_line(rest), line)

def or_title(found: List<&2, Value>, +lines: List<&2, String>) -> List<&2, Value>:
  match found:
    case Nil{}:
      [Value{"title", clean_value(first_line(lines))}]
    case Con{head, tail}:
      Con{head, tail}

# Fields from "key: value" lines, or the first line as the title.
def answer_values(+answer: String, +keys: List<&2, String>) -> List<&2, Value>:
  +lines = String.lines(answer_text(answer))
  or_title(line_values(lines, keys), lines)

def file_keys() -> List<&2, String>:
  ["original", "taken", "modified", "today"]

# The fields the model fills in: each once, without the file's own.
def model_keys(keys: List<&2, String>, +seen: List<&2, String>) -> List<&2, String>:
  match keys:
    case Nil{}:
      []
    case Con{+key, rest}:
      keep_word(Core.one_of(seen, key) || Core.one_of(file_keys(), key), key, model_keys(rest, key <> seen))

def spaced(s: String) -> String:
  match s:
    case SNil{}:
      ""
    case SCon{+c, rest}:
      SCon{choose_char(Char.is_eq(c, '-'), ' ', c), spaced(rest)}

def describe(+key: String) -> String:
  Core.choose_match(String.eq(key, "title"), "a short description of what the file is",
  Core.choose_match(String.eq(key, "date"), "the main date in the file, like the invoice, letter or photo date",
  Core.choose_match(String.eq(key, "company"), "the company or organization that issued or sent it",
  Core.choose_match(String.eq(key, "person"), "the main person it is for or about, like a client, patient or author",
  Core.choose_match(String.eq(key, "amount"), "the total amount as a number, like 1250.00",
  Core.choose_match(String.eq(key, "currency"), "the currency code of the total amount, like USD or EUR",
  Core.choose_match(String.eq(key, "number"), "the document number, like an invoice, order or case number",
  Core.choose_match(String.eq(key, "type"), "the kind of document or file, like Invoice, Receipt, Contract or Photo",
    "the " ++ spaced(key)))))))))

def field_lines(keys: List<&2, String>) -> String:
  match keys:
    case Nil{}:
      ""
    case Con{+key, rest}:
      "- " ++ key ++ ": " ++ describe(key) ++ "\n" ++ field_lines(rest)

def example(keys: List<&2, String>) -> List<&2, String>:
  match keys:
    case Nil{}:
      []
    case Con{key, rest}:
      ("\"" ++ key ++ "\": \"...\"") <> example(rest)

# The prompt for the fields the model fills in.
def prompt(+keys: List<&2, String>, language: String, chars: Nat) -> String:
  "Read the file and fill in these fields:\n" ++ field_lines(keys) ++ "\nWrite the text in " ++ language ++ "\n" ++
    Core.choose_match(Core.one_of(keys, "title"), "Keep the title short, under " ++ Nat.show(chars) ++ " characters\n", "") ++
    "Write dates as YYYY-MM-DD\nUse null for a field the file does not show, do not guess\n\n" ++
    "Respond with a JSON object only, no extra text, like: {" ++ String.join(example(keys), ", ") ++ "}"

# The filename without its folder and extension; a leading dot is part of the name.
def stem(+shown: String) -> String:
  +back = String.reverse(shown)
  +leaf = String.reverse(String.take(back, lead_count(back, "/", False{})))
  +leaf_back = String.reverse(leaf)
  +dot = lead_count(leaf_back, ".", False{})
  Core.choose_match(Nat.is_lt(1n+dot, String.length(leaf)), String.take(leaf, Nat.sub(String.length(leaf), 1n+dot)), leaf)
