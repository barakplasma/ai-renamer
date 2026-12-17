static pthread_once_t ar_curl_once = PTHREAD_ONCE_INIT;
static CURLcode ar_curl_init_status;
static void ar_curl_init(void) { ar_curl_init_status = curl_global_init(CURL_GLOBAL_DEFAULT); }
static size_t ar_response(char *data, size_t size, size_t n, void *arg) {
  ARBuffer *out = arg;
  if (!size || n > ((1 << 20) - out->len)/size) return 0;
  ar_append(out, data, n*size);
  return n*size;
}
static void ar_http_setup(CURL *curl, const char *url, struct curl_slist *headers, ARBuffer *response, long timeout) {
  curl_easy_setopt(curl, CURLOPT_URL, url);
#if LIBCURL_VERSION_NUM >= 0x075500
  curl_easy_setopt(curl, CURLOPT_PROTOCOLS_STR, "http,https");
#else
  curl_easy_setopt(curl, CURLOPT_PROTOCOLS, CURLPROTO_HTTP | CURLPROTO_HTTPS);
#endif
  curl_easy_setopt(curl, CURLOPT_FOLLOWLOCATION, 0L);
  curl_easy_setopt(curl, CURLOPT_NOSIGNAL, 1L);
  curl_easy_setopt(curl, CURLOPT_TIMEOUT, timeout);
  curl_easy_setopt(curl, CURLOPT_HTTPHEADER, headers);
  curl_easy_setopt(curl, CURLOPT_WRITEFUNCTION, ar_response);
  curl_easy_setopt(curl, CURLOPT_WRITEDATA, response);
  curl_easy_setopt(curl, CURLOPT_CONNECTTIMEOUT, 15L);
}
static void ar_http_perform(ARWork *w, CURL *curl, ARBuffer *response) {
  CURLcode error = curl_easy_perform(curl);
  long status = 0;
  curl_easy_getinfo(curl, CURLINFO_RESPONSE_CODE, &status);
  if (error) ar_message(w, curl_easy_strerror(error));
  else {
    char code[16];
    snprintf(code, sizeof code, "%ld", status);
    ar_field(&w->out, code);
    if (response->len) ar_append(&w->out, response->data, response->len);
  }
}
static bool ar_batch_http(ARWork *w, const char *url, const char *body);
static void ar_http(void *task) {
  ARWork *w = task;
  const char *url = w->arg[0], *key = w->arg[1], *body = w->arg[2];
  if (ar_batch_http(w, url, body)) return;
  if ((strncmp(url, "http://", 7) && strncmp(url, "https://", 8)) || strpbrk(key, "\r\n")) {
    ar_message(w, "invalid HTTP endpoint or API key"); return;
  }
  pthread_once(&ar_curl_once, ar_curl_init);
  CURL *curl = ar_curl_init_status ? NULL : curl_easy_init();
  if (!curl) { ar_message(w, "cannot initialize HTTP"); return; }
  ARBuffer response = {0};
  struct curl_slist *headers = curl_slist_append(NULL, "Content-Type: application/json");
  char *authorization = NULL;
  if (*key) {
    if (asprintf(&authorization, "Authorization: Bearer %s", key) < 0) abort();
    headers = curl_slist_append(headers, authorization);
  }
  ar_http_setup(curl, url, headers, &response, 120L);
  if (*body) curl_easy_setopt(curl, CURLOPT_POSTFIELDS, body);
  ar_http_perform(w, curl, &response);
  curl_easy_cleanup(curl);
  curl_slist_free_all(headers);
  free(authorization); free(response.data);
}

static size_t ar_upload_read(char *data, size_t size, size_t n, void *arg) {
  int *fd = arg;
  ssize_t got;
  do { got = read(*fd, data, size*n); } while (got < 0 && errno == EINTR);
  return got < 0 ? CURL_READFUNC_ABORT : (size_t)got;
}
static int ar_upload_seek(void *arg, curl_off_t offset, int origin) {
  int *fd = arg;
  return lseek(*fd, (off_t)offset, origin) < 0 ? CURL_SEEKFUNC_FAIL : CURL_SEEKFUNC_OK;
}
static bool ar_mime_field(curl_mime *form, const char *name, const char *value) {
  curl_mimepart *part = curl_mime_addpart(form);
  return part && !curl_mime_name(part, name) && !curl_mime_data(part, value, CURL_ZERO_TERMINATED);
}
static void ar_docling(void *task) {
  ARWork *w = task;
  const char *url = w->arg[0], *key = w->arg[1], *path = w->arg[2];
  if ((strncmp(url, "http://", 7) && strncmp(url, "https://", 8)) || strpbrk(key, "\r\n")) {
    ar_message(w, "invalid Docling endpoint or API key"); return;
  }
  int fd = open(path, O_RDONLY | O_NONBLOCK | O_NOFOLLOW | O_CLOEXEC);
  struct stat st;
  if (fd < 0) { ar_error(w, "open document", errno); return; }
  if (fstat(fd, &st) || !S_ISREG(st.st_mode) || !st.st_size || st.st_size > (64 << 20)) {
    ar_message(w, "Docling requires a non-empty regular file of at most 64 MiB"); close(fd); return;
  }
  pthread_once(&ar_curl_once, ar_curl_init);
  CURL *curl = ar_curl_init_status ? NULL : curl_easy_init();
  if (!curl) { ar_message(w, "cannot initialize Docling HTTP"); close(fd); return; }
  curl_mime *form = curl_mime_init(curl);
  curl_mimepart *part = form ? curl_mime_addpart(form) : NULL;
  ARBuffer response = {0};
  struct curl_slist *headers = curl_slist_append(NULL, "Accept: application/json");
  if (*key) {
    char *header;
    if (asprintf(&header, "X-Api-Key: %s", key) < 0) abort();
    struct curl_slist *next = curl_slist_append(headers, header);
    free(header);
    if (!next) { ar_message(w, "cannot prepare Docling API key"); goto done; }
    headers = next;
  }
  if (!headers || !part || curl_mime_name(part, "files") || curl_mime_filename(part, ar_name(path)) ||
      curl_mime_data_cb(part, st.st_size, ar_upload_read, ar_upload_seek, NULL, &fd) ||
      !ar_mime_field(form, "to_formats", "md") || !ar_mime_field(form, "image_export_mode", "placeholder")) {
    ar_message(w, "cannot prepare Docling upload"); goto done;
  }
  ar_http_setup(curl, url, headers, &response, 300L);
  curl_easy_setopt(curl, CURLOPT_MIMEPOST, form);
  ar_http_perform(w, curl, &response);
done:
  curl_easy_cleanup(curl);
  curl_mime_free(form);
  curl_slist_free_all(headers);
  free(response.data);
  close(fd);
}
static pthread_mutex_t ar_spawn_mutex = PTHREAD_MUTEX_INITIALIZER;
static bool ar_capture(ARWork *w, char *const args[], ARBuffer *out, size_t limit) {
  int pipefd[2];
  pthread_mutex_lock(&ar_spawn_mutex);
  if (pipe(pipefd) != 0) {
    ar_error(w, args[0], errno);
    pthread_mutex_unlock(&ar_spawn_mutex);
    return false;
  }
  fcntl(pipefd[0], F_SETFD, FD_CLOEXEC);
  fcntl(pipefd[1], F_SETFD, FD_CLOEXEC);
  posix_spawn_file_actions_t actions;
  int status = posix_spawn_file_actions_init(&actions);
  bool initialized = status == 0;
  if (!status) status = posix_spawn_file_actions_addopen(&actions, 0, "/dev/null", O_RDONLY, 0);
  if (!status) status = posix_spawn_file_actions_adddup2(&actions, pipefd[1], 1);
  if (!status) status = posix_spawn_file_actions_addopen(&actions, 2, "/dev/null", O_WRONLY, 0);
  pid_t pid;
  extern char **environ;
  if (!status) status = posix_spawnp(&pid, args[0], &actions, NULL, args, environ);
  if (initialized) posix_spawn_file_actions_destroy(&actions);
  close(pipefd[1]);
  pthread_mutex_unlock(&ar_spawn_mutex);
  if (status) { close(pipefd[0]); ar_error(w, args[0], status); return false; }
  uint64_t until = io_tick() + 120000000000ULL;
  bool ok = true;
  for (;;) {
    struct pollfd p = {.fd=pipefd[0], .events=POLLIN};
    uint64_t now = io_tick();
    int delay = now < until ? (int)((until-now)/1000000) : 0;
    int ready = poll(&p, 1, delay);
    if (ready < 0 && errno == EINTR) continue;
    if (ready <= 0) { ok = false; break; }
    char chunk[8192];
    ssize_t n = read(pipefd[0], chunk, sizeof chunk);
    if (n < 0 && errno == EINTR) continue;
    if (n < 0) { ok = false; break; }
    if (!n) break;
    size_t accepted = (size_t)n > limit - out->len ? limit - out->len : (size_t)n;
    if (accepted) ar_append(out, chunk, accepted);
  }
  close(pipefd[0]);
  if (!ok) kill(pid, SIGKILL);
  for (;;) {
    pid_t result = waitpid(pid, &status, WNOHANG);
    if (result < 0 && errno == EINTR) continue;
    if (result == pid) break;
    if (result < 0) { ok = false; break; }
    if (io_tick() >= until) { ok = false; kill(pid, SIGKILL); }
    struct timespec interval = {0, 10000000};
    nanosleep(&interval, NULL);
  }
  if (!ok || !WIFEXITED(status) || WEXITSTATUS(status) != 0) {
    char message[160];
    snprintf(message, sizeof message, "%s failed or timed out", args[0]);
    ar_message(w, message);
    return false;
  }
  return true;
}
static const char ar_b64[] = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
static void ar_base64(ARBuffer *out, const unsigned char *bytes, size_t len) {
  size_t chars = 4*((len+2)/3);
  if (out->len + chars + 1 > out->cap) {
    out->cap = out->len + chars + 1;
    out->data = io_mem(realloc(out->data, out->cap));
  }
  for (size_t i = 0; i < len; i += 3) {
    unsigned a = bytes[i], b = i+1<len ? bytes[i+1] : 0, c = i+2<len ? bytes[i+2] : 0;
    char quad[] = {ar_b64[a>>2], ar_b64[((a&3)<<4)|(b>>4)], i+1<len ? ar_b64[((b&15)<<2)|(c>>6)] : '=',
      i+2<len ? ar_b64[c&63] : '='};
    memcpy(out->data + out->len, quad, 4);
    out->len += 4;
  }
  out->data[out->len] = 0;
}
/* A JPEG from a converter's output, at most 20 MiB. */
static bool ar_jpeg_from(char *const args[], ARBuffer *jpeg) {
  ARWork scratch = {0};
  jpeg->len = 0;
  bool ok = ar_capture(&scratch, args, jpeg, (20<<20)+1) && jpeg->len >= 3 && jpeg->len <= 20<<20 &&
    (unsigned char)jpeg->data[0] == 0xFF && (unsigned char)jpeg->data[1] == 0xD8;
  free(scratch.error);
  free(scratch.out.data);
  return ok;
}
/* gif, webp, avif, heic and heif as a JPEG of at most 2048 pixels a side,
   which every vision model reads: ImageMagick, then sips on macOS, then ffmpeg. */
static bool ar_to_jpeg(const char *path, const char *ext, ARBuffer *jpeg) {
  char coder[8] = "";
  for (size_t i = 0; ext[i+1] && i + 1 < sizeof coder; ++i) coder[i] = (char)tolower((unsigned char)ext[i+1]);
  if (!strcmp(coder, "heif")) strcpy(coder, "heic");
  char *source;
  if (asprintf(&source, "%s:%s[0]", coder, path) < 0) abort();
  char *magick[] = {"magick", source, "-auto-orient", "-resize", "2048x2048>", "-strip", "-quality", "85", "jpg:-", NULL};
  bool ok = ar_jpeg_from(magick, jpeg);
  if (!ok) { magick[0] = "convert"; ok = ar_jpeg_from(magick, jpeg); }
  free(source);
#ifdef __APPLE__
  if (!ok) {
    const char *tmp = getenv("TMPDIR");
    char *dir = ar_join(tmp && *tmp ? tmp : "/tmp", "ai-renamer-XXXXXX");
    if (mkdtemp(dir)) {
      char *out = ar_join(dir, "photo.jpg");
      char *sips[] = {"sips", "-s", "format", "jpeg", "-Z", "2048", (char *)path, "--out", out, NULL};
      ARWork scratch = {0};
      if (ar_capture(&scratch, sips, &scratch.out, 8192)) {
        int fd = open(out, O_RDONLY | O_NOFOLLOW | O_CLOEXEC);
        if (fd >= 0) {
          jpeg->len = 0;
          ok = ar_read(fd, jpeg, (20<<20)+1) && jpeg->len >= 3 && jpeg->len <= 20<<20 &&
            (unsigned char)jpeg->data[0] == 0xFF && (unsigned char)jpeg->data[1] == 0xD8;
          close(fd);
        }
      }
      free(scratch.error); free(scratch.out.data);
      unlink(out); free(out);
      rmdir(dir);
    }
    free(dir);
  }
#endif
  if (!ok) {
    char *ffmpeg[] = {"ffmpeg", "-nostdin", "-v", "error", "-i", (char *)path, "-frames:v", "1",
      "-vf", "scale='min(2048,iw)':'min(2048,ih)':force_original_aspect_ratio=decrease",
      "-f", "image2pipe", "-c:v", "mjpeg", "-q:v", "3", "-", NULL};
    ok = ar_jpeg_from(ffmpeg, jpeg);
  }
  return ok;
}
static void ar_image_out(ARWork *w, const char *mime, const ARBuffer *image) {
  if (w->out.len + image->len * 2 > 64<<20) { ar_message(w, "image size limit exceeded"); return; }
  ar_field(&w->out, mime);
  ar_base64(&w->out, (const unsigned char *)image->data, image->len);
  ar_append(&w->out, "", 1);
}
static bool ar_read_photo(ARWork *w, const char *path, ARBuffer *image, size_t limit) {
  int fd = open(path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC);
  if (fd < 0) { ar_error(w, "open image", errno); return false; }
  struct stat st;
  bool ok = fstat(fd, &st) == 0 && S_ISREG(st.st_mode) && ar_read(fd, image, limit + 1) && image->len && image->len <= limit;
  close(fd);
  if (!ok) ar_message(w, "unreadable image or image size limit exceeded");
  return ok;
}
/* HIDE: --hide-location, so the place is taken out of the image's EXIF too. */
static bool ar_image(ARWork *w, const char *path, bool hide) {
  const char *ext = ar_ext(path), *mime = "image/jpeg";
  if (!strcasecmp(ext, ".png")) mime = "image/png";
  if (!strcasecmp(ext, ".tif") || !strcasecmp(ext, ".tiff")) mime = "image/tiff";
  if (!strcasecmp(ext, ".bmp")) mime = "image/bmp";
  if (!strcasecmp(ext, ".gif")) mime = "image/gif";
  if (!strcasecmp(ext, ".webp")) mime = "image/webp";
  bool foreign = !strcasecmp(ext, ".avif") || !strcasecmp(ext, ".heic") || !strcasecmp(ext, ".heif");
  ARBuffer image = {0};
  if (foreign || !strcasecmp(ext, ".gif") || !strcasecmp(ext, ".webp")) {
    if (ar_to_jpeg(path, ext, &image)) { ar_image_out(w, "image/jpeg", &image); free(image.data); return !w->error; }
    free(image.data);
    image = (ARBuffer){0};
    if (foreign) {
      ar_message(w, "cannot read this photo: install ImageMagick with HEIC and AVIF support, or ffmpeg");
      return false;
    }
  }
  if (!ar_read_photo(w, path, &image, 20<<20)) { free(image.data); return false; }
  if (hide) ar_exif_hide_place((unsigned char *)image.data, image.len);
  ar_image_out(w, mime, &image);
  free(image.data);
  return !w->error;
}
/* A photo's EXIF fields, as ar_exif_fields gives them. */
static void ar_photo_info(void *task) {
  ARWork *w = task;
  ARBuffer image = {0};
  if (ar_read_photo(w, w->arg[0], &image, 64<<20)) ar_exif_fields(&w->out, (const unsigned char *)image.data, image.len);
  free(image.data);
}
static void ar_video(ARWork *w, char *path, int frames, double seconds) {
  ARBuffer out = {0};
  if (!isfinite(seconds) || seconds <= 0) { ar_message(w, "video has no positive duration"); return; }
  int count = seconds < frames ? (int)seconds : frames;
  if (count < 1) count = 1;
  const char *tmp = getenv("TMPDIR");
  if (!tmp || !*tmp) tmp = "/tmp";
  char *dir = ar_join(tmp, "ai-renamer-XXXXXX");
  if (!mkdtemp(dir)) { ar_error(w, "create frame directory", errno); free(dir); return; }
  char *pattern = ar_join(dir, "frame_%03d.jpg");
  char rate[64], number[12];
  snprintf(rate, sizeof rate, "fps=%g", count/seconds);
  snprintf(number, sizeof number, "%d", count);
  char *command[] = {"ffmpeg", "-nostdin", "-v", "error", "-threads", "1", "-filter_threads", "1",
    "-i", path, "-vf", rate, "-frames:v", number, "-q:v", "2", "-threads", "1", pattern, NULL};
  bool ok = ar_capture(w, command, &out, 8192);
  char *paths[64] = {0};
  size_t found = 0;
  for (int i = 1; i <= count; ++i) {
    char name[32];
    snprintf(name, sizeof name, "frame_%03d.jpg", i);
    char *item = ar_join(dir, name);
    if (access(item, F_OK) == 0) paths[found++] = item;
    else free(item);
  }
  if (ok && found) {
    char prompt[192];
    snprintf(prompt, sizeof prompt, "Analyze these %zu frames from a %.1f-second video. One frame every %.1f seconds.",
      found, seconds, seconds/count);
    ar_field(&w->out, prompt);
    for (size_t i = 0; i < found && !w->error; ++i) ar_image(w, paths[i], false);
  } else if (ok) ar_message(w, "no video frames could be extracted");
  for (size_t i = 0; i < found; ++i) { unlink(paths[i]); free(paths[i]); }
  rmdir(dir);
  free(pattern); free(dir); free(out.data);
}
static void ar_material(void *task) {
  ARWork *w = task;
  char *kind = w->arg[0], *path = w->arg[2];
  if (!strcmp(kind, "image")) { ar_field(&w->out, ""); ar_image(w, path, !strcmp(w->arg[1], "hide-location")); return; }
  if (!strcmp(kind, "video")) {
    int frames = atoi(w->arg[1]);
    if (frames < 1 || frames > 64) { ar_message(w, "invalid frame count"); return; }
    ar_video(w, path, frames, strtod(w->arg[3], NULL)); return;
  }
  if (!strcmp(kind, "pdf")) {
    char *args[] = {"pdftotext", path, "-", NULL};
    ar_capture(w, args, &w->out, 1 << 20);
    return;
  }
  int fd = open(path, O_RDONLY | O_NONBLOCK | O_NOFOLLOW | O_CLOEXEC);
  if (fd < 0) { ar_error(w, "open input file", errno); return; }
  struct stat st;
  if (fstat(fd, &st) != 0 || !S_ISREG(st.st_mode) || !ar_read(fd, &w->out, 1 << 20))
    ar_message(w, "cannot read input file");
  close(fd);
}

