#import "P18ColorSampler.h"

#import <objc/message.h>
#import <objc/runtime.h>
#import <string.h>

@protocol P18EyedropperServer <NSObject>
- (void)beginShowingEyeDropper;
- (void)beginShowingEyeDropper:(id)displayIdentifier;
- (void)floatEyeDropper;
- (void)cancelShowingEyeDropper;
@end

static NSString *const P18EyeDropperMachService = @"com.apple.uikit.eyedropperd.service";
static NSString *const P18EyeDropperFrameworkPath =
    @"/System/Library/PrivateFrameworks/Eyedropper.framework";

@class P18ColorSampler;

@interface P18ColorSamplerClient : NSObject
@property (nonatomic, weak) P18ColorSampler *sampler;
- (void)eyedropperDidFloat;
- (void)eyedropperDidDismiss;
- (void)eyedropperDidSelectColor:(UIColor *)color;
@end

@interface P18ColorSampler ()
@property (nonatomic, copy) P18ColorSamplerCompletion completion;
@property (nonatomic, strong) NSXPCConnection *connection;
@property (nonatomic, strong) P18ColorSamplerClient *client;
@property (nonatomic, strong) id nativeSampler;
@property (nonatomic) BOOL active;
- (void)completeWithColor:(nullable UIColor *)color;
- (void)finishWithColor:(nullable UIColor *)color invalidateConnection:(BOOL)invalidateConnection;
@end

@implementation P18ColorSamplerClient

- (void)eyedropperDidFloat {
    // Floating starts sampling without committing or cancelling the selection.
}

- (void)eyedropperDidDismiss {
    [self.sampler completeWithColor:nil];
}

- (void)eyedropperDidSelectColor:(UIColor *)color {
    [self.sampler completeWithColor:color];
}

@end

static BOOL P18SamplerProtocolHasMethod(Protocol *protocol, SEL selector, const char *encoding) {
    struct objc_method_description method =
        protocol_getMethodDescription(protocol, selector, YES, YES);
    return method.types && strcmp(method.types, encoding) == 0;
}

@implementation P18ColorSampler

+ (instancetype)presentFromViewController:(UIViewController *)viewController
                               completion:(P18ColorSamplerCompletion)completion {
    if (!NSThread.isMainThread || !viewController || !completion)
        return nil;

    P18ColorSampler *sampler = [self new];
    sampler.completion = completion;
    sampler.active = YES;

    if (![sampler beginWithNativeSampler] && ![sampler beginWithEyedropperService]) {
        NSLog(@"Palette18: could not start the system eyedropper");
        sampler.active = NO;
        sampler.completion = nil;
        return nil;
    }
    return sampler;
}

- (BOOL)beginWithNativeSampler {
    Class samplerClass = NSClassFromString(@"_UIColorSampler");
    SEL showSelector = NSSelectorFromString(@"showSamplerWithSelectionHandler:");
    SEL floatOnStartSelector = NSSelectorFromString(@"setFloatEyedropperOnStart:");
    if (![samplerClass instancesRespondToSelector:showSelector] ||
        ![samplerClass instancesRespondToSelector:floatOnStartSelector])
        return NO;

    id sampler = [samplerClass new];
    if (!sampler)
        return NO;

    __weak typeof(self) weakSelf = self;
    void (^selectionHandler)(UIColor *) = ^(UIColor *color) {
        [weakSelf completeWithColor:color];
    };
    self.nativeSampler = sampler;
    ((void (*)(id, SEL, BOOL))objc_msgSend)(sampler, floatOnStartSelector, YES);
    ((void (*)(id, SEL, id))objc_msgSend)(sampler, showSelector, selectionHandler);
    return YES;
}

- (BOOL)beginWithEyedropperService {
    NSError *loadError = nil;
    NSBundle *framework = [NSBundle bundleWithPath:P18EyeDropperFrameworkPath];
    if (!framework || (!framework.isLoaded && ![framework loadAndReturnError:&loadError]))
        return NO;

    Protocol *serverProtocol = NSProtocolFromString(@"EDServiceServer");
    Protocol *clientProtocol = NSProtocolFromString(@"EDServerClient");
    if (!serverProtocol || !clientProtocol ||
        !P18SamplerProtocolHasMethod(serverProtocol, @selector(floatEyeDropper), "v16@0:8") ||
        !P18SamplerProtocolHasMethod(serverProtocol, @selector(cancelShowingEyeDropper),
                                     "v16@0:8") ||
        !P18SamplerProtocolHasMethod(clientProtocol, @selector(eyedropperDidSelectColor:),
                                     "v24@0:8@16"))
        return NO;

    // The 20A362 service uses the default display; 20H392 accepts its identifier.
    BOOL needsDisplay = P18SamplerProtocolHasMethod(
        serverProtocol, @selector(beginShowingEyeDropper:), "v24@0:8@16");
    if (!needsDisplay &&
        !P18SamplerProtocolHasMethod(serverProtocol, @selector(beginShowingEyeDropper), "v16@0:8"))
        return NO;

    NSXPCConnection *connection =
        [[NSXPCConnection alloc] initWithMachServiceName:P18EyeDropperMachService options:0];
    if (!connection)
        return NO;

    connection.remoteObjectInterface = [NSXPCInterface interfaceWithProtocol:serverProtocol];
    NSXPCInterface *clientInterface = [NSXPCInterface interfaceWithProtocol:clientProtocol];
    [clientInterface setClasses:[NSSet setWithObject:UIColor.class]
                    forSelector:@selector(eyedropperDidSelectColor:)
                  argumentIndex:0
                        ofReply:NO];
    connection.exportedInterface = clientInterface;

    P18ColorSamplerClient *client = [P18ColorSamplerClient new];
    client.sampler = self;
    connection.exportedObject = client;

    __weak typeof(self) weakSelf = self;
    connection.interruptionHandler = ^{
        [weakSelf completeWithColor:nil];
    };
    connection.invalidationHandler = ^{
        [weakSelf completeWithColor:nil];
    };

    self.connection = connection;
    self.client = client;
    [connection resume];

    id<P18EyedropperServer> server =
        [connection remoteObjectProxyWithErrorHandler:^(NSError *error) {
            NSLog(@"Palette18: eyedropper service request failed (%@ %ld)", error.domain,
                  (long)error.code);
            [weakSelf completeWithColor:nil];
        }];
    if (needsDisplay) {
        id display = [self objectFrom:UIScreen.mainScreen selector:@"displayConfiguration"];
        // EDAppDelegate resolves the embedded display when the identifier is nil.
        [server beginShowingEyeDropper:[self objectFrom:display selector:@"hardwareIdentifier"]];
    } else {
        [server beginShowingEyeDropper];
    }
    [server floatEyeDropper];
    return YES;
}

- (id)objectFrom:(id)object selector:(NSString *)selectorName {
    SEL selector = NSSelectorFromString(selectorName);
    if (!object || ![object respondsToSelector:selector])
        return nil;
    return ((id (*)(id, SEL))objc_msgSend)(object, selector);
}

- (void)completeWithColor:(UIColor *)color {
    if (!NSThread.isMainThread) {
        __weak typeof(self) weakSelf = self;
        dispatch_async(dispatch_get_main_queue(), ^{
            [weakSelf completeWithColor:color];
        });
        return;
    }
    [self finishWithColor:color invalidateConnection:YES];
}

- (void)finishWithColor:(UIColor *)color invalidateConnection:(BOOL)invalidateConnection {
    if (!self.active)
        return;

    self.active = NO;
    P18ColorSamplerCompletion completion = self.completion;
    self.completion = nil;
    self.nativeSampler = nil;
    if (invalidateConnection)
        [self invalidateConnection];
    if (completion)
        completion(color);
}

- (void)dismiss {
    if (!NSThread.isMainThread) {
        __weak typeof(self) weakSelf = self;
        dispatch_async(dispatch_get_main_queue(), ^{
            [weakSelf dismiss];
        });
        return;
    }
    if (!self.active)
        return;

    NSXPCConnection *connection = self.connection;
    if (connection) {
        id<P18EyedropperServer> server =
            [connection remoteObjectProxyWithErrorHandler:^(__unused NSError *error){
            }];
        [server cancelShowingEyeDropper];
        // Keep the connection alive until the queued cancellation is sent,
        // even when the owner's completion immediately releases this sampler.
        self.connection = nil;
        connection.interruptionHandler = nil;
        connection.invalidationHandler = nil;
        connection.exportedObject = nil;
        self.client.sampler = nil;
        self.client = nil;
        [connection scheduleSendBarrierBlock:^{
            [connection invalidate];
        }];
    }
    [self finishWithColor:nil invalidateConnection:NO];
}

- (void)invalidateConnection {
    NSXPCConnection *connection = self.connection;
    self.connection = nil;
    self.client.sampler = nil;
    self.client = nil;
    connection.interruptionHandler = nil;
    connection.invalidationHandler = nil;
    connection.exportedObject = nil;
    [connection invalidate];
}

- (void)dealloc {
    [self.connection invalidate];
}

@end
