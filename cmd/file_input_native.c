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
#include <sys/stat.h>
#include <unistd.h>
#endif

static char jqx_cli_last_file_error[256] = "No such file or directory";

static void jqx_cli_set_file_error(const char *message) {
  if (message == NULL || message[0] == '\0') {
    message = "Unknown error";
  }
  snprintf(
    jqx_cli_last_file_error,
    sizeof(jqx_cli_last_file_error),
    "%s",
    message
  );
}

static void jqx_cli_set_file_error_from_errno(void) {
  jqx_cli_set_file_error(strerror(errno));
}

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
  int32_t path_len,
  int32_t load_file
) {
  char *c_path = jqx_cli_copy_path(path, path_len);
  if (c_path == NULL) {
    jqx_cli_set_file_error("Invalid path");
    return -1;
  }
#ifndef _WIN32
  struct stat st;
  if (stat(c_path, &st) == 0 && S_ISDIR(st.st_mode)) {
    jqx_cli_set_file_error(load_file ? "It's a directory" : "Is a directory");
    free(c_path);
    return -1;
  }
#endif
  FILE *fp = fopen(c_path, "r");
  free(c_path);
  if (fp == NULL) {
    jqx_cli_set_file_error_from_errno();
    return -1;
  }
  if (fseek(fp, 0, SEEK_END) != 0) {
    jqx_cli_set_file_error_from_errno();
    fclose(fp);
    return -1;
  }
  long size = ftell(fp);
  fclose(fp);
  if (size < 0) {
    jqx_cli_set_file_error_from_errno();
    return -1;
  }
  if (size > INT_MAX) {
    jqx_cli_set_file_error("File too large");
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
    jqx_cli_set_file_error("Invalid path");
    return -1;
  }
  FILE *fp = fopen(c_path, "r");
  free(c_path);
  if (fp == NULL) {
    jqx_cli_set_file_error_from_errno();
    return -1;
  }
  size_t want = (size_t)out_len;
  size_t got = fread(out, 1, want, fp);
  if (ferror(fp)) {
    jqx_cli_set_file_error_from_errno();
    fclose(fp);
    return -1;
  }
  int extra = fgetc(fp);
  if (ferror(fp)) {
    jqx_cli_set_file_error_from_errno();
    fclose(fp);
    return -1;
  }
  fclose(fp);
  if (extra != EOF) {
    jqx_cli_set_file_error("File changed while reading");
    return -1;
  }
  if (got > (size_t)INT_MAX) {
    jqx_cli_set_file_error("File too large");
    return -1;
  }
  return (int32_t)got;
}

MOONBIT_FFI_EXPORT int32_t jqx_cli_file_error_len_ffi(void) {
  size_t n = strlen(jqx_cli_last_file_error);
  return n > (size_t)INT_MAX ? INT_MAX : (int32_t)n;
}

MOONBIT_FFI_EXPORT int32_t jqx_cli_file_error_copy_ffi(
  moonbit_bytes_t out,
  int32_t out_len
) {
  if (out == NULL || out_len <= 0) {
    return 0;
  }
  size_t n = strlen(jqx_cli_last_file_error);
  if ((size_t)out_len < n) {
    n = (size_t)out_len;
  }
  memcpy(out, jqx_cli_last_file_error, n);
  return (int32_t)n;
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
