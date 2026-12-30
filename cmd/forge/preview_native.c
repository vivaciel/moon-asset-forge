// Optional native preview only. Pass a bounded argv vector directly.
// No shell, command string, interpolation, or project-controlled executable.
#include "moonbit.h"
#include <stdint.h>
#ifndef _WIN32
#include <errno.h>
#include <spawn.h>
#include <stdlib.h>
#include <unistd.h>
#include <sys/wait.h>
#ifdef __APPLE__
#include <crt_externs.h>
#define FORGE_ENV (*_NSGetEnviron())
#else
extern char **environ;
#define FORGE_ENV environ
#endif
#endif

MOONBIT_FFI_EXPORT int32_t forge_preview_spawn(moonbit_bytes_t bytes, int32_t size) {
#ifdef _WIN32
    return -1;
#else
    if (size <= 0 || bytes[size - 1] != 0) return -1;
    size_t count = 0;
    for (int32_t i = 0; i < size; i++) if (!bytes[i]) count++;
    char **argv = calloc(count + 1, sizeof(*argv));
    if (!argv) return -1;
    size_t n = 0;
    for (int32_t i = 0; i < size; i++)
        if (i == 0 || bytes[i - 1] == 0) argv[n++] = (char *)bytes + i;
    pid_t child;
    int rc = posix_spawnp(&child, argv[0], NULL, NULL, argv, FORGE_ENV);
    free(argv);
    if (rc) return -rc;
    int status;
    while (waitpid(child, &status, 0) < 0) if (errno != EINTR) return -1;
    return WIFEXITED(status) ? WEXITSTATUS(status) : -1;
#endif
}

// Only used while a standalone executable is rendering. Never search the
// current project for executable helpers or put them in its output.
MOONBIT_FFI_EXPORT moonbit_bytes_t forge_preview_tmp(void) {
#ifndef _WIN32
    char path[] = "/tmp/forge-preview-XXXXXX";
    if (mkdtemp(path)) {
        moonbit_bytes_t out = moonbit_make_bytes_raw(sizeof(path) - 1);
        for (size_t i = 0; i < sizeof(path) - 1; i++) out[i] = path[i];
        return out;
    }
#endif
    return moonbit_make_bytes(0, 0);
}
