#include "moonbit.h"

#include <errno.h>
#include <limits.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#ifdef _WIN32
#include <fcntl.h>
#include <io.h>
#else
#include <unistd.h>
#endif

static char *jqx_cli_copy_path(moonbit_bytes_t path, int32_t path_len) {
  if (path == NULL || path_len < 0) {
    return NULL;
  }
  size_t n = (size_t)path_len;
  char *out = (char *)malloc(n + 1);
  if (out == NULL) {
    return NULL;
  }
  if (n > 0) {
    memcpy(out, path, n);
  }
  out[n] = '\0';
  return out;
}

MOONBIT_FFI_EXPORT int32_t jqx_cli_file_size_ffi(
  moonbit_bytes_t path,
  int32_t path_len
) {
  char *c_path = jqx_cli_copy_path(path, path_len);
  if (c_path == NULL) {
    return -1;
  }
  FILE *fp = fopen(c_path, "rb");
  free(c_path);
  if (fp == NULL) {
    return -1;
  }
  if (fseek(fp, 0, SEEK_END) != 0) {
    fclose(fp);
    return -1;
  }
  long size = ftell(fp);
  fclose(fp);
  if (size < 0 || size > INT_MAX) {
    return -1;
  }
  return (int32_t)size;
}

MOONBIT_FFI_EXPORT int32_t jqx_cli_file_read_ffi(
  moonbit_bytes_t path,
  int32_t path_len,
  moonbit_bytes_t out,
  int32_t out_len
) {
  if (out_len < 0) {
    return -1;
  }
  char *c_path = jqx_cli_copy_path(path, path_len);
  if (c_path == NULL) {
    return -1;
  }
  FILE *fp = fopen(c_path, "rb");
  free(c_path);
  if (fp == NULL) {
    return -1;
  }
  size_t want = (size_t)out_len;
  size_t got = fread(out, 1, want, fp);
  if (ferror(fp)) {
    fclose(fp);
    return -1;
  }
  int extra = fgetc(fp);
  fclose(fp);
  if (extra != EOF) {
    return -1;
  }
  if (got > (size_t)INT_MAX) {
    return -1;
  }
  return (int32_t)got;
}

MOONBIT_FFI_EXPORT int32_t jqx_cli_set_binary_mode_ffi(void) {
#ifdef _WIN32
  _setmode(_fileno(stdin), _O_BINARY);
  _setmode(_fileno(stdout), _O_BINARY);
#endif
  return 0;
}

MOONBIT_FFI_EXPORT int32_t jqx_cli_flush_stdout_ffi(void) {
  return fflush(stdout) == 0 ? 0 : -1;
}

MOONBIT_FFI_EXPORT int32_t jqx_cli_stdin_read_ffi(
  moonbit_bytes_t out,
  int32_t out_len
) {
  if (out == NULL || out_len <= 0) {
    return 0;
  }
  for (;;) {
#ifdef _WIN32
    int got = _read(_fileno(stdin), out, (unsigned int)out_len);
#else
    ssize_t got = read(fileno(stdin), out, (size_t)out_len);
#endif
    if (got < 0) {
      if (errno == EINTR) {
        continue;
      }
      return -1;
    }
    if (got > INT_MAX) {
      return -1;
    }
    return (int32_t)got;
  }
}
