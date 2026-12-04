#import "P18PublishedAppearance.h"
#import "P18AppearanceNotification.h"

#import <notify.h>

@interface P18PublishedAppearance ()
- (instancetype)initWithState:(uint64_t)state style:(P18IconImageStyle)style tint:(UIColor *)tint;
@end

@implementation P18PublishedAppearance

- (instancetype)initWithState:(uint64_t)state style:(P18IconImageStyle)style tint:(UIColor *)tint {
    self = [super init];
    if (self) {
        _state = state;
        _style = style;
        _tint = tint;
    }
    return self;
}

@end

BOOL P18PublishAppearance(P18IconImageStyle style, UIColor *tint) {
    static uint64_t lastPostedState;
    BOOL valid = NO;
    uint64_t state = P18EncodeAppearance(style, tint, &valid);
    int token = P18AppearanceStateToken();
    if (!NSThread.isMainThread || !valid || token < 0) {
        return NO;
    }
    uint64_t currentState = 0;
    if (lastPostedState == state && notify_get_state(token, &currentState) == NOTIFY_STATUS_OK &&
        currentState == state) {
        return YES;
    }
    lastPostedState = 0;
    if (notify_set_state(token, state) != NOTIFY_STATUS_OK ||
        notify_post(P18AppearanceNotificationName) != NOTIFY_STATUS_OK) {
        return NO;
    }
    lastPostedState = state;
    return YES;
}

BOOL P18ObservePublishedAppearance(dispatch_block_t handler) {
    int token;
    BOOL subscribed = notify_register_dispatch(P18AppearanceNotificationName, &token,
                                               dispatch_get_main_queue(), ^(__unused int token) {
                                                   handler();
                                               }) == NOTIFY_STATUS_OK;
    [[NSNotificationCenter defaultCenter]
        addObserverForName:UIApplicationDidBecomeActiveNotification
                    object:nil
                     queue:NSOperationQueue.mainQueue
                usingBlock:^(__unused NSNotification *note) {
                    handler();
                }];
    return subscribed;
}

P18PublishedAppearance *P18ReadPublishedAppearance(void) {
    static NSObject *lock;
    static P18PublishedAppearance *snapshot;
    static uint64_t snapshotState;
    static BOOL hasSnapshotState;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        lock = [NSObject new];
    });
    @synchronized(lock) {
        int token = P18AppearanceStateToken();
        uint64_t state = 0;
        int changed = 0;
        if (token < 0 || notify_check(token, &changed) != NOTIFY_STATUS_OK) {
            snapshot = nil;
            hasSnapshotState = NO;
            return nil;
        }
        if (hasSnapshotState && !changed) {
            return snapshot;
        }
        if (notify_get_state(token, &state) != NOTIFY_STATUS_OK || state == 0) {
            snapshot = nil;
            hasSnapshotState = NO;
            return nil;
        }
        if (hasSnapshotState && snapshotState == state) {
            return snapshot;
        }
        P18IconImageStyle style;
        UIColor *tint;
        if (!P18DecodeAppearance(state, &style, &tint)) {
            snapshot = nil;
            hasSnapshotState = NO;
            return nil;
        }
        if (!snapshot || snapshot.state != state) {
            snapshot = [[P18PublishedAppearance alloc] initWithState:state style:style tint:tint];
        }
        snapshotState = state;
        hasSnapshotState = YES;
        return snapshot;
    }
}
