/* A photo's EXIF: when and where it was taken and with what. Reads the TIFF
   block that JPEG, TIFF, PNG, WebP, HEIC and AVIF files keep it in. */
typedef struct { const unsigned char *p; size_t n; bool le; } ARTiff;

static unsigned ar_tiff16(const ARTiff *t, size_t at) {
  if (at > t->n || t->n - at < 2) return 0;
  const unsigned char *b = t->p + at;
  return t->le ? b[0] | b[1] << 8 : b[0] << 8 | b[1];
}
static uint32_t ar_tiff32(const ARTiff *t, size_t at) {
  if (at > t->n || t->n - at < 4) return 0;
  const unsigned char *b = t->p + at;
  return t->le ? (uint32_t)b[0] | (uint32_t)b[1] << 8 | (uint32_t)b[2] << 16 | (uint32_t)b[3] << 24
               : (uint32_t)b[0] << 24 | (uint32_t)b[1] << 16 | (uint32_t)b[2] << 8 | (uint32_t)b[3];
}
static bool ar_tiff_header(const unsigned char *p, size_t n) {
  return n >= 8 && ((p[0] == 'I' && p[1] == 'I' && p[2] == 42 && p[3] == 0) ||
                    (p[0] == 'M' && p[1] == 'M' && p[2] == 0 && p[3] == 42));
}
/* Where the TIFF block starts: the file itself, after "Exif\0\0", or in a
   PNG eXIf or WebP EXIF chunk. SIZE_MAX when the file has none. */
static size_t ar_exif_start(const unsigned char *p, size_t n) {
  if (ar_tiff_header(p, n)) return 0;
  for (size_t i = 0; i + 14 <= n; ++i) {
    if (!memcmp(p + i, "Exif\0\0", 6) && ar_tiff_header(p + i + 6, n - i - 6)) return i + 6;
    if ((!memcmp(p + i, "eXIf", 4) || !memcmp(p + i, "EXIF", 4)) && ar_tiff_header(p + i + 4, n - i - 4))
      return i + 4;
    if ((!memcmp(p + i, "eXIf", 4) || !memcmp(p + i, "EXIF", 4)) && ar_tiff_header(p + i + 8, n - i - 8))
      return i + 8;
  }
  return SIZE_MAX;
}
/* The value of the directory entry at ENTRY: its type, count, where it is and its size. */
static bool ar_tiff_entry(const ARTiff *t, size_t entry, unsigned *type, uint32_t *count, size_t *value, size_t *bytes) {
  if (entry + 12 > t->n) return false;
  *type = ar_tiff16(t, entry + 2);
  *count = ar_tiff32(t, entry + 4);
  unsigned size = *type == 2 || *type == 1 || *type == 7 ? 1 : *type == 3 ? 2 : *type == 4 ? 4 : *type == 5 ? 8 : 0;
  if (!size || *count > (1u << 20)) return false;
  *bytes = (size_t)size * *count;
  *value = *bytes <= 4 ? entry + 8 : ar_tiff32(t, entry + 8);
  return *value <= t->n && t->n - *value >= *bytes;
}
/* The entry for TAG in the directory at IFD, and where its value is. */
static bool ar_tiff_tag(const ARTiff *t, uint32_t ifd, unsigned tag, unsigned *type, uint32_t *count, size_t *value) {
  if (!ifd || ifd >= t->n) return false;
  unsigned entries = ar_tiff16(t, ifd);
  for (unsigned i = 0; i < entries && i < 512; ++i) {
    size_t entry = (size_t)ifd + 2 + 12*(size_t)i, bytes;
    if (entry + 12 > t->n) return false;
    if (ar_tiff16(t, entry) == tag) return ar_tiff_entry(t, entry, type, count, value, &bytes);
  }
  return false;
}
static uint32_t ar_tiff_offset(const ARTiff *t, uint32_t ifd, unsigned tag) {
  unsigned type; uint32_t count; size_t value;
  if (!ar_tiff_tag(t, ifd, tag, &type, &count, &value) || count != 1) return 0;
  return type == 4 ? ar_tiff32(t, value) : type == 3 ? ar_tiff16(t, value) : 0;
}
/* A text value with control characters made spaces, trimmed, at most CAP-1 bytes. */
static void ar_tiff_text(const ARTiff *t, uint32_t ifd, unsigned tag, char *out, size_t cap) {
  unsigned type; uint32_t count; size_t value;
  out[0] = 0;
  if (!ar_tiff_tag(t, ifd, tag, &type, &count, &value) || type != 2) return;
  size_t len = 0;
  for (uint32_t i = 0; i < count && len + 1 < cap; ++i) {
    unsigned char c = t->p[value + i];
    if (!c) break;
    out[len++] = c < 32 || c == 127 ? ' ' : (char)c;
  }
  while (len && out[len-1] == ' ') --len;
  out[len] = 0;
  size_t lead = 0;
  while (out[lead] == ' ') ++lead;
  memmove(out, out + lead, len - lead + 1);
}
/* Degrees, minutes and seconds as signed degrees; false when missing. */
static bool ar_tiff_degrees(const ARTiff *t, uint32_t gps, unsigned ref_tag, unsigned tag, double limit, double *degrees) {
  unsigned type; uint32_t count; size_t value;
  char ref[4];
  ar_tiff_text(t, gps, ref_tag, ref, sizeof ref);
  if (!ar_tiff_tag(t, gps, tag, &type, &count, &value) || type != 5 || count != 3) return false;
  double parts[3];
  for (int i = 0; i < 3; ++i) {
    uint32_t top = ar_tiff32(t, value + 8*(size_t)i), bottom = ar_tiff32(t, value + 8*(size_t)i + 4);
    if (!bottom) return false;
    parts[i] = (double)top / bottom;
  }
  *degrees = parts[0] + parts[1]/60 + parts[2]/3600;
  if (ref[0] == 'S' || ref[0] == 'W') *degrees = -*degrees;
  return isfinite(*degrees) && fabs(*degrees) <= limit;
}
/* "2024:05:01 14:30:00" as "2024-05-01 14:30"; "" when it is not a real time. */
static void ar_exif_time(const char *raw, char out[17]) {
  out[0] = 0;
  if (strlen(raw) < 16) return;
  for (int i = 0; i < 16; ++i) {
    bool digit = raw[i] >= '0' && raw[i] <= '9';
    if ((i == 4 || i == 7) ? raw[i] != ':' && raw[i] != '-' : i == 10 ? raw[i] != ' ' && raw[i] != 'T' : i == 13 ? raw[i] != ':' : !digit) return;
  }
  int year = atoi(raw), month = atoi(raw + 5), day = atoi(raw + 8), hour = atoi(raw + 11), minute = atoi(raw + 14);
  if (year < 1800 || month < 1 || month > 12 || day < 1 || day > 31 || hour > 23 || minute > 59) return;
  snprintf(out, 17, "%04d-%02d-%02d %02d:%02d", year, month, day, hour, minute);
}
/* Taken, make, model, lens, artist, description, latitude and longitude,
   each ending in NUL, "" where the photo has none. */
static void ar_exif_fields(ARBuffer *out, const unsigned char *p, size_t n) {
  char taken[17] = "", make[128] = "", model[128] = "", lens[128] = "", artist[128] = "", description[256] = "";
  char latitude[24] = "", longitude[24] = "";
  size_t start = ar_exif_start(p, n);
  if (start != SIZE_MAX) {
    ARTiff t = {p + start, n - start, p[start] == 'I'};
    uint32_t ifd0 = ar_tiff32(&t, 4), exif = ar_tiff_offset(&t, ifd0, 0x8769), gps = ar_tiff_offset(&t, ifd0, 0x8825);
    char raw[64];
    ar_tiff_text(&t, exif, 0x9003, raw, sizeof raw);
    if (!*raw) ar_tiff_text(&t, exif, 0x9004, raw, sizeof raw);
    if (!*raw) ar_tiff_text(&t, ifd0, 0x0132, raw, sizeof raw);
    ar_exif_time(raw, taken);
    ar_tiff_text(&t, ifd0, 0x010F, make, sizeof make);
    ar_tiff_text(&t, ifd0, 0x0110, model, sizeof model);
    ar_tiff_text(&t, exif, 0xA434, lens, sizeof lens);
    ar_tiff_text(&t, ifd0, 0x013B, artist, sizeof artist);
    ar_tiff_text(&t, ifd0, 0x010E, description, sizeof description);
    double lat, lon;
    if (ar_tiff_degrees(&t, gps, 1, 2, 90, &lat) && ar_tiff_degrees(&t, gps, 3, 4, 180, &lon) && (lat || lon)) {
      snprintf(latitude, sizeof latitude, "%.4f", lat);
      snprintf(longitude, sizeof longitude, "%.4f", lon);
    }
  }
  const char *fields[] = {taken, make, model, lens, artist, description, latitude, longitude};
  for (size_t i = 0; i < sizeof fields / sizeof *fields; ++i) ar_field(out, fields[i]);
}

static uint32_t ar_crc32(const unsigned char *p, size_t n) {
  uint32_t crc = 0xFFFFFFFFu;
  for (size_t i = 0; i < n; ++i) {
    crc ^= p[i];
    for (int k = 0; k < 8; ++k) crc = crc >> 1 ^ (0xEDB88320u & -(crc & 1));
  }
  return ~crc;
}
/* --hide-location: zero the photo's GPS directory and the pointer to it, in
   place, so the image sent to the model does not carry the place either. */
static void ar_exif_hide_place(unsigned char *p, size_t n) {
  size_t start = ar_exif_start(p, n);
  if (start == SIZE_MAX) return;
  ARTiff t = {p + start, n - start, p[start] == 'I'};
  unsigned char *tiff = p + start;
  unsigned type; uint32_t count; size_t pointer, value, bytes;
  if (!ar_tiff_tag(&t, ar_tiff32(&t, 4), 0x8825, &type, &count, &pointer)) return;
  uint32_t gps = type == 4 && count == 1 ? ar_tiff32(&t, pointer) : 0;
  if (gps && gps < t.n) {
    unsigned entries = ar_tiff16(&t, gps);
    for (unsigned i = 0; i < entries && i < 512; ++i) {
      size_t entry = (size_t)gps + 2 + 12*(size_t)i;
      if (ar_tiff_entry(&t, entry, &type, &count, &value, &bytes)) memset(tiff + value, 0, bytes);
    }
    size_t end = (size_t)gps + 2 + 12*(size_t)(entries < 512 ? entries : 512) + 4;
    memset(tiff + gps, 0, (end < t.n ? end : t.n) - gps);
  }
  memset(tiff + pointer, 0, 4);
  /* A PNG eXIf chunk keeps a checksum of its data. */
  if (start >= 8 && !memcmp(p + start - 4, "eXIf", 4)) {
    const unsigned char *b = p + start - 8;
    size_t len = (size_t)b[0] << 24 | (size_t)b[1] << 16 | (size_t)b[2] << 8 | b[3];
    if (len <= n - start && n - start - len >= 4) {
      uint32_t crc = ar_crc32(p + start - 4, len + 4);
      unsigned char *at = p + start + len;
      at[0] = crc >> 24; at[1] = crc >> 16; at[2] = crc >> 8; at[3] = crc;
    }
  }
}
