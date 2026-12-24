#import <AppKit/AppKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface PortholeApplication : NSApplication
- (BOOL)isHandlingSendEvent;
- (void)setHandlingSendEvent:(BOOL)handlingSendEvent;
@end

@interface CEFSchemeResponse : NSObject
@property (nonatomic, copy) NSString *mimeType;
@property (nonatomic, assign) NSInteger statusCode;
@property (nonatomic, copy) NSData *data;
- (instancetype)initWithMimeType:(NSString *)mimeType statusCode:(NSInteger)statusCode data:(NSData *)data;
@end

@interface CEFContextMenuPort : NSObject
@property (nonatomic, assign) NSInteger port;
@property (nonatomic, copy) NSString *process;
- (instancetype)initWithPort:(NSInteger)port process:(NSString *)process;
@end

typedef CEFSchemeResponse * _Nullable (^CEFSchemeRequestHandler)(NSInteger browserID, NSString *url, NSString *method, NSData * _Nullable body);
typedef NSArray<CEFContextMenuPort *> * _Nonnull (^CEFPortsProvider)(void);

@interface CEFManager : NSObject

@property (class, readonly, strong) CEFManager *shared;
@property (nonatomic, readonly) BOOL isInitialized;
@property (nonatomic, copy, nullable) CEFSchemeRequestHandler schemeRequestHandler;
@property (nonatomic, copy, nullable) CEFPortsProvider portsProvider;

- (BOOL)initializeWithFrameworkPath:(NSString *)frameworkPath
                     subprocessPath:(NSString *)subprocessPath
                          cachePath:(NSString *)cachePath
                     mainBundlePath:(nullable NSString *)mainBundlePath
                              error:(NSError * _Nullable * _Nullable)error;

- (void)shutdown;

@end

@protocol CEFBrowserViewDelegate <NSObject>
- (void)cefBrowserDidCreate:(NSInteger)browserID;
- (void)cefBrowserDidCreateWindow:(NSWindow *)window;
- (void)cefBrowserDidCloseWindow;
- (void)cefBrowserDidUpdateTitle:(NSString *)title;
- (void)cefBrowserDidUpdateURL:(NSString *)url;
- (void)cefBrowserDidStartLoad:(NSString *)url;
- (void)cefBrowserDidFinishLoad:(NSString *)url;
- (void)cefBrowserDidUpdateFindMatch:(BOOL)matchFound;
- (void)cefBrowserDidRequestSelectPort:(NSInteger)port;
- (void)cefBrowserDidRequestOpenURL;
- (void)cefBrowserDidRequestStartPage;
- (void)cefBrowserDidRequestCopyURL;
- (void)cefBrowserDidRequestOpenInBrowser;
@end

@interface CEFBrowserView : NSView

@property (nonatomic, weak, nullable) id<CEFBrowserViewDelegate> delegate;
@property (nonatomic, readonly) NSInteger browserID;
@property (nonatomic, readonly, nullable) NSWindow *nativeWindow;
@property (nonatomic, readonly, copy, nullable) NSString *currentURLString;
@property (nonatomic, readonly, copy, nullable) NSString *currentTitle;
@property (nonatomic, readonly) BOOL canGoBack;
@property (nonatomic, readonly) BOOL canGoForward;
@property (nonatomic, assign) CGFloat zoomFactor;

- (instancetype)initWithInitialURL:(NSString *)urlString
                      initialFrame:(NSRect)initialFrame
                          delegate:(nullable id<CEFBrowserViewDelegate>)delegate;

- (void)setAlwaysOnTop:(BOOL)onTop;
- (void)setWindowTitle:(NSString *)title;
- (void)loadURLString:(NSString *)urlString;
- (void)reload;
- (void)reloadIgnoreCache;
- (void)goBack;
- (void)goForward;
- (void)executeJavaScript:(NSString *)script;
- (void)findText:(NSString *)query forward:(BOOL)forward findNext:(BOOL)findNext;
- (void)stopFinding:(BOOL)clearSelection;
- (void)executeDevToolsMethod:(NSString *)method jsonParams:(nullable NSString *)jsonParams;
- (void)toggleDevTools;
- (void)inspectElement;
- (void)clearCookiesForURL:(nullable NSString *)urlString completion:(nullable void (^)(void))completion;
- (void)closeBrowser;

@end

NS_ASSUME_NONNULL_END
