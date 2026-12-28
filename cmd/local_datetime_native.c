#include "moonbit.h"

#include <stdint.h>
#include <string.h>
#include <time.h>

static int jqx_cli_floor_seconds(double seconds, int64_t *out) {
  if (seconds != seconds) {
    return -1;
  }
  if (seconds < (double)INT64_MIN || seconds >= (double)INT64_MAX) {
    return -1;
  }
  int64_t whole = (int64_t)seconds;
  if ((double)whole > seconds) {
    whole -= 1;
  }
  *out = whole;
  return 0;
}

MOONBIT_FFI_EXPORT int32_t jqx_cli_local_datetime_ffi(
  double seconds,
  moonbit_bytes_t out
) {
  if (out == NULL) {
    return -1;
  }
  int64_t whole = 0;
  if (jqx_cli_floor_seconds(seconds, &whole) != 0) {
    return -1;
  }
  time_t t = (time_t)whole;
  if ((int64_t)t != whole) {
    return -1;
  }
  struct tm tmv;
#ifdef _WIN32
  if (localtime_s(&tmv, &t) != 0) {
    return -1;
  }
#else
  if (localtime_r(&t, &tmv) == NULL) {
    return -1;
  }
#endif
  double fields[8];
  if (tmv.tm_year > INT32_MAX - 1900) {
    return -1;
  }
  fields[0] = (double)tmv.tm_year + 1900;
  fields[1] = (double)(tmv.tm_mon + 1);
  fields[2] = (double)tmv.tm_mday;
  fields[3] = (double)tmv.tm_hour;
  fields[4] = (double)tmv.tm_min;
  fields[5] = (double)tmv.tm_sec + (seconds - (double)whole);
  fields[6] = (double)tmv.tm_wday;
  fields[7] = (double)tmv.tm_yday;
  memcpy(out, fields, sizeof(fields));
  char zone[64];
  zone[0] = '\0';
  if (strftime(zone, sizeof(zone), "%Z", &tmv) == 0) {
    zone[0] = '\0';
  }
  memset(out + sizeof(fields), 0, 64);
  size_t zone_len = strlen(zone);
  if (zone_len > 63) {
    zone_len = 63;
  }
  memcpy(out + sizeof(fields), zone, zone_len);
  return 0;
}
