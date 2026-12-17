/* --pattern /regex/flags: POSIX extended regular expressions. */
#include <regex.h>

/* \d \w \s and their capitals, as POSIX bracket expressions. */
static char *ar_regex_source(const char *body) {
  ARBuffer out = {0};
  for (const char *p = body; *p; ++p) {
    if (*p != '\\' || !p[1]) { ar_append(&out, p, 1); continue; }
    const char *with = NULL;
    switch (p[1]) {
      case 'd': with = "[0-9]"; break;
      case 'D': with = "[^0-9]"; break;
      case 'w': with = "[[:alnum:]_]"; break;
      case 'W': with = "[^[:alnum:]_]"; break;
      case 's': with = "[[:space:]]"; break;
      case 'S': with = "[^[:space:]]"; break;
    }
    if (with) ar_text(&out, with); else ar_append(&out, p, 2);
    ++p;
  }
  if (!out.data) ar_text(&out, "");
  return out.data;
}

/* Matches the path inside the folder, then the filename: "1" or "0". */
static void ar_regex(void *task) {
  ARWork *w = task;
  const char *body = w->arg[0], *flags = w->arg[1], *shown = w->arg[2];
  char *source = ar_regex_source(body);
  regex_t re;
  int code = regcomp(&re, source, REG_EXTENDED | REG_NOSUB | (strchr(flags, 'i') ? REG_ICASE : 0));
  free(source);
  if (code) {
    char reason[256];
    regerror(code, &re, reason, sizeof reason);
    char *message;
    if (asprintf(&message, "--pattern /%s/%s is not a valid regular expression: %s", body, flags, reason) < 0) abort();
    ar_message(w, message);
    free(message);
    return;
  }
  bool hit = regexec(&re, shown, 0, NULL, 0) == 0 || regexec(&re, ar_name(shown), 0, NULL, 0) == 0;
  regfree(&re);
  ar_text(&w->out, hit ? "1" : "0");
}
