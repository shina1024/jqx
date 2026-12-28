#include "moonbit.h"

#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <wchar.h>

MOONBIT_FFI_EXPORT int32_t jqx_write_stdout(
  moonbit_bytes_t bytes,
  int32_t len
) {
  if (bytes == NULL || len < 0) {
    return -1;
  }
  size_t written = fwrite(bytes, 1, (size_t)len, stdout);
  return written == (size_t)len ? len : -1;
}

MOONBIT_FFI_EXPORT int32_t jqx_write_stderr(
  moonbit_bytes_t bytes,
  int32_t len
) {
  if (bytes == NULL || len < 0) {
    return -1;
  }
  size_t written = fwrite(bytes, 1, (size_t)len, stderr);
  if (written != (size_t)len) {
    return -1;
  }
  return fflush(stderr) == 0 ? len : -1;
}

#if defined(_WIN32) || defined(_WIN64)
#include <windows.h>
#include <io.h>
// jq-compatible parsing and paths are bounded at 10,000 levels. Reserve enough
// stack for the Windows native runtime to reach that explicit guard.
#pragma comment(linker, "/STACK:16777216")

static int32_t jqx_windows_arg_count(void) {
  LPCWSTR p = GetCommandLineW();
  int32_t argc = 0;
  while (*p) {
    while (*p == L' ' || *p == L'\t') {
      p++;
    }
    if (!*p) {
      break;
    }
    argc++;
    int in_quotes = 0;
    while (*p) {
      if (!in_quotes && (*p == L' ' || *p == L'\t')) {
        break;
      }
      if (*p == L'\\') {
        size_t backslashes = 0;
        while (*p == L'\\') {
          p++;
          backslashes++;
        }
        if (*p == L'"') {
          if (backslashes % 2 == 0) {
            in_quotes = !in_quotes;
          }
          p++;
        }
      } else if (*p == L'"') {
        if (in_quotes && p[1] == L'"') {
          p += 2;
        } else {
          in_quotes = !in_quotes;
          p++;
        }
      } else {
        p++;
      }
    }
  }
  return argc;
}

static int32_t jqx_windows_arg_utf8(
  int32_t index,
  char* out_ptr,
  int32_t out_len
) {
  if (index < 0) {
    return -1;
  }
  LPCWSTR p = GetCommandLineW();
  size_t capacity = wcslen(p) + 1;
  wchar_t* arg = (wchar_t*)malloc(capacity * sizeof(wchar_t));
  if (arg == NULL) {
    return -1;
  }
  int32_t argc = 0;
  while (*p) {
    while (*p == L' ' || *p == L'\t') {
      p++;
    }
    if (!*p) {
      break;
    }
    int32_t current = argc++;
    size_t len = 0;
    int in_quotes = 0;
    while (*p) {
      if (!in_quotes && (*p == L' ' || *p == L'\t')) {
        break;
      }
      if (*p == L'\\') {
        size_t backslashes = 0;
        while (*p == L'\\') {
          p++;
          backslashes++;
        }
        if (*p == L'"') {
          if (current == index) {
            for (size_t i = 0; i < backslashes / 2; i++) {
              arg[len++] = L'\\';
            }
            if (backslashes % 2 == 1) {
              arg[len++] = L'"';
            }
          }
          if (backslashes % 2 == 0) {
            in_quotes = !in_quotes;
          }
          p++;
        } else if (current == index) {
          for (size_t i = 0; i < backslashes; i++) {
            arg[len++] = L'\\';
          }
        }
      } else if (*p == L'"') {
        if (in_quotes && p[1] == L'"') {
          if (current == index) {
            arg[len++] = L'"';
          }
          p += 2;
        } else {
          in_quotes = !in_quotes;
          p++;
        }
      } else {
        if (current == index) {
          arg[len++] = *p;
        }
        p++;
      }
    }
    if (current == index) {
      if (len == 0) {
        if (out_ptr != NULL) {
          if (out_len <= 0) {
            free(arg);
            return -1;
          }
          out_ptr[0] = '\0';
        }
        free(arg);
        return 0;
      }
      int needed = WideCharToMultiByte(
        CP_UTF8,
        0,
        arg,
        (int)len,
        NULL,
        0,
        NULL,
        NULL
      );
      if (needed <= 0) {
        free(arg);
        return -1;
      }
      if (out_ptr != NULL) {
        if (out_len <= needed) {
          free(arg);
          return -1;
        }
        int written = WideCharToMultiByte(
          CP_UTF8,
          0,
          arg,
          (int)len,
          out_ptr,
          out_len,
          NULL,
          NULL
        );
        if (written != needed) {
          free(arg);
          return -1;
        }
        out_ptr[needed] = '\0';
      }
      free(arg);
      return needed;
    }
  }
  free(arg);
  return -1;
}

MOONBIT_FFI_EXPORT int32_t jqx_windows_utf8_argc(void) {
  return jqx_windows_arg_count();
}

MOONBIT_FFI_EXPORT int32_t jqx_windows_utf8_arg_len(int32_t index) {
  return jqx_windows_arg_utf8(index, NULL, 0);
}

MOONBIT_FFI_EXPORT int32_t jqx_windows_utf8_arg_copy(
  int32_t index,
  moonbit_bytes_t out_ptr,
  int32_t out_len
) {
  if (out_ptr == NULL || out_len <= 0) {
    return -1;
  }
  return jqx_windows_arg_utf8(index, (char*)out_ptr, out_len);
}

#else
#include <unistd.h>

MOONBIT_FFI_EXPORT int32_t jqx_windows_utf8_argc(void) {
  return -1;
}

MOONBIT_FFI_EXPORT int32_t jqx_windows_utf8_arg_len(int32_t index) {
  (void)index;
  return -1;
}

MOONBIT_FFI_EXPORT int32_t jqx_windows_utf8_arg_copy(
  int32_t index,
  moonbit_bytes_t out_ptr,
  int32_t out_len
) {
  (void)index;
  (void)out_ptr;
  (void)out_len;
  return -1;
}

#endif

MOONBIT_FFI_EXPORT int32_t jqx_isatty(int32_t fd) {
#if defined(_WIN32) || defined(_WIN64)
  return _isatty(fd) ? 1 : 0;
#else
  return isatty(fd) ? 1 : 0;
#endif
}
