#define CEF_API_VERSION 15600

#import "CEFShim.h"

#import <dlfcn.h>
#import <math.h>
#import <stdatomic.h>

#import "include/cef_api_hash.h"
#import "include/cef_application_mac.h"
#import "include/capi/cef_app_capi.h"
#import "include/capi/cef_browser_capi.h"
#import "include/capi/cef_browser_process_handler_capi.h"
#import "include/capi/cef_client_capi.h"
#import "include/capi/cef_command_line_capi.h"
#import "include/capi/cef_context_menu_handler_capi.h"
#import "include/capi/cef_cookie_capi.h"
#import "include/capi/cef_display_handler_capi.h"
#import "include/capi/cef_find_handler_capi.h"
#import "include/capi/cef_frame_capi.h"
#import "include/capi/cef_life_span_handler_capi.h"
#import "include/capi/cef_load_handler_capi.h"
#import "include/capi/cef_menu_model_capi.h"
#import "include/capi/cef_parser_capi.h"
#import "include/capi/cef_request_capi.h"
#import "include/capi/cef_request_handler_capi.h"
#import "include/capi/cef_resource_handler_capi.h"
#import "include/capi/cef_response_capi.h"
#import "include/capi/cef_scheme_capi.h"
#import "include/capi/cef_values_capi.h"
#import "include/capi/views/cef_browser_view_capi.h"
#import "include/capi/views/cef_browser_view_delegate_capi.h"
#import "include/capi/views/cef_window_capi.h"
#import "include/capi/views/cef_window_delegate_capi.h"

#define CEF_ADD_REF(obj) do { if (obj) { cef_base_ref_counted_t *_b = (cef_base_ref_counted_t *)(obj); _b->add_ref(_b); } } while (0)
#define CEF_RELEASE(obj) do { if (obj) { cef_base_ref_counted_t *_b = (cef_base_ref_counted_t *)(obj); _b->release(_b); } } while (0)

static const int kMenuIDOpenPorts = MENU_ID_USER_FIRST + 1;
static const int kMenuIDOpenURL = MENU_ID_USER_FIRST + 2;
static const int kMenuIDStartPage = MENU_ID_USER_FIRST + 3;
static const int kMenuIDCopyURL = MENU_ID_USER_FIRST + 4;
static const int kMenuIDOpenInBrowser = MENU_ID_USER_FIRST + 5;
static const int kMenuIDNoPorts = MENU_ID_USER_FIRST + 6;
static const int kMenuIDPortBase = MENU_ID_USER_FIRST + 100;

typedef struct {
    const char *(*api_hash)(int version, int entry);
    int (*initialize)(const cef_main_args_t *args, const cef_settings_t *settings, cef_app_t *application, void *windows_sandbox_info);
    void (*shutdown)(void);
    void (*do_message_loop_work)(void);
    cef_browser_view_t *(*browser_view_create)(cef_client_t *client,
                                               const cef_string_t *url,
                                               const cef_browser_settings_t *settings,
                                               cef_dictionary_value_t *extra_info,
                                               cef_request_context_t *request_context,
                                               cef_browser_view_delegate_t *delegate);
    cef_window_t *(*window_create_top_level)(cef_window_delegate_t *delegate);
    int (*register_scheme_handler_factory)(const cef_string_t *scheme_name,
                                           const cef_string_t *domain_name,
                                           cef_scheme_handler_factory_t *factory);
    cef_cookie_manager_t *(*cookie_manager_get_global_manager)(cef_completion_callback_t *callback);
    cef_value_t *(*parse_json_buffer)(const void *json, size_t json_size, cef_json_parser_options_t options);
    int (*string_utf8_to_utf16)(const char *src, size_t src_len, cef_string_utf16_t *output);
    int (*string_utf16_to_utf8)(const char16_t *src, size_t src_len, cef_string_utf8_t *output);
    void (*string_utf16_clear)(cef_string_utf16_t *str);
    void (*string_utf8_clear)(cef_string_utf8_t *str);
    void (*string_userfree_utf16_free)(cef_string_userfree_utf16_t str);
} CEFFunctions;

static void *g_libcef = NULL;
static CEFFunctions g_cef;

static BOOL load_cef_symbols(const char *dylibPath, NSError **error) {
    if (g_libcef != NULL) {
        return YES;
    }

    g_libcef = dlopen(dylibPath, RTLD_LAZY | RTLD_LOCAL | RTLD_FIRST);
    if (!g_libcef) {
        const char *msg = dlerror();
        if (error) {
            *error = [NSError errorWithDomain:@"PortholeCEF"
                                         code:1
                                     userInfo:@{NSLocalizedDescriptionKey: [NSString stringWithFormat:@"Failed to load CEF library: %s", msg ? msg : "unknown error"]}];
        }
        return NO;
    }

#define LOAD_SYM(field, name) do { \
    g_cef.field = dlsym(g_libcef, #name); \
    if (!g_cef.field) { \
        if (error) { \
            *error = [NSError errorWithDomain:@"PortholeCEF" \
                                         code:2 \
                                     userInfo:@{NSLocalizedDescriptionKey: [NSString stringWithFormat:@"Missing CEF symbol: %s", #name]}]; \
        } \
        dlclose(g_libcef); \
        g_libcef = NULL; \
        return NO; \
    } \
} while (0)

    LOAD_SYM(api_hash, cef_api_hash);
    LOAD_SYM(initialize, cef_initialize);
    LOAD_SYM(shutdown, cef_shutdown);
    LOAD_SYM(do_message_loop_work, cef_do_message_loop_work);
    LOAD_SYM(browser_view_create, cef_browser_view_create);
    LOAD_SYM(window_create_top_level, cef_window_create_top_level);
    LOAD_SYM(register_scheme_handler_factory, cef_register_scheme_handler_factory);
    LOAD_SYM(cookie_manager_get_global_manager, cef_cookie_manager_get_global_manager);
    LOAD_SYM(parse_json_buffer, cef_parse_json_buffer);
    LOAD_SYM(string_utf8_to_utf16, cef_string_utf8_to_utf16);
    LOAD_SYM(string_utf16_to_utf8, cef_string_utf16_to_utf8);
    LOAD_SYM(string_utf16_clear, cef_string_utf16_clear);
    LOAD_SYM(string_utf8_clear, cef_string_utf8_clear);
    LOAD_SYM(string_userfree_utf16_free, cef_string_userfree_utf16_free);

#undef LOAD_SYM

    const char *hash = g_cef.api_hash(CEF_API_VERSION, 0);
    if (!hash || strcmp(hash, CEF_API_HASH_PLATFORM) != 0) {
        if (error) {
            *error = [NSError errorWithDomain:@"PortholeCEF"
                                         code:3
                                     userInfo:@{NSLocalizedDescriptionKey: [NSString stringWithFormat:@"CEF API hash mismatch (got %s, expected %s)", hash ? hash : "null", CEF_API_HASH_PLATFORM]}];
        }
        dlclose(g_libcef);
        g_libcef = NULL;
        return NO;
    }

    return YES;
}

static cef_string_t cef_string_from_ns(NSString *str) {
    cef_string_t out = {};
    if (str.length > 0) {
        const char *utf8 = str.UTF8String;
        if (utf8) {
            g_cef.string_utf8_to_utf16(utf8, strlen(utf8), &out);
        }
    }
    return out;
}

static void cef_string_free_local(cef_string_t *str) {
    if (str) {
        g_cef.string_utf16_clear(str);
    }
}

static NSString *ns_string_from_cef(const cef_string_t *str) {
    if (!str || !str->str || str->length == 0) {
        return @"";
    }
    cef_string_utf8_t utf8 = {};
    g_cef.string_utf16_to_utf8(str->str, str->length, &utf8);
    NSString *result = utf8.str ? [[NSString alloc] initWithBytes:utf8.str length:utf8.length encoding:NSUTF8StringEncoding] : @"";
    g_cef.string_utf8_clear(&utf8);
    return result ?: @"";
}

static NSString *ns_string_from_userfree(cef_string_userfree_t str) {
    if (!str) {
        return @"";
    }
    NSString *result = ns_string_from_cef(str);
    g_cef.string_userfree_utf16_free(str);
    return result;
}

@interface CEFManager ()
- (void)schedulePumpWorkAfterDelayMs:(int64_t)delayMs;
- (void)registerSchemeHandlerFactory;
- (void)didCreateBrowserView:(CEFBrowserView *)view;
- (void)didCloseBrowserView:(CEFBrowserView *)view;
- (BOOL)isManagedChromeWindow:(NSWindow *)window;
@end

@interface PortholeApplication () <CefAppProtocol>
@end

@implementation PortholeApplication {
    BOOL _handlingSendEvent;
}

- (BOOL)isHandlingSendEvent {
    return _handlingSendEvent;
}

- (void)setHandlingSendEvent:(BOOL)handlingSendEvent {
    _handlingSendEvent = handlingSendEvent;
}

- (void)sendEvent:(NSEvent *)event {
    BOOL wasHandling = _handlingSendEvent;
    _handlingSendEvent = YES;
    @try {
        if (event.type == NSEventTypeKeyDown && (event.modifierFlags & NSEventModifierFlagCommand)) {
            NSWindow *keyWin = self.keyWindow;
            if (keyWin && keyWin.attachedSheet == nil && [CEFManager.shared isManagedChromeWindow:keyWin]) {
                if ([self.mainMenu performKeyEquivalent:event]) {
                    return;
                }
            }
        }
        [super sendEvent:event];
    } @finally {
        _handlingSendEvent = wasHandling;
    }
}

@end

@implementation CEFSchemeResponse
- (instancetype)initWithMimeType:(NSString *)mimeType statusCode:(NSInteger)statusCode data:(NSData *)data {
    self = [super init];
    if (self) {
        _mimeType = [mimeType copy];
        _statusCode = statusCode;
        _data = [data copy];
    }
    return self;
}
@end

@implementation CEFContextMenuPort
- (instancetype)initWithPort:(NSInteger)port process:(NSString *)process {
    self = [super init];
    if (self) {
        _port = port;
        _process = [process copy];
    }
    return self;
}
@end

#define DEFINE_REFCOUNT(Prefix, Type, DestroyFn) \
static void CEF_CALLBACK Prefix##_add_ref(cef_base_ref_counted_t *base) { \
    Type *self = (Type *)base; \
    atomic_fetch_add_explicit(&self->ref_count, 1, memory_order_relaxed); \
} \
static int CEF_CALLBACK Prefix##_release(cef_base_ref_counted_t *base) { \
    Type *self = (Type *)base; \
    if (atomic_fetch_sub_explicit(&self->ref_count, 1, memory_order_acq_rel) == 1) { \
        DestroyFn(self); \
        free(self); \
        return 1; \
    } \
    return 0; \
} \
static int CEF_CALLBACK Prefix##_has_one_ref(cef_base_ref_counted_t *base) { \
    Type *self = (Type *)base; \
    return atomic_load_explicit(&self->ref_count, memory_order_acquire) == 1; \
} \
static int CEF_CALLBACK Prefix##_has_at_least_one_ref(cef_base_ref_counted_t *base) { \
    Type *self = (Type *)base; \
    return atomic_load_explicit(&self->ref_count, memory_order_acquire) >= 1; \
}

#define INIT_BASE(obj, CefStruct, Prefix) do { \
    cef_base_ref_counted_t *_b = (cef_base_ref_counted_t *)&(obj)->cef; \
    _b->size = sizeof(CefStruct); \
    _b->add_ref = Prefix##_add_ref; \
    _b->release = Prefix##_release; \
    _b->has_one_ref = Prefix##_has_one_ref; \
    _b->has_at_least_one_ref = Prefix##_has_at_least_one_ref; \
    atomic_init(&(obj)->ref_count, 1); \
} while (0)

@interface CEFBrowserView ()
- (void)handleWindowCreated:(cef_window_t *)window;
- (void)handleWindowDestroyed;
- (cef_rect_t)initialCEFWindowBounds;
- (void)handleAfterCreated:(cef_browser_t *)browser;
- (void)handleBeforeClose:(cef_browser_t *)browser;
- (void)handleTitleChange:(NSString *)title;
- (void)handleAddressChange:(NSString *)url;
- (void)handleLoadStart:(NSString *)url;
- (void)handleLoadEnd:(NSString *)url;
- (void)handleFindResultCount:(int)count finalUpdate:(BOOL)finalUpdate;
- (void)populateContextMenu:(cef_menu_model_t *)model;
- (BOOL)handleContextMenuCommand:(int)commandID;
@end

typedef struct {
    cef_resource_handler_t cef;
    atomic_int ref_count;
    void *response_ref; // retained CEFSchemeResponse*
    size_t offset;
} PortholeResourceHandler;

static void resource_handler_destroy(PortholeResourceHandler *self) {
    if (self->response_ref) {
        CFRelease(self->response_ref);
        self->response_ref = NULL;
    }
}

DEFINE_REFCOUNT(resource_handler, PortholeResourceHandler, resource_handler_destroy)

static int CEF_CALLBACK resource_handler_open(cef_resource_handler_t *base,
                                              cef_request_t *request,
                                              int *handle_request,
                                              cef_callback_t *callback) {
    PortholeResourceHandler *self = (PortholeResourceHandler *)base;
    CEF_RELEASE(request);
    CEF_RELEASE(callback);
    *handle_request = 1;
    return self->response_ref != NULL ? 1 : 0;
}

static void CEF_CALLBACK resource_handler_get_response_headers(cef_resource_handler_t *base,
                                                               cef_response_t *response,
                                                               int64_t *response_length,
                                                               cef_string_t *redirectUrl) {
    PortholeResourceHandler *self = (PortholeResourceHandler *)base;
    CEFSchemeResponse *res = (__bridge CEFSchemeResponse *)self->response_ref;
    if (res) {
        cef_string_t mime = cef_string_from_ns(res.mimeType);
        response->set_mime_type(response, &mime);
        cef_string_free_local(&mime);
        response->set_status(response, (int)res.statusCode);
        *response_length = (int64_t)res.data.length;
    } else {
        response->set_status(response, 404);
        *response_length = 0;
    }
    CEF_RELEASE(response);
}

static int CEF_CALLBACK resource_handler_read(cef_resource_handler_t *base,
                                              void *data_out,
                                              int bytes_to_read,
                                              int *bytes_read,
                                              cef_resource_read_callback_t *callback) {
    PortholeResourceHandler *self = (PortholeResourceHandler *)base;
    CEF_RELEASE(callback);
    CEFSchemeResponse *res = (__bridge CEFSchemeResponse *)self->response_ref;
    if (!res || self->offset >= res.data.length) {
        *bytes_read = 0;
        return 0;
    }
    size_t remaining = res.data.length - self->offset;
    size_t to_copy = (size_t)bytes_to_read < remaining ? (size_t)bytes_to_read : remaining;
    memcpy(data_out, (const uint8_t *)res.data.bytes + self->offset, to_copy);
    self->offset += to_copy;
    *bytes_read = (int)to_copy;
    return 1;
}

static void CEF_CALLBACK resource_handler_cancel(cef_resource_handler_t *base) {
}

static NSData *extract_post_body(cef_request_t *request) {
    cef_post_data_t *postData = request->get_post_data(request);
    if (!postData) {
        return nil;
    }
    size_t count = postData->get_element_count(postData);
    NSMutableData *result = nil;
    if (count > 0) {
        cef_post_data_element_t **elements = calloc(count, sizeof(cef_post_data_element_t *));
        size_t fetched = count;
        postData->get_elements(postData, &fetched, elements);
        result = [NSMutableData data];
        for (size_t i = 0; i < fetched; i++) {
            cef_post_data_element_t *el = elements[i];
            if (el) {
                if (el->get_type(el) == PDE_TYPE_BYTES) {
                    size_t len = el->get_bytes_count(el);
                    if (len > 0) {
                        void *buf = malloc(len);
                        size_t n = el->get_bytes(el, len, buf);
                        [result appendBytes:buf length:n];
                        free(buf);
                    }
                }
                CEF_RELEASE(el);
            }
        }
        free(elements);
    }
    CEF_RELEASE(postData);
    return result;
}

typedef struct {
    cef_scheme_handler_factory_t cef;
    atomic_int ref_count;
} PortholeSchemeFactory;

static void scheme_factory_destroy(PortholeSchemeFactory *self) {}
DEFINE_REFCOUNT(scheme_factory, PortholeSchemeFactory, scheme_factory_destroy)

static cef_resource_handler_t *CEF_CALLBACK scheme_factory_create(cef_scheme_handler_factory_t *base,
                                                                   cef_browser_t *browser,
                                                                   cef_frame_t *frame,
                                                                   const cef_string_t *scheme_name,
                                                                   cef_request_t *request) {
    NSInteger browserID = browser ? browser->get_identifier(browser) : 0;
    NSString *url = ns_string_from_userfree(request->get_url(request));
    NSString *method = ns_string_from_userfree(request->get_method(request));
    NSData *body = extract_post_body(request);

    CEF_RELEASE(browser);
    CEF_RELEASE(frame);
    CEF_RELEASE(request);

    CEFSchemeRequestHandler handlerBlock = CEFManager.shared.schemeRequestHandler;
    if (!handlerBlock) {
        return NULL;
    }

    CEFSchemeResponse *res = handlerBlock(browserID, url, method, body);
    if (!res) {
        return NULL;
    }

    PortholeResourceHandler *rh = calloc(1, sizeof(PortholeResourceHandler));
    INIT_BASE(rh, cef_resource_handler_t, resource_handler);
    rh->cef.open = resource_handler_open;
    rh->cef.get_response_headers = resource_handler_get_response_headers;
    rh->cef.read = resource_handler_read;
    rh->cef.cancel = resource_handler_cancel;
    rh->response_ref = (void *)CFBridgingRetain(res);
    rh->offset = 0;
    return &rh->cef;
}

typedef struct {
    cef_browser_process_handler_t cef;
    atomic_int ref_count;
} PortholeBrowserProcessHandler;

static void bph_destroy(PortholeBrowserProcessHandler *self) {}
DEFINE_REFCOUNT(bph, PortholeBrowserProcessHandler, bph_destroy)

static void CEF_CALLBACK bph_on_context_initialized(cef_browser_process_handler_t *self) {
    [CEFManager.shared registerSchemeHandlerFactory];
}

static void CEF_CALLBACK bph_on_schedule_message_pump_work(cef_browser_process_handler_t *self, int64_t delay_ms) {
    [CEFManager.shared schedulePumpWorkAfterDelayMs:delay_ms];
}

typedef struct {
    cef_app_t cef;
    atomic_int ref_count;
    PortholeBrowserProcessHandler *bph;
} PortholeCefApp;

static void cef_app_destroy(PortholeCefApp *self) {
    CEF_RELEASE(self->bph);
    self->bph = NULL;
}
DEFINE_REFCOUNT(cef_app, PortholeCefApp, cef_app_destroy)

static void CEF_CALLBACK cef_app_on_before_command_line_processing(cef_app_t *self,
                                                                   const cef_string_t *process_type,
                                                                   cef_command_line_t *command_line) {
    cef_string_t sw1 = cef_string_from_ns(@"use-mock-keychain");
    command_line->append_switch(command_line, &sw1);
    cef_string_free_local(&sw1);

    CEF_RELEASE(command_line);
}

static void CEF_CALLBACK cef_app_on_register_custom_schemes(cef_app_t *self, cef_scheme_registrar_t *registrar) {
    cef_string_t scheme = cef_string_from_ns(@"porthole");
    int options = CEF_SCHEME_OPTION_STANDARD
                | CEF_SCHEME_OPTION_SECURE
                | CEF_SCHEME_OPTION_CORS_ENABLED
                | CEF_SCHEME_OPTION_FETCH_ENABLED;
    registrar->add_custom_scheme(registrar, &scheme, options);
    cef_string_free_local(&scheme);
}

static cef_browser_process_handler_t *CEF_CALLBACK cef_app_get_browser_process_handler(cef_app_t *base) {
    PortholeCefApp *self = (PortholeCefApp *)base;
    CEF_ADD_REF(self->bph);
    return &self->bph->cef;
}

typedef struct {
    cef_delete_cookies_callback_t cef;
    atomic_int ref_count;
    void *block_ref;
} PortholeDeleteCookiesCallback;

static void delete_cookies_destroy(PortholeDeleteCookiesCallback *self) {
    if (self->block_ref) {
        CFRelease(self->block_ref);
        self->block_ref = NULL;
    }
}
DEFINE_REFCOUNT(delete_cookies, PortholeDeleteCookiesCallback, delete_cookies_destroy)

static void CEF_CALLBACK delete_cookies_on_complete(cef_delete_cookies_callback_t *base, int num_deleted) {
    PortholeDeleteCookiesCallback *self = (PortholeDeleteCookiesCallback *)base;
    if (self->block_ref) {
        void (^completion)(void) = (__bridge void (^)(void))self->block_ref;
        dispatch_async(dispatch_get_main_queue(), completion);
    }
}

typedef struct {
    cef_life_span_handler_t cef;
    atomic_int ref_count;
    __weak CEFBrowserView *owner;
} PortholeLifeSpanHandler;

typedef struct {
    cef_display_handler_t cef;
    atomic_int ref_count;
    __weak CEFBrowserView *owner;
} PortholeDisplayHandler;

typedef struct {
    cef_load_handler_t cef;
    atomic_int ref_count;
    __weak CEFBrowserView *owner;
} PortholeLoadHandler;

typedef struct {
    cef_request_handler_t cef;
    atomic_int ref_count;
    __weak CEFBrowserView *owner;
} PortholeRequestHandler;

typedef struct {
    cef_find_handler_t cef;
    atomic_int ref_count;
    __weak CEFBrowserView *owner;
} PortholeFindHandler;

typedef struct {
    cef_context_menu_handler_t cef;
    atomic_int ref_count;
    __weak CEFBrowserView *owner;
} PortholeContextMenuHandler;

typedef struct {
    cef_client_t cef;
    atomic_int ref_count;
    PortholeLifeSpanHandler *life_span;
    PortholeDisplayHandler *display;
    PortholeLoadHandler *load;
    PortholeRequestHandler *request;
    PortholeFindHandler *find;
    PortholeContextMenuHandler *context_menu;
} PortholeClient;

typedef struct {
    cef_browser_view_delegate_t cef;
    atomic_int ref_count;
    __weak CEFBrowserView *owner;
} PortholeBrowserViewDelegate;

typedef struct {
    cef_window_delegate_t cef;
    atomic_int ref_count;
    __weak CEFBrowserView *owner;
} PortholeWindowDelegate;

static void ls_destroy(PortholeLifeSpanHandler *s) { s->owner = nil; }
DEFINE_REFCOUNT(ls, PortholeLifeSpanHandler, ls_destroy)

static void disp_destroy(PortholeDisplayHandler *s) { s->owner = nil; }
DEFINE_REFCOUNT(disp, PortholeDisplayHandler, disp_destroy)

static void load_destroy(PortholeLoadHandler *s) { s->owner = nil; }
DEFINE_REFCOUNT(load, PortholeLoadHandler, load_destroy)

static void req_destroy(PortholeRequestHandler *s) { s->owner = nil; }
DEFINE_REFCOUNT(req, PortholeRequestHandler, req_destroy)

static void find_destroy(PortholeFindHandler *s) { s->owner = nil; }
DEFINE_REFCOUNT(find, PortholeFindHandler, find_destroy)

static void ctx_destroy(PortholeContextMenuHandler *s) { s->owner = nil; }
DEFINE_REFCOUNT(ctx, PortholeContextMenuHandler, ctx_destroy)

static void client_destroy(PortholeClient *s) {
    CEF_RELEASE(s->life_span);
    CEF_RELEASE(s->display);
    CEF_RELEASE(s->load);
    CEF_RELEASE(s->request);
    CEF_RELEASE(s->find);
    CEF_RELEASE(s->context_menu);
}
DEFINE_REFCOUNT(client, PortholeClient, client_destroy)

static void bvd_destroy(PortholeBrowserViewDelegate *s) { s->owner = nil; }
DEFINE_REFCOUNT(bvd, PortholeBrowserViewDelegate, bvd_destroy)

static void wd_destroy(PortholeWindowDelegate *s) { s->owner = nil; }
DEFINE_REFCOUNT(wd, PortholeWindowDelegate, wd_destroy)

static cef_chrome_toolbar_type_t CEF_CALLBACK bvd_get_chrome_toolbar_type(cef_browser_view_delegate_t *self,
                                                                          cef_browser_view_t *browser_view) {
    CEF_RELEASE(browser_view);
    return CEF_CTT_NONE;
}

static cef_runtime_style_t CEF_CALLBACK bvd_get_browser_runtime_style(cef_browser_view_delegate_t *self) {
    return CEF_RUNTIME_STYLE_CHROME;
}

static void CEF_CALLBACK wd_on_window_created(cef_window_delegate_t *base, cef_window_t *window) {
    PortholeWindowDelegate *self = (PortholeWindowDelegate *)base;
    CEFBrowserView *owner = self->owner;
    if (owner) {
        [owner handleWindowCreated:window];
    } else {
        CEF_RELEASE(window);
    }
}

static void CEF_CALLBACK wd_on_window_destroyed(cef_window_delegate_t *base, cef_window_t *window) {
    PortholeWindowDelegate *self = (PortholeWindowDelegate *)base;
    CEF_RELEASE(window);
    CEFBrowserView *owner = self->owner;
    [owner handleWindowDestroyed];
}

static cef_rect_t CEF_CALLBACK wd_get_initial_bounds(cef_window_delegate_t *base, cef_window_t *window) {
    PortholeWindowDelegate *self = (PortholeWindowDelegate *)base;
    CEF_RELEASE(window);
    CEFBrowserView *owner = self->owner;
    if (owner) {
        return [owner initialCEFWindowBounds];
    }
    cef_rect_t fallback = { .x = 120, .y = 120, .width = 1200, .height = 800 };
    return fallback;
}

static int CEF_CALLBACK wd_can_resize(cef_window_delegate_t *self, cef_window_t *window) {
    CEF_RELEASE(window);
    return 1;
}

static int CEF_CALLBACK wd_can_maximize(cef_window_delegate_t *self, cef_window_t *window) {
    CEF_RELEASE(window);
    return 1;
}

static int CEF_CALLBACK wd_can_minimize(cef_window_delegate_t *self, cef_window_t *window) {
    CEF_RELEASE(window);
    return 1;
}

static int CEF_CALLBACK wd_can_close(cef_window_delegate_t *self, cef_window_t *window) {
    CEF_RELEASE(window);
    return 1;
}

static cef_runtime_style_t CEF_CALLBACK wd_get_window_runtime_style(cef_window_delegate_t *self) {
    return CEF_RUNTIME_STYLE_CHROME;
}

static int CEF_CALLBACK ls_on_before_popup(cef_life_span_handler_t *base,
                                           cef_browser_t *browser,
                                           cef_frame_t *frame,
                                           int popup_id,
                                           const cef_string_t *target_url,
                                           const cef_string_t *target_frame_name,
                                           cef_window_open_disposition_t target_disposition,
                                           int user_gesture,
                                           const cef_popup_features_t *popupFeatures,
                                           cef_window_info_t *windowInfo,
                                           cef_client_t **client,
                                           cef_browser_settings_t *settings,
                                           cef_dictionary_value_t **extra_info,
                                           int *no_javascript_access) {
    PortholeLifeSpanHandler *self = (PortholeLifeSpanHandler *)base;
    NSString *url = ns_string_from_cef(target_url);
    CEF_RELEASE(browser);
    CEF_RELEASE(frame);
    if (url.length > 0) {
        CEFBrowserView *owner = self->owner;
        dispatch_async(dispatch_get_main_queue(), ^{
            [owner loadURLString:url];
        });
    }
    return 1;
}

static void CEF_CALLBACK ls_on_after_created(cef_life_span_handler_t *base, cef_browser_t *browser) {
    PortholeLifeSpanHandler *self = (PortholeLifeSpanHandler *)base;
    CEFBrowserView *owner = self->owner;
    if (owner) {
        [owner handleAfterCreated:browser];
    } else {
        CEF_RELEASE(browser);
    }
}

static int CEF_CALLBACK ls_do_close(cef_life_span_handler_t *base, cef_browser_t *browser) {
    CEF_RELEASE(browser);
    return 0;
}

static void CEF_CALLBACK ls_on_before_close(cef_life_span_handler_t *base, cef_browser_t *browser) {
    PortholeLifeSpanHandler *self = (PortholeLifeSpanHandler *)base;
    CEFBrowserView *owner = self->owner;
    [owner handleBeforeClose:browser];
    CEF_RELEASE(browser);
}

static void CEF_CALLBACK disp_on_address_change(cef_display_handler_t *base,
                                                cef_browser_t *browser,
                                                cef_frame_t *frame,
                                                const cef_string_t *url) {
    PortholeDisplayHandler *self = (PortholeDisplayHandler *)base;
    BOOL isMain = frame ? (frame->is_main(frame) != 0) : NO;
    NSString *urlStr = isMain ? ns_string_from_cef(url) : nil;
    CEF_RELEASE(browser);
    CEF_RELEASE(frame);
    if (isMain && urlStr) {
        [self->owner handleAddressChange:urlStr];
    }
}

static void CEF_CALLBACK disp_on_title_change(cef_display_handler_t *base,
                                              cef_browser_t *browser,
                                              const cef_string_t *title) {
    PortholeDisplayHandler *self = (PortholeDisplayHandler *)base;
    NSString *titleStr = ns_string_from_cef(title);
    CEF_RELEASE(browser);
    [self->owner handleTitleChange:titleStr];
}

static void CEF_CALLBACK load_on_load_start(cef_load_handler_t *base,
                                            cef_browser_t *browser,
                                            cef_frame_t *frame,
                                            cef_transition_type_t transition_type) {
    PortholeLoadHandler *self = (PortholeLoadHandler *)base;
    BOOL isMain = frame ? (frame->is_main(frame) != 0) : NO;
    NSString *urlStr = isMain ? ns_string_from_userfree(frame->get_url(frame)) : nil;
    CEF_RELEASE(browser);
    CEF_RELEASE(frame);
    if (isMain && urlStr) {
        [self->owner handleLoadStart:urlStr];
    }
}

static void CEF_CALLBACK load_on_load_end(cef_load_handler_t *base,
                                          cef_browser_t *browser,
                                          cef_frame_t *frame,
                                          int httpStatusCode) {
    PortholeLoadHandler *self = (PortholeLoadHandler *)base;
    BOOL isMain = frame ? (frame->is_main(frame) != 0) : NO;
    NSString *urlStr = isMain ? ns_string_from_userfree(frame->get_url(frame)) : nil;
    CEF_RELEASE(browser);
    CEF_RELEASE(frame);
    if (isMain && urlStr) {
        [self->owner handleLoadEnd:urlStr];
    }
}

static void CEF_CALLBACK load_on_load_error(cef_load_handler_t *base,
                                            cef_browser_t *browser,
                                            cef_frame_t *frame,
                                            cef_errorcode_t errorCode,
                                            const cef_string_t *errorText,
                                            const cef_string_t *failedUrl) {
    if (errorCode != ERR_ABORTED && frame && frame->is_main(frame)) {
        NSString *err = ns_string_from_cef(errorText);
        NSString *url = ns_string_from_cef(failedUrl);
        fprintf(stderr, "Chromium navigation failed (%d %s): %s\n", (int)errorCode, err.UTF8String, url.UTF8String);
    }
    CEF_RELEASE(browser);
    CEF_RELEASE(frame);
}

static int CEF_CALLBACK req_on_certificate_error(cef_request_handler_t *base,
                                                 cef_browser_t *browser,
                                                 cef_errorcode_t cert_error,
                                                 const cef_string_t *request_url,
                                                 cef_sslinfo_t *ssl_info,
                                                 cef_callback_t *callback) {
    NSString *urlStr = ns_string_from_cef(request_url);
    NSURL *url = [NSURL URLWithString:urlStr];
    NSString *host = url.host.lowercaseString;
    BOOL isLocalhost = [host isEqualToString:@"localhost"]
                    || [host isEqualToString:@"127.0.0.1"]
                    || [host isEqualToString:@"::1"]
                    || [host isEqualToString:@"[::1]"];

    CEF_RELEASE(browser);
    CEF_RELEASE(ssl_info);

    if (isLocalhost) {
        callback->cont(callback);
        CEF_RELEASE(callback);
        return 1;
    }

    CEF_RELEASE(callback);
    return 0;
}

static void CEF_CALLBACK find_on_find_result(cef_find_handler_t *base,
                                             cef_browser_t *browser,
                                             int identifier,
                                             int count,
                                             const cef_rect_t *selectionRect,
                                             int activeMatchOrdinal,
                                             int finalUpdate) {
    PortholeFindHandler *self = (PortholeFindHandler *)base;
    CEF_RELEASE(browser);
    [self->owner handleFindResultCount:count finalUpdate:(finalUpdate != 0)];
}

static void CEF_CALLBACK ctx_on_before_context_menu(cef_context_menu_handler_t *base,
                                                    cef_browser_t *browser,
                                                    cef_frame_t *frame,
                                                    cef_context_menu_params_t *params,
                                                    cef_menu_model_t *model) {
    PortholeContextMenuHandler *self = (PortholeContextMenuHandler *)base;
    [self->owner populateContextMenu:model];
    CEF_RELEASE(browser);
    CEF_RELEASE(frame);
    CEF_RELEASE(params);
    CEF_RELEASE(model);
}

static int CEF_CALLBACK ctx_on_context_menu_command(cef_context_menu_handler_t *base,
                                                    cef_browser_t *browser,
                                                    cef_frame_t *frame,
                                                    cef_context_menu_params_t *params,
                                                    int command_id,
                                                    cef_event_flags_t event_flags) {
    PortholeContextMenuHandler *self = (PortholeContextMenuHandler *)base;
    BOOL handled = [self->owner handleContextMenuCommand:command_id];
    CEF_RELEASE(browser);
    CEF_RELEASE(frame);
    CEF_RELEASE(params);
    return handled ? 1 : 0;
}

static cef_life_span_handler_t *CEF_CALLBACK client_get_life_span_handler(cef_client_t *base) {
    PortholeClient *self = (PortholeClient *)base;
    CEF_ADD_REF(self->life_span);
    return &self->life_span->cef;
}

static cef_display_handler_t *CEF_CALLBACK client_get_display_handler(cef_client_t *base) {
    PortholeClient *self = (PortholeClient *)base;
    CEF_ADD_REF(self->display);
    return &self->display->cef;
}

static cef_load_handler_t *CEF_CALLBACK client_get_load_handler(cef_client_t *base) {
    PortholeClient *self = (PortholeClient *)base;
    CEF_ADD_REF(self->load);
    return &self->load->cef;
}

static cef_request_handler_t *CEF_CALLBACK client_get_request_handler(cef_client_t *base) {
    PortholeClient *self = (PortholeClient *)base;
    CEF_ADD_REF(self->request);
    return &self->request->cef;
}

static cef_find_handler_t *CEF_CALLBACK client_get_find_handler(cef_client_t *base) {
    PortholeClient *self = (PortholeClient *)base;
    CEF_ADD_REF(self->find);
    return &self->find->cef;
}

static cef_context_menu_handler_t *CEF_CALLBACK client_get_context_menu_handler(cef_client_t *base) {
    PortholeClient *self = (PortholeClient *)base;
    CEF_ADD_REF(self->context_menu);
    return &self->context_menu->cef;
}

static PortholeClient *create_porthole_client(CEFBrowserView *owner) {
    PortholeLifeSpanHandler *ls = calloc(1, sizeof(PortholeLifeSpanHandler));
    INIT_BASE(ls, cef_life_span_handler_t, ls);
    ls->owner = owner;
    ls->cef.on_before_popup = ls_on_before_popup;
    ls->cef.on_after_created = ls_on_after_created;
    ls->cef.do_close = ls_do_close;
    ls->cef.on_before_close = ls_on_before_close;

    PortholeDisplayHandler *disp = calloc(1, sizeof(PortholeDisplayHandler));
    INIT_BASE(disp, cef_display_handler_t, disp);
    disp->owner = owner;
    disp->cef.on_address_change = disp_on_address_change;
    disp->cef.on_title_change = disp_on_title_change;

    PortholeLoadHandler *load = calloc(1, sizeof(PortholeLoadHandler));
    INIT_BASE(load, cef_load_handler_t, load);
    load->owner = owner;
    load->cef.on_load_start = load_on_load_start;
    load->cef.on_load_end = load_on_load_end;
    load->cef.on_load_error = load_on_load_error;

    PortholeRequestHandler *req = calloc(1, sizeof(PortholeRequestHandler));
    INIT_BASE(req, cef_request_handler_t, req);
    req->owner = owner;
    req->cef.on_certificate_error = req_on_certificate_error;

    PortholeFindHandler *find = calloc(1, sizeof(PortholeFindHandler));
    INIT_BASE(find, cef_find_handler_t, find);
    find->owner = owner;
    find->cef.on_find_result = find_on_find_result;

    PortholeContextMenuHandler *ctx = calloc(1, sizeof(PortholeContextMenuHandler));
    INIT_BASE(ctx, cef_context_menu_handler_t, ctx);
    ctx->owner = owner;
    ctx->cef.on_before_context_menu = ctx_on_before_context_menu;
    ctx->cef.on_context_menu_command = ctx_on_context_menu_command;

    PortholeClient *client = calloc(1, sizeof(PortholeClient));
    INIT_BASE(client, cef_client_t, client);
    client->life_span = ls;
    client->display = disp;
    client->load = load;
    client->request = req;
    client->find = find;
    client->context_menu = ctx;
    client->cef.get_life_span_handler = client_get_life_span_handler;
    client->cef.get_display_handler = client_get_display_handler;
    client->cef.get_load_handler = client_get_load_handler;
    client->cef.get_request_handler = client_get_request_handler;
    client->cef.get_find_handler = client_get_find_handler;
    client->cef.get_context_menu_handler = client_get_context_menu_handler;
    return client;
}

@implementation CEFManager {
    BOOL _initialized;
    BOOL _shuttingDown;
    BOOL _pumpScheduled;
    BOOL _reentrancyGuard;
    NSTimer *_pumpTimer;
    NSTimer *_keepAliveTimer;
    NSHashTable<CEFBrowserView *> *_activeBrowsers;
    PortholeCefApp *_app;
}

+ (CEFManager *)shared {
    static CEFManager *instance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[CEFManager alloc] init];
    });
    return instance;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _activeBrowsers = [NSHashTable weakObjectsHashTable];
    }
    return self;
}

- (BOOL)isInitialized {
    return _initialized;
}

- (BOOL)initializeWithFrameworkPath:(NSString *)frameworkPath
                     subprocessPath:(NSString *)subprocessPath
                          cachePath:(NSString *)cachePath
                     mainBundlePath:(NSString *)mainBundlePath
                              error:(NSError **)error {
    if (_initialized) {
        return YES;
    }

    NSString *dylibPath = [frameworkPath stringByAppendingPathComponent:@"Chromium Embedded Framework"];
    if (!load_cef_symbols(dylibPath.fileSystemRepresentation, error)) {
        return NO;
    }

    PortholeBrowserProcessHandler *bph = calloc(1, sizeof(PortholeBrowserProcessHandler));
    INIT_BASE(bph, cef_browser_process_handler_t, bph);
    bph->cef.on_context_initialized = bph_on_context_initialized;
    bph->cef.on_schedule_message_pump_work = bph_on_schedule_message_pump_work;

    PortholeCefApp *app = calloc(1, sizeof(PortholeCefApp));
    INIT_BASE(app, cef_app_t, cef_app);
    app->bph = bph;
    app->cef.on_before_command_line_processing = cef_app_on_before_command_line_processing;
    app->cef.on_register_custom_schemes = cef_app_on_register_custom_schemes;
    app->cef.get_browser_process_handler = cef_app_get_browser_process_handler;
    _app = app;

    cef_settings_t settings = {};
    settings.size = sizeof(cef_settings_t);
    // macOS Seatbelt restricts helper file-read to NSBundle.mainBundle (Porthole.app),
    // which blocks dlopen of the on-demand CEF runtime stored in Application Support.
    settings.no_sandbox = 1;
    settings.external_message_pump = 1;
    settings.log_severity = LOGSEVERITY_WARNING;
    settings.framework_dir_path = cef_string_from_ns(frameworkPath);
    settings.browser_subprocess_path = cef_string_from_ns(subprocessPath);
    settings.root_cache_path = cef_string_from_ns(cachePath);
    NSString *profileCache = [cachePath stringByAppendingPathComponent:@"Default"];
    settings.cache_path = cef_string_from_ns(profileCache);
    if (mainBundlePath.length > 0) {
        settings.main_bundle_path = cef_string_from_ns(mainBundlePath);
    }

    NSArray<NSString *> *args = NSProcessInfo.processInfo.arguments;
    int argc = (int)args.count;
    char **argv = calloc((size_t)(argc + 1), sizeof(char *));
    for (int i = 0; i < argc; i++) {
        argv[i] = strdup(args[(NSUInteger)i].UTF8String);
    }
    cef_main_args_t mainArgs = { .argc = argc, .argv = argv };

    NSMenu *savedMainMenu = NSApp.mainMenu;

    CEF_ADD_REF(app);
    int ok = g_cef.initialize(&mainArgs, &settings, &app->cef, NULL);

    for (int i = 0; i < argc; i++) {
        free(argv[i]);
    }
    free(argv);
    cef_string_free_local(&settings.framework_dir_path);
    cef_string_free_local(&settings.browser_subprocess_path);
    cef_string_free_local(&settings.root_cache_path);
    cef_string_free_local(&settings.cache_path);
    cef_string_free_local(&settings.main_bundle_path);

    if (savedMainMenu && NSApp.mainMenu != savedMainMenu) {
        NSApp.mainMenu = savedMainMenu;
    }

    if (!ok) {
        CEF_RELEASE(_app);
        _app = NULL;
        if (error) {
            *error = [NSError errorWithDomain:@"PortholeCEF"
                                         code:4
                                     userInfo:@{NSLocalizedDescriptionKey: @"cef_initialize failed."}];
        }
        return NO;
    }

    _initialized = YES;
    _keepAliveTimer = [NSTimer timerWithTimeInterval:0.033
                                              target:self
                                            selector:@selector(pumpWorkTick)
                                            userInfo:nil
                                             repeats:YES];
    [[NSRunLoop mainRunLoop] addTimer:_keepAliveTimer forMode:NSRunLoopCommonModes];
    [self schedulePumpWorkAfterDelayMs:0];
    return YES;
}

- (void)registerSchemeHandlerFactory {
    PortholeSchemeFactory *factory = calloc(1, sizeof(PortholeSchemeFactory));
    INIT_BASE(factory, cef_scheme_handler_factory_t, scheme_factory);
    factory->cef.create = scheme_factory_create;

    cef_string_t scheme = cef_string_from_ns(@"porthole");
    cef_string_t domain = cef_string_from_ns(@"start");
    g_cef.register_scheme_handler_factory(&scheme, &domain, &factory->cef);
    cef_string_free_local(&scheme);
    cef_string_free_local(&domain);
}

- (void)schedulePumpWorkAfterDelayMs:(int64_t)delayMs {
    if (_shuttingDown) {
        return;
    }
    dispatch_async(dispatch_get_main_queue(), ^{
        if (self->_shuttingDown) {
            return;
        }
        int64_t clamped = delayMs < 0 ? 0 : (delayMs > 33 ? 33 : delayMs);
        if (clamped == 0) {
            if (!self->_pumpScheduled) {
                self->_pumpScheduled = YES;
                dispatch_async(dispatch_get_main_queue(), ^{
                    self->_pumpScheduled = NO;
                    [self pumpWorkTick];
                });
            }
            return;
        }
        [self->_pumpTimer invalidate];
        self->_pumpTimer = [NSTimer timerWithTimeInterval:(NSTimeInterval)clamped / 1000.0
                                                   target:self
                                                 selector:@selector(pumpWorkTick)
                                                 userInfo:nil
                                                  repeats:NO];
        [[NSRunLoop mainRunLoop] addTimer:self->_pumpTimer forMode:NSRunLoopCommonModes];
    });
}

- (void)pumpWorkTick {
    if (!_initialized || _shuttingDown || _reentrancyGuard) {
        return;
    }
    _reentrancyGuard = YES;
    g_cef.do_message_loop_work();
    _reentrancyGuard = NO;
}

- (void)didCreateBrowserView:(CEFBrowserView *)view {
    [_activeBrowsers addObject:view];
}

- (void)didCloseBrowserView:(CEFBrowserView *)view {
    [_activeBrowsers removeObject:view];
}

- (BOOL)isManagedChromeWindow:(NSWindow *)window {
    for (CEFBrowserView *view in _activeBrowsers) {
        if (view.nativeWindow == window) {
            return YES;
        }
    }
    return NO;
}

- (void)shutdown {
    if (!_initialized || _shuttingDown) {
        return;
    }
    _shuttingDown = YES;
    [_pumpTimer invalidate];
    _pumpTimer = nil;
    [_keepAliveTimer invalidate];
    _keepAliveTimer = nil;

    NSArray<CEFBrowserView *> *remaining = [_activeBrowsers allObjects];
    for (CEFBrowserView *view in remaining) {
        [view closeBrowser];
    }

    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:1.0];
    while (_activeBrowsers.count > 0 && [deadline timeIntervalSinceNow] > 0) {
        g_cef.do_message_loop_work();
        [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
    }
    for (int i = 0; i < 5; i++) {
        g_cef.do_message_loop_work();
    }

    g_cef.shutdown();
    CEF_RELEASE(_app);
    _app = NULL;
    _initialized = NO;
}

@end

@implementation CEFBrowserView {
    cef_browser_t *_browser;
    cef_browser_view_t *_browserView;
    cef_window_t *_cefWindow;
    __weak NSWindow *_nativeWindow;
    NSRect _initialFrame;
    BOOL _created;
    BOOL _closing;
    NSString *_initialURL;
    NSString *_pendingURL;
    NSString *_currentURLString;
    NSString *_currentTitle;
    CGFloat _zoomFactor;
    NSMutableArray<NSString *> *_pendingScripts;
    NSMutableArray<NSArray<id> *> *_pendingCDP;
    NSMutableDictionary<NSNumber *, NSNumber *> *_contextMenuPortMap;
}

- (instancetype)initWithInitialURL:(NSString *)urlString
                      initialFrame:(NSRect)initialFrame
                          delegate:(id<CEFBrowserViewDelegate>)delegate {
    self = [super initWithFrame:NSMakeRect(0, 0, initialFrame.size.width, initialFrame.size.height)];
    if (self) {
        _delegate = delegate;
        _initialFrame = initialFrame;
        _initialURL = [urlString copy];
        _pendingURL = nil;
        _currentURLString = [urlString copy];
        _zoomFactor = 1.0;
        _pendingScripts = [NSMutableArray array];
        _pendingCDP = [NSMutableArray array];
        _contextMenuPortMap = [NSMutableDictionary dictionary];
        [self createChromeWindowWithURL:urlString];
    }
    return self;
}

- (void)deinitCEFRefs {
    if (_browser) {
        CEF_RELEASE(_browser);
        _browser = NULL;
    }
    if (_browserView) {
        CEF_RELEASE(_browserView);
        _browserView = NULL;
    }
    if (_cefWindow) {
        CEF_RELEASE(_cefWindow);
        _cefWindow = NULL;
    }
}

- (void)dealloc {
    [self deinitCEFRefs];
}

- (NSWindow *)nativeWindow {
    return _nativeWindow;
}

- (cef_rect_t)initialCEFWindowBounds {
    CGFloat primaryHeight = NSScreen.screens.firstObject ? NSScreen.screens.firstObject.frame.size.height : 900.0;
    cef_rect_t rect;
    rect.x = (int)llround(_initialFrame.origin.x);
    rect.y = (int)llround(primaryHeight - (_initialFrame.origin.y + _initialFrame.size.height));
    rect.width = (int)MAX(200, llround(_initialFrame.size.width));
    rect.height = (int)MAX(200, llround(_initialFrame.size.height));
    return rect;
}

- (void)createChromeWindowWithURL:(NSString *)urlString {
    NSMenu *savedMainMenu = NSApp.mainMenu;

    cef_browser_settings_t settings = {};
    settings.size = sizeof(cef_browser_settings_t);

    PortholeClient *client = create_porthole_client(self);

    PortholeBrowserViewDelegate *bvDelegate = calloc(1, sizeof(PortholeBrowserViewDelegate));
    INIT_BASE(bvDelegate, cef_browser_view_delegate_t, bvd);
    bvDelegate->owner = self;
    bvDelegate->cef.get_chrome_toolbar_type = bvd_get_chrome_toolbar_type;
    bvDelegate->cef.get_browser_runtime_style = bvd_get_browser_runtime_style;

    cef_string_t url = cef_string_from_ns(urlString ?: @"about:blank");
    _browserView = g_cef.browser_view_create(&client->cef, &url, &settings, NULL, NULL, &bvDelegate->cef);
    cef_string_free_local(&url);

    PortholeWindowDelegate *winDelegate = calloc(1, sizeof(PortholeWindowDelegate));
    INIT_BASE(winDelegate, cef_window_delegate_t, wd);
    winDelegate->owner = self;
    winDelegate->cef.on_window_created = wd_on_window_created;
    winDelegate->cef.on_window_destroyed = wd_on_window_destroyed;
    winDelegate->cef.get_initial_bounds = wd_get_initial_bounds;
    winDelegate->cef.can_resize = wd_can_resize;
    winDelegate->cef.can_maximize = wd_can_maximize;
    winDelegate->cef.can_minimize = wd_can_minimize;
    winDelegate->cef.can_close = wd_can_close;
    winDelegate->cef.get_window_runtime_style = wd_get_window_runtime_style;

    cef_window_t *created = g_cef.window_create_top_level(&winDelegate->cef);
    CEF_RELEASE(created);

    if (savedMainMenu && NSApp.mainMenu != savedMainMenu) {
        NSApp.mainMenu = savedMainMenu;
    }
}

- (void)handleWindowCreated:(cef_window_t *)window {
    _cefWindow = window; // takes ownership of CEF's transferred ref
    if (_browserView) {
        CEF_ADD_REF(_browserView);
        window->base.add_child_view(&window->base, &_browserView->base);
    }
    window->show(window);

    cef_window_handle_t handle = window->get_window_handle(window);
    if (handle) {
        id obj = (__bridge id)handle;
        NSWindow *nsWin = [obj isKindOfClass:[NSWindow class]] ? (NSWindow *)obj : ([obj isKindOfClass:[NSView class]] ? [(NSView *)obj window] : nil);
        if (nsWin) {
            _nativeWindow = nsWin;
            nsWin.titleVisibility = NSWindowTitleHidden;
            nsWin.titlebarAppearsTransparent = YES;
            [self.delegate cefBrowserDidCreateWindow:nsWin];
        }
    }
}

- (void)handleWindowDestroyed {
    _nativeWindow = nil;
    if (_cefWindow) {
        CEF_RELEASE(_cefWindow);
        _cefWindow = NULL;
    }
    if (_browserView) {
        CEF_RELEASE(_browserView);
        _browserView = NULL;
    }
    dispatch_async(dispatch_get_main_queue(), ^{
        [self.delegate cefBrowserDidCloseWindow];
    });
}

- (void)handleAfterCreated:(cef_browser_t *)browser {
    if (_closing) {
        cef_browser_host_t *host = browser->get_host(browser);
        if (host) {
            host->close_browser(host, 1);
            CEF_RELEASE(host);
        }
        CEF_RELEASE(browser);
        return;
    }

    _browser = browser; // takes ownership of CEF's transferred ref
    _created = YES;
    _browserID = browser->get_identifier(browser);
    [CEFManager.shared didCreateBrowserView:self];
    [self.delegate cefBrowserDidCreate:_browserID];

    if (_pendingURL && ![_pendingURL isEqualToString:_initialURL]) {
        NSString *urlToLoad = _pendingURL;
        _pendingURL = nil;
        [self loadURLString:urlToLoad];
    } else {
        _pendingURL = nil;
    }
    if (fabs(_zoomFactor - 1.0) > 0.001) {
        [self applyZoomFactor:_zoomFactor];
    }
    for (NSArray<id> *entry in _pendingCDP) {
        NSString *method = entry[0];
        NSString *params = [entry[1] isKindOfClass:[NSString class]] ? entry[1] : nil;
        [self executeDevToolsMethod:method jsonParams:params];
    }
    [_pendingCDP removeAllObjects];

    for (NSString *script in _pendingScripts) {
        [self executeJavaScript:script];
    }
    [_pendingScripts removeAllObjects];
}

- (void)handleBeforeClose:(cef_browser_t *)browser {
    [CEFManager.shared didCloseBrowserView:self];
    if (_browser) {
        CEF_RELEASE(_browser);
        _browser = NULL;
    }
    _created = NO;
}

- (void)handleTitleChange:(NSString *)title {
    _currentTitle = [title copy];
    dispatch_async(dispatch_get_main_queue(), ^{
        [self.delegate cefBrowserDidUpdateTitle:title];
    });
}

- (void)handleAddressChange:(NSString *)url {
    _currentURLString = [url copy];
    dispatch_async(dispatch_get_main_queue(), ^{
        [self.delegate cefBrowserDidUpdateURL:url];
    });
}

- (void)handleLoadStart:(NSString *)url {
    _currentURLString = [url copy];
    dispatch_async(dispatch_get_main_queue(), ^{
        [self.delegate cefBrowserDidStartLoad:url];
    });
}

- (void)handleLoadEnd:(NSString *)url {
    _currentURLString = [url copy];
    dispatch_async(dispatch_get_main_queue(), ^{
        [self.delegate cefBrowserDidFinishLoad:url];
    });
}

- (void)handleFindResultCount:(int)count finalUpdate:(BOOL)finalUpdate {
    if (!finalUpdate && count == 0) {
        return;
    }
    dispatch_async(dispatch_get_main_queue(), ^{
        [self.delegate cefBrowserDidUpdateFindMatch:(count > 0)];
    });
}

- (void)populateContextMenu:(cef_menu_model_t *)model {
    [_contextMenuPortMap removeAllObjects];
    model->add_separator(model);

    cef_string_t portsTitle = cef_string_from_ns(@"Open Ports");
    cef_menu_model_t *portsMenu = model->add_sub_menu(model, kMenuIDOpenPorts, &portsTitle);
    cef_string_free_local(&portsTitle);

    if (portsMenu) {
        NSArray<CEFContextMenuPort *> *ports = CEFManager.shared.portsProvider ? CEFManager.shared.portsProvider() : @[];
        if (ports.count == 0) {
            cef_string_t emptyLabel = cef_string_from_ns(@"No listening ports");
            portsMenu->add_item(portsMenu, kMenuIDNoPorts, &emptyLabel);
            portsMenu->set_enabled(portsMenu, kMenuIDNoPorts, 0);
            cef_string_free_local(&emptyLabel);
        } else {
            NSURL *activeURL = _currentURLString ? [NSURL URLWithString:_currentURLString] : nil;
            NSInteger activePort = activeURL.port ? activeURL.port.integerValue : -1;
            NSInteger idx = 0;
            for (CEFContextMenuPort *entry in ports) {
                int cmdID = kMenuIDPortBase + (int)idx;
                _contextMenuPortMap[@(cmdID)] = @(entry.port);
                NSString *label = [NSString stringWithFormat:@"%ld — %@", (long)entry.port, entry.process];
                cef_string_t cefLabel = cef_string_from_ns(label);
                portsMenu->add_check_item(portsMenu, cmdID, &cefLabel);
                if (entry.port == activePort) {
                    portsMenu->set_checked(portsMenu, cmdID, 1);
                }
                cef_string_free_local(&cefLabel);
                idx++;
            }
        }
        CEF_RELEASE(portsMenu);
    }

    cef_string_t openURLLabel = cef_string_from_ns(@"Open URL…");
    model->add_item(model, kMenuIDOpenURL, &openURLLabel);
    cef_string_free_local(&openURLLabel);

    cef_string_t startPageLabel = cef_string_from_ns(@"Start Page");
    model->add_item(model, kMenuIDStartPage, &startPageLabel);
    cef_string_free_local(&startPageLabel);

    BOOL isStartPage = [_currentURLString hasPrefix:@"porthole://"];
    if (!isStartPage && _currentURLString.length > 0 && ![_currentURLString isEqualToString:@"about:blank"]) {
        cef_string_t copyLabel = cef_string_from_ns(@"Copy URL");
        model->add_item(model, kMenuIDCopyURL, &copyLabel);
        cef_string_free_local(&copyLabel);

        cef_string_t browserLabel = cef_string_from_ns(@"Open in Default Browser");
        model->add_item(model, kMenuIDOpenInBrowser, &browserLabel);
        cef_string_free_local(&browserLabel);
    }
}

- (BOOL)handleContextMenuCommand:(int)commandID {
    if (commandID == kMenuIDOpenURL) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self.delegate cefBrowserDidRequestOpenURL]; });
        return YES;
    }
    if (commandID == kMenuIDStartPage) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self.delegate cefBrowserDidRequestStartPage]; });
        return YES;
    }
    if (commandID == kMenuIDCopyURL) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self.delegate cefBrowserDidRequestCopyURL]; });
        return YES;
    }
    if (commandID == kMenuIDOpenInBrowser) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self.delegate cefBrowserDidRequestOpenInBrowser]; });
        return YES;
    }
    NSNumber *port = _contextMenuPortMap[@(commandID)];
    if (port) {
        NSInteger p = port.integerValue;
        dispatch_async(dispatch_get_main_queue(), ^{ [self.delegate cefBrowserDidRequestSelectPort:p]; });
        return YES;
    }
    return NO;
}

- (void)setAlwaysOnTop:(BOOL)onTop {
    if (_cefWindow) {
        _cefWindow->set_always_on_top(_cefWindow, onTop ? 1 : 0);
    }
    if (_nativeWindow) {
        _nativeWindow.level = onTop ? NSFloatingWindowLevel : NSNormalWindowLevel;
    }
}

- (void)setWindowTitle:(NSString *)title {
    if (_cefWindow) {
        cef_string_t cefTitle = cef_string_from_ns(title);
        _cefWindow->set_title(_cefWindow, &cefTitle);
        cef_string_free_local(&cefTitle);
    }
    if (_nativeWindow) {
        _nativeWindow.title = title;
    }
}

- (NSString *)currentURLString {
    return _currentURLString;
}

- (NSString *)currentTitle {
    return _currentTitle;
}

- (BOOL)canGoBack {
    return _browser ? (_browser->can_go_back(_browser) != 0) : NO;
}

- (BOOL)canGoForward {
    return _browser ? (_browser->can_go_forward(_browser) != 0) : NO;
}

- (CGFloat)zoomFactor {
    return _zoomFactor;
}

- (void)setZoomFactor:(CGFloat)zoomFactor {
    _zoomFactor = zoomFactor;
    [self applyZoomFactor:zoomFactor];
}

- (void)applyZoomFactor:(CGFloat)factor {
    if (!_browser) {
        return;
    }
    cef_browser_host_t *host = _browser->get_host(_browser);
    if (!host) {
        return;
    }
    double level = fabs(factor - 1.0) < 0.001 ? 0.0 : (log((double)factor) / log(1.2));
    host->set_zoom_level(host, level);
    CEF_RELEASE(host);
}

- (void)loadURLString:(NSString *)urlString {
    _currentURLString = [urlString copy];
    if (!_browser) {
        _pendingURL = [urlString copy];
        return;
    }
    cef_frame_t *frame = _browser->get_main_frame(_browser);
    if (frame) {
        cef_string_t url = cef_string_from_ns(urlString);
        frame->load_url(frame, &url);
        cef_string_free_local(&url);
        CEF_RELEASE(frame);
    }
}

- (void)reload {
    if (_browser) {
        _browser->reload(_browser);
    }
}

- (void)reloadIgnoreCache {
    if (_browser) {
        _browser->reload_ignore_cache(_browser);
    }
}

- (void)goBack {
    if (_browser && _browser->can_go_back(_browser)) {
        _browser->go_back(_browser);
    }
}

- (void)goForward {
    if (_browser && _browser->can_go_forward(_browser)) {
        _browser->go_forward(_browser);
    }
}

- (void)executeJavaScript:(NSString *)script {
    if (!_browser) {
        [_pendingScripts addObject:script];
        return;
    }
    cef_frame_t *frame = _browser->get_main_frame(_browser);
    if (frame) {
        cef_string_t code = cef_string_from_ns(script);
        cef_string_t url = cef_string_from_ns(_currentURLString ?: @"");
        frame->execute_java_script(frame, &code, &url, 0);
        cef_string_free_local(&code);
        cef_string_free_local(&url);
        CEF_RELEASE(frame);
    }
}

- (void)findText:(NSString *)query forward:(BOOL)forward findNext:(BOOL)findNext {
    if (!_browser) {
        return;
    }
    cef_browser_host_t *host = _browser->get_host(_browser);
    if (!host) {
        return;
    }
    cef_string_t text = cef_string_from_ns(query);
    host->find(host, &text, forward ? 1 : 0, 0, findNext ? 1 : 0);
    cef_string_free_local(&text);
    CEF_RELEASE(host);
}

- (void)stopFinding:(BOOL)clearSelection {
    if (!_browser) {
        return;
    }
    cef_browser_host_t *host = _browser->get_host(_browser);
    if (!host) {
        return;
    }
    host->stop_finding(host, clearSelection ? 1 : 0);
    CEF_RELEASE(host);
}

- (void)executeDevToolsMethod:(NSString *)method jsonParams:(NSString *)jsonParams {
    if (!_browser) {
        [_pendingCDP addObject:@[method, jsonParams ?: [NSNull null]]];
        return;
    }
    cef_browser_host_t *host = _browser->get_host(_browser);
    if (!host) {
        return;
    }

    cef_dictionary_value_t *dict = NULL;
    if (jsonParams.length > 0) {
        const char *utf8 = jsonParams.UTF8String;
        cef_value_t *val = g_cef.parse_json_buffer(utf8, strlen(utf8), JSON_PARSER_RFC);
        if (val) {
            if (val->get_type(val) == VTYPE_DICTIONARY) {
                dict = val->get_dictionary(val);
            }
            CEF_RELEASE(val);
        }
    }

    cef_string_t cefMethod = cef_string_from_ns(method);
    host->execute_dev_tools_method(host, 0, &cefMethod, dict);
    cef_string_free_local(&cefMethod);
    CEF_RELEASE(host);
}

- (void)showDevToolsAtPoint:(const cef_point_t *)point {
    if (!_browser) {
        return;
    }
    cef_browser_host_t *host = _browser->get_host(_browser);
    if (!host) {
        return;
    }
    cef_window_info_t windowInfo = {};
    windowInfo.size = sizeof(cef_window_info_t);
    windowInfo.window_name = cef_string_from_ns(@"DevTools — Porthole");
    windowInfo.runtime_style = CEF_RUNTIME_STYLE_CHROME;

    cef_browser_settings_t settings = {};
    settings.size = sizeof(cef_browser_settings_t);

    host->show_dev_tools(host, &windowInfo, NULL, &settings, point);
    cef_string_free_local(&windowInfo.window_name);
    CEF_RELEASE(host);
}

- (void)toggleDevTools {
    if (!_browser) {
        return;
    }
    cef_browser_host_t *host = _browser->get_host(_browser);
    if (!host) {
        return;
    }
    BOOL isOpen = host->has_dev_tools(host) != 0;
    if (isOpen) {
        host->close_dev_tools(host);
        CEF_RELEASE(host);
        return;
    }
    CEF_RELEASE(host);
    [self showDevToolsAtPoint:NULL];
}

- (void)inspectElement {
    if (!_browser) {
        return;
    }
    NSView *contentView = _nativeWindow.contentView;
    cef_point_t pt = { .x = 0, .y = 0 };
    if (_nativeWindow && contentView) {
        NSPoint loc = [contentView convertPoint:_nativeWindow.mouseLocationOutsideOfEventStream fromView:nil];
        if (NSPointInRect(loc, contentView.bounds)) {
            pt.x = (int)loc.x;
            pt.y = (int)(contentView.bounds.size.height - loc.y);
        }
    }
    [self showDevToolsAtPoint:&pt];
}

- (void)clearCookiesForURL:(NSString *)urlString completion:(void (^)(void))completion {
    cef_cookie_manager_t *manager = g_cef.cookie_manager_get_global_manager(NULL);
    if (!manager) {
        if (completion) {
            dispatch_async(dispatch_get_main_queue(), completion);
        }
        return;
    }

    PortholeDeleteCookiesCallback *cb = NULL;
    if (completion) {
        cb = calloc(1, sizeof(PortholeDeleteCookiesCallback));
        INIT_BASE(cb, cef_delete_cookies_callback_t, delete_cookies);
        cb->cef.on_complete = delete_cookies_on_complete;
        cb->block_ref = (void *)CFBridgingRetain([completion copy]);
    }

    cef_string_t url = cef_string_from_ns(urlString ?: @"");
    cef_string_t empty = {};
    manager->delete_cookies(manager, urlString.length > 0 ? &url : &empty, &empty, cb ? &cb->cef : NULL);
    cef_string_free_local(&url);
    CEF_RELEASE(manager);
}

- (void)closeBrowser {
    _closing = YES;
    if (_cefWindow) {
        _cefWindow->close(_cefWindow);
        return;
    }
    if (_browser) {
        cef_browser_host_t *host = _browser->get_host(_browser);
        if (host) {
            host->close_browser(host, 1);
            CEF_RELEASE(host);
        }
    }
}

@end
