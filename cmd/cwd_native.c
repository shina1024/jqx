#include "moonbit.h"

#include <stdint.h>
#include <string.h>

#ifdef _WIN32
#include <direct.h>
#else
#include <unistd.h>
#endif

MOONBIT_FFI_EXPORT int32_t jqx_cli_getcwd_ffi(
  moonbit_bytes_t out,
  int32_t out_len
) {
  if (out == NULL || out_len <= 1) {
    return -1;
  }
#ifdef _WIN32
  if (_getcwd((char *)out, (size_t)out_len) == NULL) {
    return -1;
  }
#else
  if (getcwd((char *)out, (size_t)out_len) == NULL) {
    return -1;
  }
#endif
  size_t len = strlen((const char *)out);
  if (len > (size_t)INT32_MAX) {
    return -1;
  }
  return (int32_t)len;
}
