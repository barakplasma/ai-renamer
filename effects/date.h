/* --template {modified} and {today}: a day on this computer's calendar. */
#include <errno.h>
#include <stdlib.h>
#include <time.h>

/* Seconds since 1970 (empty for now) as YYYY-MM-DD in local time. */
static void ar_date(void *task) {
  ARWork *w = task;
  const char *text = w->arg[0];
  time_t when = time(NULL);
  if (*text) {
    char *end = NULL;
    errno = 0;
    long long seconds = strtoll(text, &end, 10);
    if (errno || end == text || *end) { ar_message(w, "not a time in seconds"); return; }
    when = (time_t)seconds;
  }
  struct tm day;
  char out[32];
  if (!localtime_r(&when, &day) || !strftime(out, sizeof out, "%Y-%m-%d", &day)) {
    ar_message(w, "cannot read the date");
    return;
  }
  ar_text(&w->out, out);
}
