/* --price: one model's prices from a models.dev style catalog (api.json). */
#include <stdlib.h>

static size_t ar_catalog(char *data, size_t size, size_t n, void *arg) {
  ARBuffer *out = arg;
  if (!size || n > ((32u << 20) - out->len)/size) return 0;
  ar_append(out, data, n*size);
  return n*size;
}

typedef struct { const char *p, *end; } ARJson;
static void aj_ws(ARJson *j) {
  while (j->p < j->end && (*j->p == ' ' || *j->p == '\n' || *j->p == '\r' || *j->p == '\t')) j->p++;
}
static int aj_string(ARJson *j, const char **s, size_t *n) {
  aj_ws(j);
  if (j->p >= j->end || *j->p != '"') return 0;
  const char *start = ++j->p;
  while (j->p < j->end && *j->p != '"') j->p += *j->p == '\\' ? 2 : 1;
  if (j->p >= j->end) return 0;
  *s = start; *n = (size_t)(j->p - start);
  j->p++;
  return 1;
}
static int aj_colon(ARJson *j) {
  aj_ws(j);
  if (j->p >= j->end || *j->p != ':') return 0;
  j->p++;
  aj_ws(j);
  return 1;
}
/* After one member or item: 1 when another follows, 0 at the end or on bad input. */
static int aj_next(ARJson *j, char close, int *ok) {
  aj_ws(j);
  if (j->p < j->end && *j->p == ',') { j->p++; return 1; }
  *ok = j->p < j->end && *j->p == close;
  if (*ok) j->p++;
  return 0;
}
static int aj_skip(ARJson *j, int depth) {
  aj_ws(j);
  if (j->p >= j->end || depth > 64) return 0;
  char c = *j->p;
  if (c == '"') { const char *s; size_t n; return aj_string(j, &s, &n); }
  if (c == '{' || c == '[') {
    char close = c == '{' ? '}' : ']';
    j->p++;
    aj_ws(j);
    if (j->p < j->end && *j->p == close) { j->p++; return 1; }
    int ok = 0;
    do {
      if (c == '{') { const char *s; size_t n; if (!aj_string(j, &s, &n) || !aj_colon(j)) return 0; }
      if (!aj_skip(j, depth + 1)) return 0;
    } while (aj_next(j, close, &ok));
    return ok;
  }
  const char *start = j->p;
  while (j->p < j->end && !strchr(",}] \n\r\t", *j->p)) j->p++;
  return j->p > start;
}
/* Moves j to the value of key inside the object at j. */
static int aj_member(ARJson *j, const char *key, size_t length) {
  aj_ws(j);
  if (j->p >= j->end || *j->p != '{') return 0;
  j->p++;
  aj_ws(j);
  if (j->p < j->end && *j->p == '}') return 0;
  int ok = 0;
  do {
    const char *s; size_t n;
    if (!aj_string(j, &s, &n) || !aj_colon(j)) return 0;
    if (n == length && !memcmp(s, key, n)) return 1;
    if (!aj_skip(j, 1)) return 0;
  } while (aj_next(j, '}', &ok));
  return 0;
}
static int aj_path(ARJson j, ARJson *out, const char *a, size_t an, const char *b, size_t bn) {
  if (!aj_member(&j, a, an) || !aj_member(&j, "models", 6) || !aj_member(&j, b, bn)) return 0;
  *out = j;
  return 1;
}
static int aj_number(ARJson j, const char *key, double *value) {
  if (!aj_member(&j, key, strlen(key))) return 0;
  char *end = NULL;
  *value = strtod(j.p, &end);
  return end != j.p && *value >= 0 && *value < 1e6;
}
static void ar_price_of(ARWork *w, ARJson model, const char *provider, size_t length) {
  double in = 0, out = 0;
  if (!aj_member(&model, "cost", 4) || !aj_number(model, "input", &in)) {
    ar_message(w, "the catalog lists no price for this model");
    return;
  }
  if (!aj_number(model, "output", &out)) out = 0;
  char text[64];
  ar_append(&w->out, provider, length);
  ar_append(&w->out, "", 1);
  snprintf(text, sizeof text, "%.6f", in);
  ar_field(&w->out, text);
  snprintf(text, sizeof text, "%.6f", out);
  ar_text(&w->out, text);
}
/* "provider/model" first, then any provider that lists the whole id as a model. */
static void ar_price_find(ARWork *w, const char *data, size_t len, const char *id) {
  ARJson root = { data, data + len }, model;
  const char *slash = strchr(id, '/');
  if (slash && aj_path(root, &model, id, (size_t)(slash - id), slash + 1, strlen(slash + 1))) {
    ar_price_of(w, model, id, (size_t)(slash - id));
    return;
  }
  ARJson j = root;
  aj_ws(&j);
  if (j.p >= j.end || *j.p != '{') { ar_message(w, "the price catalog is not a JSON object"); return; }
  j.p++;
  int ok = 0;
  do {
    const char *s; size_t n;
    if (!aj_string(&j, &s, &n) || !aj_colon(&j)) break;
    ARJson provider = j;
    if (aj_member(&provider, "models", 6) && aj_member(&provider, id, strlen(id))) { ar_price_of(w, provider, s, n); return; }
    if (!aj_skip(&j, 1)) break;
  } while (aj_next(&j, '}', &ok));
  ar_message(w, "model not found in the price catalog");
}
static void ar_price(void *task) {
  ARWork *w = task;
  const char *url = *w->arg[0] ? w->arg[0] : getenv("AI_RENAMER_PRICES_URL");
  if (!url || !*url) url = "https://models.dev/api.json";
  if (strncmp(url, "http://", 7) && strncmp(url, "https://", 8)) { ar_message(w, "invalid price catalog URL"); return; }
  pthread_once(&ar_curl_once, ar_curl_init);
  CURL *curl = ar_curl_init_status ? NULL : curl_easy_init();
  if (!curl) { ar_message(w, "cannot initialize HTTP"); return; }
  ARBuffer body = {0};
  curl_easy_setopt(curl, CURLOPT_URL, url);
#if LIBCURL_VERSION_NUM >= 0x075500
  curl_easy_setopt(curl, CURLOPT_PROTOCOLS_STR, "http,https");
#else
  curl_easy_setopt(curl, CURLOPT_PROTOCOLS, CURLPROTO_HTTP | CURLPROTO_HTTPS);
#endif
  curl_easy_setopt(curl, CURLOPT_NOSIGNAL, 1L);
  curl_easy_setopt(curl, CURLOPT_TIMEOUT, 60L);
  curl_easy_setopt(curl, CURLOPT_CONNECTTIMEOUT, 15L);
  curl_easy_setopt(curl, CURLOPT_WRITEFUNCTION, ar_catalog);
  curl_easy_setopt(curl, CURLOPT_WRITEDATA, &body);
  CURLcode error = curl_easy_perform(curl);
  long status = 0;
  curl_easy_getinfo(curl, CURLINFO_RESPONSE_CODE, &status);
  curl_easy_cleanup(curl);
  if (error) ar_message(w, curl_easy_strerror(error));
  else if (status < 200 || status > 299) ar_message(w, "the price catalog answered with an HTTP error");
  else if (!body.len) ar_message(w, "the price catalog is empty");
  else ar_price_find(w, body.data, body.len, w->arg[1]);
  free(body.data);
}
