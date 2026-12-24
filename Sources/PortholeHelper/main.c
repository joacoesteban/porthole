#define CEF_API_VERSION 15600

#include <dlfcn.h>
#include <libgen.h>
#include <limits.h>
#include <mach-o/dyld.h>
#include <stdatomic.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "include/cef_api_hash.h"
#include "include/capi/cef_app_capi.h"
#include "include/capi/cef_scheme_capi.h"

typedef const char *(*cef_api_hash_fn)(int version, int entry);
typedef int (*cef_execute_process_fn)(const cef_main_args_t *args, cef_app_t *application, void *windows_sandbox_info);
typedef int (*cef_string_utf8_to_utf16_fn)(const char *src, size_t src_len, cef_string_utf16_t *output);
typedef void (*cef_string_utf16_clear_fn)(cef_string_utf16_t *str);

static cef_string_utf8_to_utf16_fn g_utf8_to_utf16 = NULL;
static cef_string_utf16_clear_fn g_utf16_clear = NULL;

typedef struct {
    cef_app_t cef;
    atomic_int ref_count;
} HelperApp;

static void CEF_CALLBACK helper_add_ref(cef_base_ref_counted_t *base) {
    HelperApp *self = (HelperApp *)base;
    atomic_fetch_add_explicit(&self->ref_count, 1, memory_order_relaxed);
}

static int CEF_CALLBACK helper_release(cef_base_ref_counted_t *base) {
    HelperApp *self = (HelperApp *)base;
    if (atomic_fetch_sub_explicit(&self->ref_count, 1, memory_order_acq_rel) == 1) {
        free(self);
        return 1;
    }
    return 0;
}

static int CEF_CALLBACK helper_has_one_ref(cef_base_ref_counted_t *base) {
    HelperApp *self = (HelperApp *)base;
    return atomic_load_explicit(&self->ref_count, memory_order_acquire) == 1;
}

static int CEF_CALLBACK helper_has_at_least_one_ref(cef_base_ref_counted_t *base) {
    HelperApp *self = (HelperApp *)base;
    return atomic_load_explicit(&self->ref_count, memory_order_acquire) >= 1;
}

static void CEF_CALLBACK helper_register_schemes(cef_app_t *self, cef_scheme_registrar_t *registrar) {
    const char *name = "porthole";
    cef_string_t scheme = {};
    g_utf8_to_utf16(name, strlen(name), &scheme);
    int options = CEF_SCHEME_OPTION_STANDARD
                | CEF_SCHEME_OPTION_SECURE
                | CEF_SCHEME_OPTION_CORS_ENABLED
                | CEF_SCHEME_OPTION_FETCH_ENABLED;
    registrar->add_custom_scheme(registrar, &scheme, options);
    g_utf16_clear(&scheme);
}

int main(int argc, char *argv[]) {
    uint32_t size = 0;
    _NSGetExecutablePath(NULL, &size);
    char *execPath = malloc(size + 1);
    if (!execPath || _NSGetExecutablePath(execPath, &size) != 0) {
        free(execPath);
        return 1;
    }
    execPath[size] = '\0';

    char *dir = dirname(execPath);
    char rawFrameworkPath[PATH_MAX];
    char frameworkPath[PATH_MAX];
    snprintf(rawFrameworkPath, sizeof(rawFrameworkPath),
             "%s/../../../Chromium Embedded Framework.framework/Chromium Embedded Framework", dir);
    free(execPath);

    if (!realpath(rawFrameworkPath, frameworkPath)) {
        strncpy(frameworkPath, rawFrameworkPath, sizeof(frameworkPath) - 1);
        frameworkPath[sizeof(frameworkPath) - 1] = '\0';
    }

    void *lib = dlopen(frameworkPath, RTLD_LAZY | RTLD_LOCAL | RTLD_FIRST);
    if (!lib) {
        fprintf(stderr, "PortholeHelper: dlopen failed (%s): %s\n", frameworkPath, dlerror());
        return 1;
    }

    cef_api_hash_fn api_hash = dlsym(lib, "cef_api_hash");
    cef_execute_process_fn execute_process = dlsym(lib, "cef_execute_process");
    g_utf8_to_utf16 = dlsym(lib, "cef_string_utf8_to_utf16");
    g_utf16_clear = dlsym(lib, "cef_string_utf16_clear");
    if (!api_hash || !execute_process || !g_utf8_to_utf16 || !g_utf16_clear) {
        fprintf(stderr, "PortholeHelper: missing CEF symbols\n");
        dlclose(lib);
        return 1;
    }

    const char *hash = api_hash(CEF_API_VERSION, 0);
    if (!hash || strcmp(hash, CEF_API_HASH_PLATFORM) != 0) {
        fprintf(stderr, "PortholeHelper: CEF API hash mismatch\n");
        dlclose(lib);
        return 1;
    }

    HelperApp *app = calloc(1, sizeof(HelperApp));
    app->cef.base.size = sizeof(cef_app_t);
    app->cef.base.add_ref = helper_add_ref;
    app->cef.base.release = helper_release;
    app->cef.base.has_one_ref = helper_has_one_ref;
    app->cef.base.has_at_least_one_ref = helper_has_at_least_one_ref;
    app->cef.on_register_custom_schemes = helper_register_schemes;
    atomic_init(&app->ref_count, 1);

    cef_main_args_t mainArgs = { .argc = argc, .argv = argv };
    int exitCode = execute_process(&mainArgs, &app->cef, NULL);
    dlclose(lib);
    return exitCode;
}
