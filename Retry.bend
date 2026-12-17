import Base
import ./Core.bend as Core

# When the name the model gives is taken by another file, the model is asked
# for a different one, up to three asks in all; after that a number is added,
# like beach-sunset2.jpg. A file the model gives its own name again keeps it.
type Check is Data:
  Fresh{}
  Kept{}
  Clash{}

type Next is Data:
  RenameNow{}
  AskAgain{}

def choose_check(yes: Bool, value: Check, fallback: Check) -> Check:
  match yes:
    case True{}:
      value
    case False{}:
      fallback

# The answer of the name check: "taken", "same" or "free".
def read_check(+text: String) -> Check:
  choose_check(String.eq(text, "taken"), Clash{}, choose_check(String.eq(text, "same"), Kept{}, Fresh{}))

def ask_more(more: Bool) -> Next:
  match more:
    case True{}:
      AskAgain{}
    case False{}:
      RenameNow{}

# asked is how many answers came already, most how many there may be.
def next(check: Check, asked: Nat, most: Nat) -> Next:
  match check:
    case Clash{}:
      ask_more(Nat.is_lt(asked, most))
    case _:
      RenameNow{}

# With --budget each file is held to the cost of one request, so it is asked once.
def asks(budgeted: Bool) -> Nat:
  match budgeted:
    case True{}:
      1n
    case False{}:
      3n

def quoted(names: List<&2, String>) -> List<&2, String>:
  match names:
    case Nil{}:
      []
    case Con{name, rest}:
      ("\"" ++ name ++ "\"") <> quoted(rest)

def taken_line(names: List<&2, String>) -> String:
  match names:
    case Nil{}:
      ""
    case Con{_, _}:
      "\n\nThese names are taken, I want a different name than: " ++ String.join(quoted(names), ", ")

def or_zero(found: Maybe<&2, Nat>) -> Nat:
  match found:
    case Some{value}:
      value
    case None{}:
      0n

def count(+text: String) -> Nat:
  or_zero(Nat.read(text))

def sum_parts(+a: List<&2, String>, +b: List<&2, String>) -> String:
  match a b:
    case Con{+in_a, Con{+out_a, Nil{}}} Con{+in_b, Con{+out_b, Nil{}}}:
      Nat.show(Nat.add(count(in_a), count(in_b))) ++ " " ++ Nat.show(Nat.add(count(out_a), count(out_b)))
    case _ _:
      "?"

# Token usage over several asks: "" before the first, "?" once any ask's
# usage is unknown, so the file counts as its whole reservation.
def add_usage(+before: String, +more: String) -> String:
  Core.choose_match(String.is_empty(before), more,
    Core.choose_match(String.eq(before, "?") || String.eq(more, "?"), "?", sum_parts(String.split(before, ' '), String.split(more, ' '))))
