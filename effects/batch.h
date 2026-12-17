/* --batch: requests are collected first, sent as one batch, and their answers
   replayed when the files are renamed. A request is known by its body. */
typedef struct {
  size_t len; uint64_t fnv, djb; char *body; char *answer; size_t answer_len; bool answered;
} ARBatchItem;
static pthread_mutex_t ar_batch_mutex = PTHREAD_MUTEX_INITIALIZER;
static ARBatchItem *ar_batch_items;
static size_t ar_batch_count, ar_batch_cap, ar_batch_misses;

static void ar_batch_hash(const char *body, size_t len, uint64_t *fnv, uint64_t *djb) {
  uint64_t a = 1469598103934665603ULL, b = 5381;
  for (size_t i = 0; i < len; ++i) {
    a = (a ^ (unsigned char)body[i]) * 1099511628211ULL;
    b = b * 33 + (unsigned char)body[i];
  }
  *fnv = a; *djb = b;
}
/* The index of a body, or count when it was never collected. Hold the mutex. */
static size_t ar_batch_find(const char *body, size_t len, uint64_t fnv, uint64_t djb) {
  for (size_t i = 0; i < ar_batch_count; ++i) {
    ARBatchItem *it = &ar_batch_items[i];
    if (it->len == len && it->fnv == fnv && it->djb == djb && (!it->body || !memcmp(it->body, body, len))) return i;
  }
  return ar_batch_count;
}
static size_t ar_batch_add(const char *body) {
  size_t len = strlen(body);
  uint64_t fnv, djb;
  ar_batch_hash(body, len, &fnv, &djb);
  pthread_mutex_lock(&ar_batch_mutex);
  size_t i = ar_batch_find(body, len, fnv, djb);
  if (i == ar_batch_count) {
    if (ar_batch_count == ar_batch_cap) {
      ar_batch_cap = ar_batch_cap ? ar_batch_cap * 2 : 64;
      ar_batch_items = io_mem(realloc(ar_batch_items, ar_batch_cap * sizeof *ar_batch_items));
    }
    ar_batch_items[i] = (ARBatchItem){len, fnv, djb, io_mem(strdup(body)), NULL, 0, false};
    ++ar_batch_count;
  }
  pthread_mutex_unlock(&ar_batch_mutex);
  return i;
}

/* Called by the HTTP effect. True when the batch answered, or refused, the request. */
static bool ar_batch_http(ARWork *w, const char *url, const char *body) {
  if (ar_batch_mode == AR_BATCH_OFF || !*body) return false;
  size_t route = strlen(url), want = strlen("/chat/completions");
  if (route < want || strcmp(url + route - want, "/chat/completions")) return false;
  if (ar_batch_mode == AR_BATCH_COLLECT) {
    char answer[160];
    snprintf(answer, sizeof answer, "{\"choices\":[{\"message\":{\"content\":\"batch request %zu\"}}]}", ar_batch_add(body));
    ar_field(&w->out, "200");
    ar_text(&w->out, answer);
    return true;
  }
  size_t len = strlen(body);
  uint64_t fnv, djb;
  ar_batch_hash(body, len, &fnv, &djb);
  pthread_mutex_lock(&ar_batch_mutex);
  size_t i = ar_batch_find(body, len, fnv, djb);
  bool known = i < ar_batch_count;
  if (known && ar_batch_items[i].answered) ar_append(&w->out, ar_batch_items[i].answer, ar_batch_items[i].answer_len);
  else if (known) ar_message(w, "the batch did not answer this file");
  else ++ar_batch_misses;
  pthread_mutex_unlock(&ar_batch_mutex);
  return known;
}

/* A little JSON reading: enough to find keys and copy values. */
static const char *ar_json_ws(const char *p, const char *end) {
  while (p < end && (*p == ' ' || *p == '\t' || *p == '\n' || *p == '\r')) ++p;
  return p;
}
static const char *ar_json_skip(const char *p, const char *end) {
  p = ar_json_ws(p, end);
  if (p >= end) return NULL;
  if (*p == '"') {
    for (++p; p < end; ++p) {
      if (*p == '\\') ++p;
      else if (*p == '"') return p + 1;
    }
    return NULL;
  }
  if (*p == '{' || *p == '[') {
    int depth = 0;
    for (; p < end; ++p) {
      if (*p == '"') { p = ar_json_skip(p, end); if (!p) return NULL; --p; }
      else if (*p == '{' || *p == '[') ++depth;
      else if ((*p == '}' || *p == ']') && --depth == 0) return p + 1;
    }
    return NULL;
  }
  while (p < end && *p != ',' && *p != '}' && *p != ']' && *p != ' ' && *p != '\n' && *p != '\r' && *p != '\t') ++p;
  return p;
}
/* The value of key in the object at p, or NULL. *after is set past the value. */
static const char *ar_json_key(const char *p, const char *end, const char *key, const char **after) {
  p = ar_json_ws(p, end);
  if (p >= end || *p != '{') return NULL;
  size_t klen = strlen(key);
  for (++p;;) {
    p = ar_json_ws(p, end);
    if (p >= end || *p == '}' || *p != '"') return NULL;
    const char *name = p + 1, *name_end = ar_json_skip(p, end);
    if (!name_end) return NULL;
    p = ar_json_ws(name_end, end);
    if (p >= end || *p != ':') return NULL;
    const char *value = ar_json_ws(p + 1, end), *value_end = ar_json_skip(value, end);
    if (!value_end) return NULL;
    if ((size_t)(name_end - 1 - name) == klen && !memcmp(name, key, klen)) { *after = value_end; return value; }
    p = ar_json_ws(value_end, end);
    if (p < end && *p == ',') ++p;
  }
}
/* A short string value, unescaped only for plain text. */
static void ar_json_text(const char *value, const char *end, char *out, size_t size) {
  *out = 0;
  if (!value || value >= end || *value != '"' || !size) return;
  size_t n = 0;
  for (const char *p = value + 1; p < end && *p != '"' && n + 1 < size; ++p) {
    if (*p == '\\' && p + 1 < end) ++p;
    out[n++] = *p;
  }
  out[n] = 0;
}
/* One answer, OpenAI's output line and OpenRouter's result alike:
   {"custom_id": "r3", "response": {"status_code": 200, "body": {...}}, "error": null} */
static bool ar_batch_answer(const char *p, const char *end) {
  const char *after, *id = ar_json_key(p, end, "custom_id", &after);
  char name[64];
  ar_json_text(id, end, name, sizeof name);
  if (name[0] != 'r' || !isdigit((unsigned char)name[1])) return false;
  size_t index = strtoull(name + 1, NULL, 10);
  const char *response = ar_json_key(p, end, "response", &after), *response_end = after;
  const char *body = NULL, *body_end = NULL, *status = NULL;
  char code[16] = "500";
  ARBuffer answer = {0};
  if (response && *response == '{') {
    status = ar_json_key(response, response_end, "status_code", &after);
    if (status) snprintf(code, sizeof code, "%.*s", (int)(after - status < 15 ? after - status : 15), status);
    body = ar_json_key(response, response_end, "body", &body_end);
  }
  ar_field(&answer, code);
  if (body) ar_append(&answer, body, (size_t)(body_end - body));
  else {
    const char *error = ar_json_key(p, end, "error", &after);
    ar_text(&answer, "{\"error\":");
    if (error && *error == '{') ar_append(&answer, error, (size_t)(after - error));
    else ar_text(&answer, "\"no answer\"");
    ar_text(&answer, "}");
  }
  pthread_mutex_lock(&ar_batch_mutex);
  bool ok = index < ar_batch_count;
  if (ok) {
    free(ar_batch_items[index].answer);
    ar_batch_items[index].answer = answer.data;
    ar_batch_items[index].answer_len = answer.len;
    ar_batch_items[index].answered = true;
  } else free(answer.data);
  pthread_mutex_unlock(&ar_batch_mutex);
  return ok;
}

static size_t ar_batch_response(char *data, size_t size, size_t n, void *arg) {
  ARBuffer *out = arg;
  if (!size || n > ((256u << 20) - out->len)/size) return 0;
  ar_append(out, data, n*size);
  return n*size;
}
/* GET a large document, like a batch's output file, into out. */
static bool ar_batch_get(ARWork *w, const char *url, const char *key, ARBuffer *out, long *status) {
  if ((strncmp(url, "http://", 7) && strncmp(url, "https://", 8)) || strpbrk(key, "\r\n")) {
    ar_message(w, "invalid batch endpoint or API key"); return false;
  }
  pthread_once(&ar_curl_once, ar_curl_init);
  CURL *curl = ar_curl_init_status ? NULL : curl_easy_init();
  if (!curl) { ar_message(w, "cannot initialize HTTP"); return false; }
  struct curl_slist *headers = NULL;
  char *authorization = NULL;
  if (*key) {
    if (asprintf(&authorization, "Authorization: Bearer %s", key) < 0) abort();
    headers = curl_slist_append(headers, authorization);
  }
  ar_http_setup(curl, url, headers, out, 600L);
  curl_easy_setopt(curl, CURLOPT_WRITEFUNCTION, ar_batch_response);
  CURLcode error = curl_easy_perform(curl);
  curl_easy_getinfo(curl, CURLINFO_RESPONSE_CODE, status);
  if (error) ar_message(w, curl_easy_strerror(error));
  curl_easy_cleanup(curl);
  curl_slist_free_all(headers);
  free(authorization);
  return !error;
}

/* Every collected request, as JSONL for /v1/files or as OpenRouter's requests array. */
static void ar_batch_requests(ARBuffer *out, bool inline_list) {
  pthread_mutex_lock(&ar_batch_mutex);
  for (size_t i = 0; i < ar_batch_count; ++i) {
    char head[128];
    if (inline_list) snprintf(head, sizeof head, "%s{\"custom_id\":\"r%zu\",\"body\":", i ? "," : "", i);
    else snprintf(head, sizeof head, "{\"custom_id\":\"r%zu\",\"method\":\"POST\",\"url\":\"/v1/chat/completions\",\"body\":", i);
    ar_text(out, head);
    ar_text(out, ar_batch_items[i].body ? ar_batch_items[i].body : "{}");
    ar_text(out, inline_list ? "}" : "}\n");
  }
  pthread_mutex_unlock(&ar_batch_mutex);
}
static void ar_batch_free_bodies(void) {
  pthread_mutex_lock(&ar_batch_mutex);
  for (size_t i = 0; i < ar_batch_count; ++i) { free(ar_batch_items[i].body); ar_batch_items[i].body = NULL; }
  pthread_mutex_unlock(&ar_batch_mutex);
}

/* Sends the collected requests: as a file to /v1/files, or inline to OpenRouter's /v1/batches. */
static void ar_batch_send(ARWork *w, const char *url, const char *key, const char *model, bool inline_list) {
  if ((strncmp(url, "http://", 7) && strncmp(url, "https://", 8)) || strpbrk(key, "\r\n")) {
    ar_message(w, "invalid batch endpoint or API key"); return;
  }
  pthread_once(&ar_curl_once, ar_curl_init);
  CURL *curl = ar_curl_init_status ? NULL : curl_easy_init();
  if (!curl) { ar_message(w, "cannot initialize HTTP"); return; }
  ARBuffer requests = {0}, response = {0};
  curl_mime *form = NULL;
  struct curl_slist *headers = NULL;
  char *authorization = NULL;
  if (*key) {
    if (asprintf(&authorization, "Authorization: Bearer %s", key) < 0) abort();
    headers = curl_slist_append(headers, authorization);
  }
  if (inline_list && strpbrk(model, "\"\\\r\n")) { ar_message(w, "the model name cannot go in a batch"); goto done; }
  if (inline_list) {
    char *model_json = NULL;
    if (asprintf(&model_json, "{\"model\":\"%s\",\"endpoint\":\"/v1/chat/completions\",\"requests\":[", model) < 0) abort();
    ar_text(&requests, model_json);
    free(model_json);
    ar_batch_requests(&requests, true);
    ar_text(&requests, "]}");
    headers = curl_slist_append(headers, "Content-Type: application/json");
    ar_http_setup(curl, url, headers, &response, 600L);
    curl_easy_setopt(curl, CURLOPT_POSTFIELDS, requests.data);
    curl_easy_setopt(curl, CURLOPT_POSTFIELDSIZE_LARGE, (curl_off_t)requests.len);
  } else {
    ar_batch_requests(&requests, false);
    form = curl_mime_init(curl);
    curl_mimepart *part = form ? curl_mime_addpart(form) : NULL;
    if (!form || !ar_mime_field(form, "purpose", "batch") || !part || curl_mime_name(part, "file") ||
        curl_mime_filename(part, "ai-renamer-requests.jsonl") || curl_mime_type(part, "application/jsonl") ||
        curl_mime_data(part, requests.data ? requests.data : "", requests.len)) {
      ar_message(w, "cannot prepare the batch upload"); goto done;
    }
    ar_http_setup(curl, url, headers, &response, 600L);
    curl_easy_setopt(curl, CURLOPT_MIMEPOST, form);
  }
  ar_http_perform(w, curl, &response);
  if (!w->error) ar_batch_free_bodies();
done:
  curl_easy_cleanup(curl);
  curl_mime_free(form);
  curl_slist_free_all(headers);
  free(authorization); free(requests.data); free(response.data);
}

/* Reads answers: kind "jsonl" is an output file, kind "results" OpenRouter's batch.
   Replies with the HTTP status, the batch status (for "results"), and how many answers were read. */
static void ar_batch_fetch(ARWork *w, const char *url, const char *key, const char *kind) {
  ARBuffer body = {0};
  long status = 0;
  if (!ar_batch_get(w, url, key, &body, &status)) { free(body.data); return; }
  char code[16], count[32], state[64] = "";
  size_t read = 0;
  const char *p = body.data ? body.data : "", *end = p + body.len;
  if (status >= 200 && status < 300 && !strcmp(kind, "jsonl")) {
    while (p < end) {
      const char *line_end = memchr(p, '\n', (size_t)(end - p));
      if (!line_end) line_end = end;
      if (ar_batch_answer(p, line_end)) ++read;
      p = line_end + 1;
    }
  } else if (status >= 200 && status < 300) {
    const char *after, *value = ar_json_key(p, end, "status", &after);
    ar_json_text(value, end, state, sizeof state);
    const char *results = !strcmp(state, "completed") ? ar_json_key(p, end, "results", &after) : NULL;
    if (results && *results == '[') {
      const char *q = results + 1, *list_end = after;
      for (;;) {
        q = ar_json_ws(q, list_end);
        if (q >= list_end || *q != '{') break;
        const char *item_end = ar_json_skip(q, list_end);
        if (!item_end) break;
        if (ar_batch_answer(q, item_end)) ++read;
        q = ar_json_ws(item_end, list_end);
        if (q < list_end && *q == ',') ++q;
      }
    }
  }
  snprintf(code, sizeof code, "%ld", status);
  snprintf(count, sizeof count, "%zu", read);
  ar_field(&w->out, code);
  ar_field(&w->out, state);
  ar_field(&w->out, count);
  if (status < 200 || status >= 300) ar_append(&w->out, body.data ? body.data : "", body.len < 4096 ? body.len : 4096);
  free(body.data);
}

/* batch_native(op, url, key, extra):
   mode: url is off, collect or replay. count: how many requests were collected.
   misses: how many requests were sent directly because the batch never saw them.
   upload: send the requests to /v1/files. inline: send them to OpenRouter with extra as the model.
   fetch: read answers, extra is jsonl or results. */
static void ar_batch(void *task) {
  ARWork *w = task;
  const char *op = w->arg[0], *url = w->arg[1], *key = w->arg[2], *extra = w->arg[3];
  char number[32];
  if (!strcmp(op, "mode")) {
    ar_batch_mode = !strcmp(url, "collect") ? AR_BATCH_COLLECT : !strcmp(url, "replay") ? AR_BATCH_REPLAY : AR_BATCH_OFF;
  } else if (!strcmp(op, "count") || !strcmp(op, "misses")) {
    pthread_mutex_lock(&ar_batch_mutex);
    snprintf(number, sizeof number, "%zu", !strcmp(op, "count") ? ar_batch_count : ar_batch_misses);
    pthread_mutex_unlock(&ar_batch_mutex);
    ar_text(&w->out, number);
  } else if (!strcmp(op, "upload") || !strcmp(op, "inline")) {
    ar_batch_send(w, url, key, extra, !strcmp(op, "inline"));
  } else if (!strcmp(op, "fetch")) {
    ar_batch_fetch(w, url, key, extra);
  } else ar_message(w, "unknown batch operation");
}
