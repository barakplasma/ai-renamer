import Base
import ./Core.bend as Core

# Money is whole micro-dollars in a U32, so a budget can be up to $4,000.
# Prices are milli-dollars per million tokens: 0.075 $/M is 75.
# Every rounding goes up and every overflow saturates, so a cost is never
# shown or counted below the real one.

type Price is Data:
  Price{input: U32, output: U32}

type Ledger is Data:
  Ledger{spent: U32, reserved: U32}

type Admit is Data:
  Go{ledger: Ledger}
  Hold{}
  Drop{}

def most() -> U32:
  4294967295

def choose_u32(yes: Bool, value: U32, fallback: U32) -> U32:
  match yes:
    case True{}:
      value
    case False{}:
      fallback

def sat_add(+a: U32, +b: U32) -> U32:
  +sum = U32.add(a, b)
  choose_u32(U32.is_lt(sum, a), most(), sum)

def sat_mul(+a: U32, +b: U32) -> U32:
  +product = U32.mul(a, b)
  choose_u32(U32.is_zero(a) || U32.is_eq(U32.div(product, a), b), product, most())

def sat_sub(+a: U32, +b: U32) -> U32:
  choose_u32(U32.is_lt(a, b), 0, U32.sub(a, b))

def ceil_div(+a: U32, +b: U32) -> U32:
  U32.add(U32.div(a, b), choose_u32(U32.is_zero(U32.mod(a, b)), 0, 1))

# Micro-dollars for some tokens at a price per million tokens.
def cost(+tokens: U32, +price: U32) -> U32:
  sat_add(sat_mul(U32.div(tokens, 1000), price), ceil_div(U32.mul(U32.mod(tokens, 1000), price), 1000))

def request_cost(price: Price, +tokens_in: U32, +tokens_out: U32) -> U32:
  match price:
    case Price{input, output}:
      sat_add(cost(tokens_in, input), cost(tokens_out, output))

def all_digits(s: String) -> Bool:
  match s:
    case SNil{}:
      True{}
    case SCon{c, rest}:
      Char.is_digit(c) && all_digits(rest)

def any_nonzero(s: String) -> Bool:
  match s:
    case SNil{}:
      False{}
    case SCon{c, rest}:
      Bool.not(Char.is_eq(c, '0')) || any_nonzero(rest)

def digits_value(s: String, +acc: U32) -> U32:
  match s:
    case SNil{}:
      acc
    case SCon{c, rest}:
      digits_value(rest, U32.add(U32.mul(acc, 10), U32.sub(Char.to_u32(c), 48)))

def pad(s: String, n: Nat) -> String:
  match s n:
    case _ 0n:
      ""
    case SNil{} 1n+k:
      SCon{'0', pad("", k)}
    case SCon{c, rest} 1n+k:
      SCon{c, pad(rest, k)}

def round_up(yes: Bool) -> U32:
  choose_u32(yes, 1, 0)

def decimal_fits(ok: Bool, +whole: U32, +frac: String, +scale: Nat, up: Bool) -> Maybe<&2, U32>:
  match ok:
    case False{}:
      None{}
    case True{}:
      Some{U32.add(U32.add(U32.mul(whole, U32.pow(10, scale)), digits_value(pad(frac, scale), 0)),
        round_up(up && any_nonzero(String.drop(frac, scale))))}

def decimal_check(ok: Bool, +whole: String, +frac: String, +scale: Nat, up: Bool, +max: U32) -> Maybe<&2, U32>:
  match ok:
    case False{}:
      None{}
    case True{}:
      +value = digits_value(whole, 0)
      decimal_fits(U32.is_le(value, max), value, frac, scale, up)

def decimal_value(+whole: String, +frac: String, +scale: Nat, up: Bool, +max: U32) -> Maybe<&2, U32>:
  decimal_check(Nat.is_le(String.length(whole), 7n) && all_digits(whole) && all_digits(frac) &&
    Bool.not(String.is_empty(whole) && String.is_empty(frac)), whole, frac, scale, up, max)

def decimal_parts(parts: List<&2, String>, +scale: Nat, up: Bool, +max: U32) -> Maybe<&2, U32>:
  match parts:
    case Con{whole, Nil{}}:
      decimal_value(whole, "", scale, up, max)
    case Con{whole, Con{frac, Nil{}}}:
      decimal_value(whole, frac, scale, up, max)
    case _:
      None{}

# A decimal with `scale` places kept, the rest rounded up or dropped.
def decimal(text: String, +scale: Nat, up: Bool, +max: U32) -> Maybe<&2, U32>:
  decimal_parts(String.split(String.trim(text), '.'), scale, up, max)

# US dollars per million tokens, at most $1,000, kept as milli-dollars.
def price(text: String) -> Maybe<&2, U32>:
  decimal(text, 3n, True{}, 1000)

# US dollars, at most $4,000, kept as micro-dollars.
def budget(text: String) -> Maybe<&2, U32>:
  decimal(text, 6n, False{}, 4000)

def pad_left(s: String, n: Nat) -> String:
  String.reverse(pad(String.reverse(s), n))

# "$0.1830": four decimals, rounded up to the next hundredth of a cent.
def show(+micro: U32) -> String:
  +units = ceil_div(micro, 100)
  "$" ++ U32.show(U32.div(units, 10000)) ++ "." ++ pad_left(U32.show(U32.mod(units, 10000)), 4n)

# Tokens a file brings to a request. With `high`, an upper bound:
# a byte-level tokenizer makes at most one token per byte of text, and an
# image or video frame is held at 1,600 tokens. Without it, a typical count.
def file_tokens(kind: Core.FileKind, +size: U32, +frames: U32, +high: Bool) -> U32:
  match kind:
    case Core.Image{}:
      choose_u32(high, 1600, 800)
    case Core.Video{}:
      sat_mul(frames, choose_u32(high, 1600, 800))
    case _:
      choose_u32(high, size, ceil_div(size, 4))

# The prompt and instructions around the file.
def prompt_tokens(+extra: U32, high: Bool) -> U32:
  choose_u32(high, sat_add(1500, extra), sat_add(300, ceil_div(extra, 4)))

# The most one request can cost, held back while it runs.
def reservation(price: Price, kind: Core.FileKind, +size: U32, +frames: U32, +extra: U32, +max_output: U32) -> U32:
  request_cost(price, sat_add(file_tokens(kind, size, frames, True{}), prompt_tokens(extra, True{})), max_output)

# What one request typically costs.
def typical(price: Price, kind: Core.FileKind, +size: U32, +frames: U32, +extra: U32) -> U32:
  request_cost(price, sat_add(file_tokens(kind, size, frames, False{}), prompt_tokens(extra, False{})), 60)

def admit_if(fits: Bool, waiting: Bool, spent: U32, reserved: U32, r: U32) -> Admit:
  match fits waiting:
    case True{} _:
      Go{Ledger{spent, sat_add(reserved, r)}}
    case False{} True{}:
      Hold{}
    case False{} False{}:
      Drop{}

# Send a file when its reservation fits next to what is spent and held.
# When it doesn't, wait for running requests to settle, and skip it once
# nothing is running.
def admit(ledger: Ledger, +r: U32, +budget: U32) -> Admit:
  match ledger:
    case Ledger{+spent, +reserved}:
      admit_if(U32.is_le(sat_add(sat_add(spent, reserved), r), budget), Bool.not(U32.is_zero(reserved)), spent, reserved, r)

# A request ended: its reservation is released and its real cost spent.
def settle(ledger: Ledger, +r: U32, +actual: U32) -> Ledger:
  match ledger:
    case Ledger{spent, reserved}:
      Ledger{sat_add(spent, actual), sat_sub(reserved, r)}

def spent(ledger: Ledger) -> U32:
  match ledger:
    case Ledger{value, _}:
      value

# A whole number of tokens from a provider's usage, held at the largest
# amount when it is too long to count.
def tokens(+text: String) -> U32:
  choose_u32(Nat.is_le(String.length(text), 9n), digits_value(text, 0), most())

def usage_cost(parts: List<&2, String>, price: Price, +held: U32) -> U32:
  match parts:
    case Con{+tokens_in, Con{+tokens_out, Nil{}}}:
      choose_u32(all_digits(tokens_in) && all_digits(tokens_out), request_cost(price, tokens(tokens_in), tokens(tokens_out)), held)
    case _:
      held

# The real cost of a finished request from its usage: "" when no request
# was made, "in out" token counts when the provider reported them, and
# anything else (no usage reported) costs the whole reservation.
def actual(+usage: String, price: Price, +held: U32) -> U32:
  choose_u32(String.is_empty(usage), 0, usage_cost(String.split(usage, ' '), price, held))
