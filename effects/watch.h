/* --watch: wait between looks at the folder, and stop on Ctrl+C or SIGTERM.
   The first signal asks the watch to stop after the file in work; the
   handlers then reset, so a second one stops the program at once. */
#include <signal.h>
#include <string.h>
#include <time.h>

static volatile sig_atomic_t ar_watch_stop = 0;
static bool ar_watch_handled = false;

static void ar_watch_signal(int sig) { (void)sig; ar_watch_stop = 1; }

static void ar_watch_handle(void) {
  struct sigaction action;
  memset(&action, 0, sizeof action);
  action.sa_handler = ar_watch_signal;
  action.sa_flags = SA_RESETHAND | SA_RESTART;
  sigemptyset(&action.sa_mask);
  sigaction(SIGINT, &action, NULL);
  sigaction(SIGTERM, &action, NULL);
}

/* Waits up to the given milliseconds; answers "stop" once a signal came. */
static void ar_watch_wait(void *task) {
  ARWork *w = task;
  char *end = NULL;
  errno = 0;
  long ms = strtol(w->arg[0], &end, 10);
  if (errno || end == w->arg[0] || *end || ms < 0 || ms > 86400000L) { ar_message(w, "not a wait in milliseconds"); return; }
  if (!ar_watch_handled) { ar_watch_handled = true; ar_watch_handle(); }
  while (!ar_watch_stop && ms > 0) {
    long step = ms < 100 ? ms : 100;
    struct timespec pause = {0, step * 1000000L};
    nanosleep(&pause, NULL);
    ms -= step;
  }
  ar_text(&w->out, ar_watch_stop ? "stop" : "");
}
