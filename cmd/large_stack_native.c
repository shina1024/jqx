#if !defined(_WIN32) && !defined(_GNU_SOURCE)
#define _GNU_SOURCE
#endif

#include "moonbit.h"

#include <stddef.h>
#include <stdint.h>

#ifdef _WIN32
#include <windows.h>
#else
#include <pthread.h>
#if defined(__linux__) || defined(__ANDROID__)
#include <sys/resource.h>
#endif
#endif

#ifdef _WIN32
#ifndef STACK_SIZE_PARAM_IS_A_RESERVATION
#define STACK_SIZE_PARAM_IS_A_RESERVATION 0x00010000
#endif
#endif

typedef int32_t (*jqx_stack_callback_t)(void *);

struct jqx_stack_job {
  jqx_stack_callback_t callback;
  void *data;
  int32_t result;
};

static const size_t jqx_stack_sizes[] = {
  (size_t)2 * 1024 * 1024 * 1024,
  (size_t)1536 * 1024 * 1024,
  (size_t)1024 * 1024 * 1024,
  (size_t)512 * 1024 * 1024,
  (size_t)256 * 1024 * 1024,
  (size_t)128 * 1024 * 1024,
  (size_t)64 * 1024 * 1024,
  (size_t)32 * 1024 * 1024,
  (size_t)16 * 1024 * 1024,
};

static int32_t jqx_stack_mb_from_bytes(uint64_t bytes) {
  uint64_t mb = bytes / (1024u * 1024u);
  if (mb > 32768u) {
    mb = 32768u;
  }
  return (int32_t)mb;
}

#ifdef _WIN32

static DWORD WINAPI jqx_stack_thread_main(LPVOID arg) {
  struct jqx_stack_job *job = (struct jqx_stack_job *)arg;
  job->result = job->callback(job->data);
  return 0;
}

MOONBIT_FFI_EXPORT int32_t jqx_run_with_large_stack(
  jqx_stack_callback_t callback,
  void *data
) {
  struct jqx_stack_job job = { callback, data, 0 };
  size_t count = sizeof(jqx_stack_sizes) / sizeof(jqx_stack_sizes[0]);
  for (size_t i = 0; i < count; i += 1) {
    HANDLE thread = CreateThread(
      NULL,
      jqx_stack_sizes[i],
      jqx_stack_thread_main,
      &job,
      STACK_SIZE_PARAM_IS_A_RESERVATION,
      NULL
    );
    if (thread != NULL) {
      WaitForSingleObject(thread, INFINITE);
      CloseHandle(thread);
      return job.result;
    }
  }
  return callback(data);
}

MOONBIT_FFI_EXPORT int32_t jqx_current_stack_mb(void) {
  ULONG_PTR low = 0;
  ULONG_PTR high = 0;
  GetCurrentThreadStackLimits(&low, &high);
  if (high <= low) {
    return 0;
  }
  return jqx_stack_mb_from_bytes((uint64_t)(high - low));
}

#else

static void *jqx_stack_thread_main(void *arg) {
  struct jqx_stack_job *job = (struct jqx_stack_job *)arg;
  job->result = job->callback(job->data);
  return NULL;
}

MOONBIT_FFI_EXPORT int32_t jqx_run_with_large_stack(
  jqx_stack_callback_t callback,
  void *data
) {
  struct jqx_stack_job job = { callback, data, 0 };
  size_t count = sizeof(jqx_stack_sizes) / sizeof(jqx_stack_sizes[0]);
  for (size_t i = 0; i < count; i += 1) {
    pthread_attr_t attr;
    pthread_t thread;
    if (pthread_attr_init(&attr) != 0) {
      break;
    }
    if (pthread_attr_setstacksize(&attr, jqx_stack_sizes[i]) != 0) {
      pthread_attr_destroy(&attr);
      continue;
    }
    if (pthread_create(&thread, &attr, jqx_stack_thread_main, &job) != 0) {
      pthread_attr_destroy(&attr);
      continue;
    }
    pthread_attr_destroy(&attr);
    pthread_join(thread, NULL);
    return job.result;
  }
  return callback(data);
}

MOONBIT_FFI_EXPORT int32_t jqx_current_stack_mb(void) {
#if defined(__linux__) || defined(__ANDROID__)
  pthread_attr_t attr;
  if (pthread_getattr_np(pthread_self(), &attr) != 0) {
    return 0;
  }
  void *base = NULL;
  size_t size = 0;
  int rc = pthread_attr_getstack(&attr, &base, &size);
  pthread_attr_destroy(&attr);
  if (rc != 0) {
    return 0;
  }
  struct rlimit limit;
  if (getrlimit(RLIMIT_STACK, &limit) == 0 &&
      limit.rlim_cur != RLIM_INFINITY &&
      (uint64_t)limit.rlim_cur > (uint64_t)size) {
    size = (size_t)limit.rlim_cur;
  }
  return jqx_stack_mb_from_bytes((uint64_t)size);
#elif defined(__APPLE__)
  return jqx_stack_mb_from_bytes(
    (uint64_t)pthread_get_stacksize_np(pthread_self())
  );
#else
  return 0;
#endif
}

#endif
