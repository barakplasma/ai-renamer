import Base
import ./Core.bend as Core
import ./Cost.bend as Cost

# --batch: send every request at once through a provider's batch API, wait
# for the answers, then rename with them. Batches cost about half as much.

# OpenAI-style providers take an uploaded JSONL file; OpenRouter takes the
# requests inline. Ollama, LM Studio and Google have no batch API here.
def style(+provider: String) -> String:
  Core.choose_match(String.eq(provider, "openrouter"), "inline",
    Core.choose_match(String.eq(provider, "openai") || String.eq(provider, "doubleword") || String.eq(provider, "local"), "files", ""))

type State is Data:
  Waiting{}
  Finished{}
  Stopped{}

def choose_state(yes: Bool, value: State, fallback: State) -> State:
  match yes:
    case True{}:
      value
    case False{}:
      fallback

def state(+status: String) -> State:
  choose_state(String.eq(status, "completed"), Finished{},
    choose_state(String.eq(status, "failed") || String.eq(status, "expired") || String.eq(status, "cancelled") || String.eq(status, "cancelling"), Stopped{}, Waiting{}))

def window(+given: String) -> String:
  Core.choose_match(String.is_empty(given), "24h", given)

def first_wait() -> U32:
  5000

def longest_wait() -> U32:
  60000

def next_wait(+ms: U32) -> U32:
  +doubled = Cost.sat_add(ms, ms)
  Cost.choose_u32(U32.is_lt(doubled, longest_wait()), doubled, longest_wait())

def create_body(file_id: String, window: String) -> String:
  "{\"input_file_id\":\"" ++ file_id ++ "\",\"endpoint\":\"/v1/chat/completions\",\"completion_window\":\"" ++ window ++ "\"}"
