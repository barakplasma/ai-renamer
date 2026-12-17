import Base

# --pattern: which files a run picks.
# A glob is matched without regard to letter case: * is any text but a
# slash, ** is any text, **/ is zero or more whole folders, ? is one letter
# but a slash, [abc] [a-z] [!abc] pick one letter, and {a,b} is either word.
# A glob with a slash is matched against the path inside the folder, one
# without against the filename. A pattern written /like this/i is a regular
# expression; the host matches it, so here it picks nothing.

type Token is Data:
  Lit{c: Char}
  One{}
  Star{}
  Deep{}
  Dirs{}
  Set{negate: Bool, pairs: String}

# A regular expression: the text between the slashes, and the letters after.
type Regex is Data:
  Regex{body: String, flags: String}

# Braces are expanded first, one alternative list at a time.
type Braces is Data:
  Outside{words: List<&2, String>}
  Inside{words: List<&2, String>, choices: List<&2, String>, word: String, raw: String}

def with_char(words: List<&2, String>, +c: Char) -> List<&2, String>:
  match words:
    case Nil{}:
      []
    case Con{word, rest}:
      SCon{c, word} <> with_char(rest, c)

def with_word(+word: String, choices: List<&2, String>) -> List<&2, String>:
  match choices:
    case Nil{}:
      []
    case Con{choice, rest}:
      (choice ++ word) <> with_word(word, rest)

def cross(words: List<&2, String>, +choices: List<&2, String>) -> List<&2, String>:
  match words:
    case Nil{}:
      []
    case Con{word, rest}:
      List.append(&2, String, with_word(word, choices), cross(rest, choices))

def brace_char(state: Braces, +c: Char, open: Bool, close: Bool, comma: Bool) -> Braces:
  match state open close comma:
    case Outside{words} True{} _ _:
      Inside{words, [], "", SCon{c, ""}}
    case Outside{words} _ _ _:
      Outside{with_char(words, c)}
    case Inside{words, choices, word, _} _ True{} _:
      Outside{cross(words, word <> choices)}
    case Inside{words, choices, word, raw} _ _ True{}:
      Inside{words, word <> choices, "", SCon{c, raw}}
    case Inside{words, choices, word, raw} _ _ _:
      Inside{words, choices, SCon{c, word}, SCon{c, raw}}

def brace_scan(text: String, state: Braces) -> Braces:
  match text:
    case SNil{}:
      state
    case SCon{+c, rest}:
      brace_scan(rest, brace_char(state, c, Char.is_eq(c, '{'), Char.is_eq(c, '}'), Char.is_eq(c, ',')))

def prepend_raw(+raw: String, words: List<&2, String>) -> List<&2, String>:
  match words:
    case Nil{}:
      []
    case Con{word, rest}:
      (raw ++ word) <> prepend_raw(raw, rest)

# Words are built backwards; an unclosed { is plain text.
def unreverse(words: List<&2, String>, acc: List<&2, String>) -> List<&2, String>:
  match words:
    case Nil{}:
      acc
    case Con{word, rest}:
      unreverse(rest, String.reverse(word) <> acc)

def brace_words(state: Braces) -> List<&2, String>:
  match state:
    case Outside{words}:
      unreverse(words, [])
    case Inside{words, _, _, raw}:
      unreverse(prepend_raw(raw, words), [])

def expand(pattern: String) -> List<&2, String>:
  brace_words(brace_scan(pattern, Outside{[""]}))

# A glob is read one letter at a time. Tokens and bracket pairs are built
# backwards; a pair is its last letter, then its first.
type Lexer is Data:
  Plain{tokens: List<&2, Token>, stars: Nat}
  Class{tokens: List<&2, Token>, negate: Bool, pairs: String, dash: Bool, first: Bool, raw: String}

def flush_more(more: Nat, tokens: List<&2, Token>) -> List<&2, Token>:
  match more:
    case 0n:
      Star{} <> tokens
    case 1n+_:
      Deep{} <> tokens

def flush(stars: Nat, tokens: List<&2, Token>) -> List<&2, Token>:
  match stars:
    case 0n:
      tokens
    case 1n+more:
      flush_more(more, tokens)

def plain_next(tokens: List<&2, Token>, c: Char, open: Bool, question: Bool) -> Lexer:
  match open question:
    case True{} _:
      Class{tokens, False{}, "", False{}, True{}, "["}
    case _ True{}:
      Plain{One{} <> tokens, 0n}
    case _ _:
      Plain{Lit{c} <> tokens, 0n}

def plain_other(dirs: Bool, stars: Nat, tokens: List<&2, Token>, c: Char, open: Bool, question: Bool) -> Lexer:
  match dirs:
    case True{}:
      Plain{Dirs{} <> tokens, 0n}
    case False{}:
      plain_next(flush(stars, tokens), c, open, question)

def plain_char(star: Bool, tokens: List<&2, Token>, +stars: Nat, c: Char, slash: Bool, open: Bool, question: Bool) -> Lexer:
  match star:
    case True{}:
      Plain{tokens, 1n+stars}
    case False{}:
      plain_other(Nat.is_ge(stars, 2n) && slash, stars, tokens, c, open, question)

def end_pairs(pairs: String, dash: Bool) -> String:
  match dash:
    case True{}:
      SCon{'-', SCon{'-', pairs}}
    case False{}:
      pairs

def add_pair(+c: Char, pairs: String) -> String:
  SCon{c, SCon{c, pairs}}

def widen(pairs: String, +c: Char) -> String:
  match pairs:
    case SCon{_, SCon{low, rest}}:
      SCon{c, SCon{low, rest}}
    case _:
      SCon{c, SCon{c, ""}}

def class_item(pending: Bool, start: Bool, tokens: List<&2, Token>, negate: Bool, pairs: String, +c: Char, raw: String) -> Lexer:
  match pending start:
    case True{} _:
      Class{tokens, negate, widen(pairs, c), False{}, False{}, SCon{c, raw}}
    case _ True{}:
      Class{tokens, negate, pairs, True{}, False{}, SCon{c, raw}}
    case _ _:
      Class{tokens, negate, add_pair(c, pairs), False{}, False{}, SCon{c, raw}}

def class_char(close: Bool, bang: Bool, first: Bool, tokens: List<&2, Token>, negate: Bool, +pairs: String, dash: Bool, +c: Char, is_dash: Bool, raw: String) -> Lexer:
  match close bang first:
    case _ True{} True{}:
      Class{tokens, True{}, pairs, False{}, False{}, SCon{c, raw}}
    case True{} _ False{}:
      Plain{Set{negate, end_pairs(pairs, dash)} <> tokens, 0n}
    case _ _ _:
      class_item(dash, is_dash && Bool.not(String.is_empty(pairs)), tokens, negate, pairs, c, raw)

def lex_char(state: Lexer, +c: Char) -> Lexer:
  match state:
    case Plain{tokens, stars}:
      plain_char(Char.is_eq(c, '*'), tokens, stars, c, Char.is_eq(c, '/'), Char.is_eq(c, '['), Char.is_eq(c, '?'))
    case Class{tokens, negate, pairs, dash, first, raw}:
      class_char(Char.is_eq(c, ']'), Char.is_eq(c, '!') || Char.is_eq(c, '^'), first, tokens, negate, pairs, dash, c,
        Char.is_eq(c, '-'), raw)

def lex(text: String, state: Lexer) -> Lexer:
  match text:
    case SNil{}:
      state
    case SCon{+c, rest}:
      lex(rest, lex_char(state, c))

def literals(raw: String, tokens: List<&2, Token>) -> List<&2, Token>:
  match raw:
    case SNil{}:
      tokens
    case SCon{c, rest}:
      literals(rest, Lit{c} <> tokens)

# An unclosed [ is a plain letter.
def finish(state: Lexer) -> List<&2, Token>:
  match state:
    case Plain{tokens, stars}:
      List.reverse(&2, Token, flush(stars, tokens))
    case Class{tokens, _, _, _, _, raw}:
      List.reverse(&2, Token, literals(String.reverse(raw), tokens))

def tokens(glob: String) -> List<&2, Token>:
  finish(lex(glob, Plain{[], 0n}))

# Matching runs the tokens as a set of states. Each state is what is left of
# the tokens, so two states are the same when they have the same length.
def close(state: List<&2, Token>) -> List<&2, List<&2, Token>>:
  match state:
    case Nil{}:
      [[]]
    case Con{Lit{c}, rest}:
      [Lit{c} <> rest]
    case Con{One{}, rest}:
      [One{} <> rest]
    case Con{Set{negate, pairs}, rest}:
      [Set{negate, pairs} <> rest]
    case Con{Star{}, +rest}:
      (Star{} <> rest) <> close(rest)
    case Con{Deep{}, +rest}:
      (Deep{} <> rest) <> close(rest)
    case Con{Dirs{}, +rest}:
      (Dirs{} <> rest) <> close(rest)

def in_pairs(pairs: String, +n: U32) -> Bool:
  match pairs:
    case SNil{}:
      False{}
    case SCon{high, SCon{low, rest}}:
      (U32.is_le(Char.to_u32(low), n) && U32.is_le(n, Char.to_u32(high))) || in_pairs(rest, n)
    case SCon{_, SNil{}}:
      False{}

def when(ok: Bool, states: List<&2, List<&2, Token>>) -> List<&2, List<&2, Token>>:
  match ok:
    case True{}:
      states
    case False{}:
      []

def step(state: List<&2, Token>, +c: Char, +slash: Bool) -> List<&2, List<&2, Token>>:
  match state:
    case Nil{}:
      []
    case Con{Lit{x}, rest}:
      when(Char.is_eq(x, c), close(rest))
    case Con{One{}, rest}:
      when(Bool.not(slash), close(rest))
    case Con{Set{negate, pairs}, rest}:
      when(Bool.not(slash) && Bool.xor(negate, in_pairs(pairs, Char.to_u32(c))), close(rest))
    case Con{Star{}, rest}:
      when(Bool.not(slash), close(Star{} <> rest))
    case Con{Deep{}, rest}:
      close(Deep{} <> rest)
    case Con{Dirs{}, +rest}:
      (Dirs{} <> rest) <> when(slash, close(rest))

def has_length(states: List<&2, List<&2, Token>>, +n: Nat) -> Bool:
  match states:
    case Nil{}:
      False{}
    case Con{state, rest}:
      Nat.is_eq(List.length(&2, Token, state), n) || has_length(rest, n)

def add_new(known: Bool, state: List<&2, Token>, states: List<&2, List<&2, Token>>) -> List<&2, List<&2, Token>>:
  match known:
    case True{}:
      states
    case False{}:
      state <> states

def union(new: List<&2, List<&2, Token>>, +states: List<&2, List<&2, Token>>) -> List<&2, List<&2, Token>>:
  match new:
    case Nil{}:
      states
    case Con{+state, rest}:
      union(rest, add_new(has_length(states, List.length(&2, Token, state)), state, states))

def advance(states: List<&2, List<&2, Token>>, +c: Char, acc: List<&2, List<&2, Token>>) -> List<&2, List<&2, Token>>:
  match states:
    case Nil{}:
      acc
    case Con{state, rest}:
      advance(rest, c, union(step(state, c, Char.is_eq(c, '/')), acc))

def accepts(states: List<&2, List<&2, Token>>) -> Bool:
  match states:
    case Nil{}:
      False{}
    case Con{Nil{}, _}:
      True{}
    case Con{Con{_, _}, rest}:
      accepts(rest)

def run(text: String, states: List<&2, List<&2, Token>>) -> Bool:
  match text:
    case SNil{}:
      accepts(states)
    case SCon{c, rest}:
      run(rest, advance(states, c, []))

def glob_words(words: List<&2, String>, +text: String) -> Bool:
  match words:
    case Nil{}:
      False{}
    case Con{word, rest}:
      run(text, union(close(tokens(word)), [])) || glob_words(rest, text)

# Whether a glob matches the whole text, ignoring letter case.
def glob(pattern: String, text: String) -> Bool:
  glob_words(expand(String.to_lower(pattern)), String.to_lower(text))

def is_flag(c: Char) -> Bool:
  Char.is_lower(c)

def all_flags(flags: String) -> Bool:
  match flags:
    case SNil{}:
      True{}
    case SCon{c, rest}:
      is_flag(c) && all_flags(rest)

def last_or_empty(parts: List<&2, String>) -> String:
  match parts:
    case Nil{}:
      ""
    case Con{part, Nil{}}:
      part
    case Con{_, rest}:
      last_or_empty(rest)

def init_parts(parts: List<&2, String>) -> List<&2, String>:
  match parts:
    case Nil{}:
      []
    case Con{_, Nil{}}:
      []
    case Con{part, rest}:
      part <> init_parts(rest)

def regex_parts(ok: Bool, body: String, flags: String) -> Maybe<&2, Regex>:
  match ok:
    case True{}:
      Some{Regex{body, flags}}
    case False{}:
      None{}

def regex_body(+parts: List<&2, String>) -> Maybe<&2, Regex>:
  +body = String.join(init_parts(parts), "/")
  +flags = last_or_empty(parts)
  regex_parts(Nat.is_ge(List.length(&2, String, parts), 2n) && Bool.not(String.is_empty(body)) && all_flags(flags), body, flags)

def regex_split(slash: Bool, rest: String) -> Maybe<&2, Regex>:
  match slash:
    case True{}:
      regex_body(String.split(rest, '/'))
    case False{}:
      None{}

def regex_text(text: String) -> Maybe<&2, Regex>:
  match text:
    case SCon{first, rest}:
      regex_split(Char.is_eq(first, '/'), rest)
    case SNil{}:
      None{}

# A pattern written /body/flags is a regular expression.
def regex(pattern: String) -> Maybe<&2, Regex>:
  regex_text(pattern)

def regex_cons(found: Maybe<&2, Regex>, rest: List<&2, Regex>) -> List<&2, Regex>:
  match found:
    case Some{pair}:
      pair <> rest
    case None{}:
      rest

def pick(yes: Bool, value: String, fallback: String) -> String:
  match yes:
    case True{}:
      value
    case False{}:
      fallback

def is_regex(found: Maybe<&2, Regex>) -> Bool:
  match found:
    case Some{_}:
      True{}
    case None{}:
      False{}

def without_dot_slash(+pattern: String) -> String:
  pick(String.starts_with(pattern, "./"), String.drop(pattern, 2n), pattern)

def name_of(+shown: String) -> String:
  last_or_empty(String.split(shown, '/'))

def glob_target(+pattern: String, +shown: String) -> Bool:
  glob(pattern, pick(String.contains(pattern, "/"), shown, name_of(shown)))

def glob_or_regex(regex: Bool, pattern: String, shown: String) -> Bool:
  match regex:
    case True{}:
      False{}
    case False{}:
      glob_target(without_dot_slash(pattern), shown)

# Whether one pattern picks a file, by its path inside the folder.
def one(+pattern: String, shown: String) -> Bool:
  glob_or_regex(is_regex(regex(pattern)), pattern, shown)

def any(patterns: List<&2, String>, +shown: String) -> Bool:
  match patterns:
    case Nil{}:
      False{}
    case Con{pattern, rest}:
      one(pattern, shown) || any(rest, shown)

# Whether the globs pick a file. Regular expressions are left to the host.
def matches(+patterns: List<&2, String>, shown: String) -> Bool:
  List.is_empty(&2, String, patterns) || any(patterns, shown)

def regexes(patterns: List<&2, String>) -> List<&2, Regex>:
  match patterns:
    case Nil{}:
      []
    case Con{pattern, rest}:
      regex_cons(regex(pattern), regexes(rest))
