#import "../src/consumers/P18ConsumerIcons.h"
#import "../src/consumers/P18SettingsDiskCache.h"
#import "../src/customization/P18AppearanceNotification.h"
#import "../src/icons/P18IconRenderingCache.h"

#import <unistd.h>

// Suspend and drain the production queues to make overlapping requests deterministic.
@class P18IconRenderingRequest;

@interface P18IconRenderingCache (Testing)
@property (nonatomic, readonly) NSOperationQueue *queue;
- (UIImage *)renderRequest:(P18IconRenderingRequest *)request;
@end

@interface P18FailingRenderCache : P18IconRenderingCache
@property (atomic) BOOL failNextRender;
@end

@implementation P18FailingRenderCache
- (UIImage *)renderRequest:(P18IconRenderingRequest *)request {
    if (!self.failNextRender)
        return [super renderRequest:request];
    self.failNextRender = NO;
    return nil;
}
@end

@interface P18SettingsDiskCache (Testing)
@property (nonatomic, readonly) dispatch_queue_t ioQueue;
- (void)cleanDiskCache;
@end

@interface P18PublishedAppearance (Testing)
- (instancetype)initWithState:(uint64_t)state style:(P18IconImageStyle)style tint:(UIColor *)tint;
@end

static NSString *testDirectory;

@interface P18TemporarySettingsCache : P18SettingsDiskCache
@end
@implementation P18TemporarySettingsCache
- (NSString *)directoryPath {
    return testDirectory;
}
@end

@interface P18NonUIKitSymbolImage : NSObject
@property (nonatomic, strong) UIImage *image;
- (CGImageRef)CGImage;
@end
@implementation P18NonUIKitSymbolImage
- (CGImageRef)CGImage {
    return self.image.CGImage;
}
@end

static void drainMainQueue(void) {
    __block BOOL drained = NO;
    dispatch_async(dispatch_get_main_queue(), ^{
        drained = YES;
    });
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:3];
    while (!drained && deadline.timeIntervalSinceNow > 0)
        [NSRunLoop.mainRunLoop runMode:NSDefaultRunLoopMode beforeDate:deadline];
    NSCAssert(drained, @"Expected completion on main");
}

static UIImage *solidImage(UIColor *color) {
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat new];
    format.scale = 1;
    UIGraphicsImageRenderer *renderer =
        [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(8, 8) format:format];
    return [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [color setFill];
        [context fillRect:CGRectMake(0, 0, 8, 8)];
    }];
}

static void testNonUIKitShareImage(void) {
    // SharingUI can supply an IFSymbolImage with CGImage and no UIImage methods.
    P18NonUIKitSymbolImage *symbol = [P18NonUIKitSymbolImage new];
    symbol.image = solidImage(UIColor.whiteColor);
    BOOL ready = NO;
    UIImage *output = P18ConsumerIcon((UIImage *)symbol, @"com.example.app", nil, &ready);
    NSCAssert((id)output == symbol && ready, @"The native symbol should pass through unchanged");
}

static void testRenderSubscribers(void) {
    P18FailingRenderCache *cache = [P18FailingRenderCache new];
    UIImage *source = solidImage(UIColor.whiteColor);
    UIImage *output = solidImage(UIColor.blackColor);
    UITraitCollection *traits = UITraitCollection.currentTraitCollection;
    __block NSUInteger renders = 0;
    P18IconImagePreparation render = ^{
        renders++;
        return output;
    };
    BOOL (^request)(UIColor *, dispatch_block_t) = ^BOOL(UIColor *tint, dispatch_block_t callback) {
        BOOL ready = NO;
        [cache imageForArtwork:source
                          mask:nil
                    identifier:@"fixture"
                sourceRevision:1
              bundleIdentifier:nil
                         style:P18IconImageStyleTinted
                     tintColor:tint
                        traits:traits
               originalArtwork:nil
               renderedArtwork:render
                         ready:&ready
                    completion:callback];
        return ready;
    };

    UIColor *red = UIColor.redColor, *blue = UIColor.blueColor;
    cache.queue.suspended = YES;
    __block NSUInteger first = 0, second = 0, superseded = 0;
    NSCAssert(!request(blue,
                       ^{
                           superseded++;
                       }),
              @"Blue should start cold");
    dispatch_block_t redReady = ^{
        first++;
    };
    NSCAssert(!request(red, redReady), @"Red replaces pending blue");
    NSCAssert(!request(red, redReady), @"Repeated layout awaits the same red render");
    NSCAssert(!request(red,
                       ^{
                           second++;
                       }),
              @"Both views await red");
    request(blue, nil); // Prewarming must not replace the visible red request.
    cache.queue.suspended = NO;
    [cache.queue waitUntilAllOperationsAreFinished];
    drainMainQueue();
    NSCAssert(renders == 1 && first == 1 && second == 1 && superseded == 0,
              @"Exactly one render should notify both current subscribers");
    NSCAssert(request(red, nil), @"Red should now be ready");

    cache.queue.suspended = YES;
    __block NSUInteger pending = 0;
    request(blue, ^{
        pending++;
    });
    // A batch preview can finish the same output before the single-icon queue runs.
    P18IconImagePreparation preview = [cache preparationForArtwork:source
                                                              mask:nil
                                                    sourceRevision:1
                                                  bundleIdentifier:nil
                                                             style:P18IconImageStyleTinted
                                                         tintColor:blue
                                                            traits:traits
                                                   originalArtwork:nil
                                                   renderedArtwork:render];
    NSCAssert(preview() == output, @"The preview should cache the rendered output");
    NSCAssert(request(blue,
                      ^{
                          NSCAssert(NO, @"A ready hit has no callback");
                      }),
              @"The new caller should receive the preview immediately");
    cache.queue.suspended = NO;
    [cache.queue waitUntilAllOperationsAreFinished];
    drainMainQueue();
    NSCAssert(pending == 1 && renders == 2, @"A preview hit must preserve an earlier subscriber");

    UIColor *green = UIColor.greenColor;
    __block NSUInteger retried = 0;
    dispatch_block_t greenReady = ^{
        retried++;
    };
    cache.failNextRender = YES;
    NSCAssert(!request(green, greenReady), @"Green should start cold");
    [cache.queue waitUntilAllOperationsAreFinished];
    drainMainQueue();
    NSCAssert(retried == 0, @"An unsuccessful render must not report readiness");

    cache.queue.suspended = YES;
    NSCAssert(!request(green, greenReady), @"The next display should retry with the same callback");
    NSCAssert(!request(green, greenReady),
              @"Repeated layout should still await the retried render");
    cache.queue.suspended = NO;
    [cache.queue waitUntilAllOperationsAreFinished];
    drainMainQueue();
    NSCAssert(retried == 1 && renders == 3, @"The retried render should notify the view once");
}

static void testSettingsInvalidation(void) {
    testDirectory = [NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
    P18SettingsDiskCache *cache = [P18TemporarySettingsCache new];
    BOOL valid = NO;
    uint64_t withAssets = P18EncodeAppearance(P18IconImageStyleDark, nil, YES, &valid);
    NSCAssert(valid && withAssets == UINT64_C(0xA540000000000000),
              @"The default mode must retain the existing appearance and cache identity");
    uint64_t withoutAssets = P18EncodeAppearance(P18IconImageStyleDark, nil, NO, &valid);
    P18IconImageStyle decodedStyle;
    NSCAssert(valid && P18DecodeAppearance(withoutAssets, &decodedStyle, NULL) &&
                  decodedStyle == P18IconImageStyleDark &&
                  P18AppearanceUsesIOS18IconAssets(withAssets) &&
                  !P18AppearanceUsesIOS18IconAssets(withoutAssets),
              @"Disabling bundled assets must preserve the selected appearance");
    P18PublishedAppearance *dark =
        [[P18PublishedAppearance alloc] initWithState:withAssets
                                                style:P18IconImageStyleDark
                                                 tint:nil];
    P18PublishedAppearance *darkWithoutAssets =
        [[P18PublishedAppearance alloc] initWithState:withoutAssets
                                                style:P18IconImageStyleDark
                                                 tint:nil];
    UIImage *old = solidImage(UIColor.redColor), *current = solidImage(UIColor.blueColor);
    NSString *row = @"com.apple.Preferences";
    UITraitCollection *traits = UITraitCollection.currentTraitCollection;
    void (^store)(UIImage *) = ^(UIImage *source) {
        [cache storeImage:source sourceImage:source identifier:row appearance:dark traits:traits];
        dispatch_sync(cache.ioQueue, ^{
                      });
    };
    P18SettingsCachedIcon * (^read)(void) = ^{
        return [cache entryForIdentifier:row appearance:dark referenceImage:current traits:traits];
    };
    void (^invalidate)(P18SettingsCachedIcon *) = ^(P18SettingsCachedIcon *entry) {
        __block BOOL rejected = NO;
        [cache validateEntry:entry
                      source:current
                  completion:^(BOOL matches) {
                      rejected = !matches;
                  }];
        dispatch_sync(cache.ioQueue, ^{
                      });
        drainMainQueue();
        NSCAssert(rejected, @"Old pixels must fail validation");
    };

    store(old);
    P18SettingsCachedIcon *stale = read();
    NSCAssert(stale.image == old, @"Expected the original memory entry");
    NSCAssert(![cache entryForIdentifier:row
                              appearance:darkWithoutAssets
                          referenceImage:old
                                  traits:traits],
              @"Selecting native artwork must not reuse cached bundled artwork");
    NSFileManager *files = NSFileManager.defaultManager;
    NSArray<NSString *> *entries = [files contentsOfDirectoryAtPath:testDirectory error:nil];
    NSCAssert(entries.count == 1, @"Expected one disk entry");
    NSString *path = [testDirectory stringByAppendingPathComponent:entries.firstObject];
    NSCAssert([files removeItemAtPath:path error:nil], @"Could not simulate disk eviction");
    invalidate(stale);
    NSCAssert(!read(), @"Validation must evict stale memory even if its file is gone");
    store(current);
    invalidate(stale);
    NSCAssert(read().image == current && [files fileExistsAtPath:path],
              @"Late validation must preserve the newer memory and disk entries");
    NSCAssert([files removeItemAtPath:testDirectory error:nil], @"Could not remove test cache");
}

static void testSettingsCacheCleanupRetriesFailedRemoval(void) {
    testDirectory = [NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
    P18TemporarySettingsCache *cache = [P18TemporarySettingsCache new];
    dispatch_sync(cache.ioQueue, ^{
                  });

    NSFileManager *files = NSFileManager.defaultManager;
    NSCAssert([files createDirectoryAtPath:testDirectory
                  withIntermediateDirectories:YES
                                   attributes:nil
                                        error:nil],
              @"Could not create cache cleanup test directory");
    NSString *olderPath = [testDirectory stringByAppendingPathComponent:@"older.plist"];
    NSString *newerPath = [testDirectory stringByAppendingPathComponent:@"newer.plist"];
    BOOL created = [files createFileAtPath:olderPath contents:nil attributes:nil] &&
                   [files createFileAtPath:newerPath contents:nil attributes:nil] &&
                   truncate(olderPath.fileSystemRepresentation, 20 * 1024 * 1024) == 0 &&
                   truncate(newerPath.fileSystemRepresentation, 20 * 1024 * 1024) == 0;
    NSCAssert(created, @"Could not create oversized cache entries");
    NSDate *olderDate = [NSDate dateWithTimeIntervalSinceNow:-31.0 * 24.0 * 60.0 * 60.0];
    NSDate *newerDate = [NSDate date];
    [files setAttributes:@{NSFileModificationDate: olderDate} ofItemAtPath:olderPath error:nil];
    [files setAttributes:@{NSFileModificationDate: newerDate} ofItemAtPath:newerPath error:nil];

    NSError *immutableError = nil;
    [files setAttributes:@{NSFileImmutable: @YES} ofItemAtPath:olderPath error:&immutableError];
    if (!immutableError) {
        dispatch_sync(cache.ioQueue, ^{
            [cache cleanDiskCache];
        });
    }

    NSError *unlockError = nil;
    [files setAttributes:@{NSFileImmutable: @NO} ofItemAtPath:olderPath error:&unlockError];
    BOOL keptOlder = [files fileExistsAtPath:olderPath];
    BOOL removedNewer = ![files fileExistsAtPath:newerPath];
    NSCAssert(!immutableError, @"Could not make the oldest cache file undeletable");
    NSCAssert(!unlockError, @"Could not unlock the oldest cache file");
    NSCAssert(keptOlder && removedNewer, @"Cleanup must retain failed expired removals and delete "
                                         @"the next entry to enforce the byte limit");
    NSCAssert([files removeItemAtPath:testDirectory error:nil],
              @"Could not remove cache cleanup test directory");
}

int main(void) {
    @autoreleasepool {
        testNonUIKitShareImage();
        testRenderSubscribers();
        testSettingsInvalidation();
        testSettingsCacheCleanupRetriesFailedRemoval();
        puts(
            "Share image pass-through, render subscribers and Settings cache invalidation passed.");
    }
    return 0;
}
