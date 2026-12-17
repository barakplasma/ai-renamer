import Base
import ./Core.bend as Core

# The providers ai-renamer knows. Every one but Ollama speaks the OpenAI API.
def names() -> List<&2, String>:
  ["ollama", "lm-studio", "openai", "openrouter", "google", "doubleword", "local"]

def url(+provider: String) -> String:
  Core.choose_match(String.eq(provider, "ollama"), "http://127.0.0.1:11434",
    Core.choose_match(String.eq(provider, "lm-studio"), "http://127.0.0.1:1234",
      Core.choose_match(String.eq(provider, "local"), "http://127.0.0.1:8080",
        Core.choose_match(String.eq(provider, "openrouter"), "https://openrouter.ai/api",
          Core.choose_match(String.eq(provider, "google"), "https://generativelanguage.googleapis.com/v1beta/openai",
            Core.choose_match(String.eq(provider, "doubleword"), "https://api.doubleword.ai/v1", "https://api.openai.com"))))))

# The environment variables that hold a provider's key, in the order they are tried.
def key_names(+provider: String) -> String:
  Core.choose_match(String.eq(provider, "openai"), "OPENAI_API_KEY",
    Core.choose_match(String.eq(provider, "openrouter"), "OPENROUTER_API_KEY",
      Core.choose_match(String.eq(provider, "google"), "GEMINI_API_KEY GOOGLE_API_KEY",
        Core.choose_match(String.eq(provider, "doubleword"), "DOUBLEWORD_API_KEY", ""))))

def trim_slashes(path: String) -> String:
  match path:
    case SCon{'/', rest}:
      trim_slashes(rest)
    case _:
      path

def until_slash(text: String) -> String:
  match text:
    case SCon{'/', _}:
      ""
    case SCon{c, rest}:
      SCon{c, until_slash(rest)}
    case SNil{}:
      ""

def is_digit(c: Char) -> Bool:
  Char.is_digit(c)

def is_word(+c: Char) -> Bool:
  Char.is_digit(c) || Char.is_lower(c)

def all_word(text: String) -> Bool:
  match text:
    case SNil{}:
      True{}
    case SCon{c, rest}:
      is_word(c) && all_word(rest)

# A path part like v1 or v1beta.
def version_part(part: String) -> Bool:
  match part:
    case SCon{'v', SCon{d, rest}}:
      is_digit(d) && all_word(rest)
    case _:
      False{}

def without_openai(+base: String) -> String:
  Core.choose_match(String.ends_with(base, "/openai"), String.take(base, Nat.sub(String.length(base), 7n)), base)

def versioned(base: String) -> Bool:
  version_part(String.reverse(until_slash(String.reverse(without_openai(base)))))

# The address of an API route like /v1/chat/completions. A base that already ends
# in a version, like https://api.doubleword.ai/v1 or Google's /v1beta/openai, keeps it.
def endpoint(base: String, +route: String) -> String:
  +trimmed = String.reverse(trim_slashes(String.reverse(base)))
  trimmed ++ Core.choose_match(versioned(trimmed) && String.starts_with(route, "/v1/"), String.drop(route, 3n), route)

# Google lists its models as models/gemini-...
def model_id(+id: String) -> String:
  Core.choose_match(String.starts_with(id, "models/"), String.drop(id, 7n), id)

def version_chars(text: String) -> Bool:
  match text:
    case SNil{}:
      True{}
    case SCon{'.', rest}:
      version_chars(rest)
    case SCon{c, rest}:
      Char.is_digit(c) && version_chars(rest)

def starts_with_digit(text: String) -> Bool:
  match text:
    case SCon{c, _}:
      is_digit(c)
    case SNil{}:
      False{}

def version_if(ok: Bool, version: String) -> String:
  match ok:
    case True{}:
      version
    case False{}:
      ""

def version_in(+middle: String) -> String:
  version_if(starts_with_digit(middle) && version_chars(middle), middle)

# The version in prefix ++ version ++ "-flash", like 2.5, or "" for any other id.
def flash_version(+prefix: String, +id: String) -> String:
  +matches = String.starts_with(id, prefix) && String.ends_with(id, "-flash")
  +rest = String.drop(id, String.length(prefix))
  version_if(matches && Nat.is_le(Nat.add(String.length(prefix), 6n), String.length(id)),
    version_in(String.take(rest, Nat.sub(String.length(rest), 6n))))

def nat_or_zero(read: Maybe<&2, Nat>) -> Nat:
  match read:
    case Some{n}:
      n
    case None{}:
      0n

def number(part: String) -> Nat:
  nat_or_zero(Nat.read(part))

def numbers(parts: List<&2, String>) -> List<&2, Nat>:
  match parts:
    case Nil{}:
      []
    case Con{part, rest}:
      number(part) <> numbers(rest)

# Whether one version, as numbers, is after another: 3.10 is after 3.9.
def greater(a: List<&2, Nat>, b: List<&2, Nat>) -> Bool:
  match a b:
    case Nil{} _:
      False{}
    case Con{_, _} Nil{}:
      True{}
    case Con{+x, xs} Con{+y, ys}:
      Bool.not(Nat.is_le(x, y)) || (Nat.is_le(x, y) && Nat.is_le(y, x) && greater(xs, ys))

def newer(+version: String, +best: String) -> Bool:
  Bool.not(String.is_empty(version)) &&
    (String.is_empty(best) || greater(numbers(String.split(version, '.')), numbers(String.split(best, '.'))))

def newest_version(+prefix: String, models: List<&2, String>, +best: String) -> String:
  match models:
    case Nil{}:
      best
    case Con{id, rest}:
      +version = flash_version(prefix, model_id(id))
      newest_version(prefix, rest, Core.choose_match(newer(version, best), version, best))

def newest_flash(+prefix: String, models: List<&2, String>) -> String:
  +version = newest_version(prefix, models, "")
  Core.choose_match(String.is_empty(version), "", prefix ++ version ++ "-flash")

def flash_prefix(+provider: String) -> String:
  Core.choose_match(String.eq(provider, "openrouter"), "google/gemini-",
    Core.choose_match(String.eq(provider, "google"), "gemini-", ""))

def choose_from(plain: Bool, +prefix: String, models: List<&2, String>) -> String:
  match plain:
    case True{}:
      Core.choose_model(models)
    case False{}:
      newest_flash(prefix, models)

# The model to use when --model is not given.
def choose(+provider: String, models: List<&2, String>) -> String:
  +prefix = flash_prefix(provider)
  choose_from(String.is_empty(prefix), prefix, models)

# The first few models a provider has, for a message.
def shown(+models: List<&2, String>) -> String:
  +count = List.length(&2, String, models)
  String.join(List.take(&2, String, models, 10n), ", ") ++
    Core.choose_match(Nat.is_le(count, 10n), "", ", and " ++ Nat.show(Nat.sub(count, 10n)) ++ " more")
