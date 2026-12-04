#import <UIKit/UIKit.h>

#import "../../icons/P18IconRenderer.h"

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, P18CalendarCapturePass) {
    P18CalendarCapturePassNone,
    P18CalendarCapturePassDark,
    P18CalendarCapturePassTintable,
};

/// Changes the capture pass for the current thread and returns its previous value.
FOUNDATION_EXPORT P18CalendarCapturePass
P18CalendarSetCapturePass(P18CalendarCapturePass capturePass);
FOUNDATION_EXPORT P18CalendarCapturePass P18CalendarCurrentCapturePass(void);

FOUNDATION_EXPORT BOOL P18CalendarHasRecipeForSource(UIImage *source);

/// Draws the appearance-specific background into the active native generator
/// context. The hook then invokes CUIK's original day-number and date-name draws.
FOUNDATION_EXPORT BOOL P18CalendarDrawBackground(CGContextRef context, CGSize size,
                                                 P18CalendarCapturePass capturePass);

/// Records the native Calendar recipe without doing any additional image work.
/// `source` is the unmodified image returned by CUIK's original generator.
FOUNDATION_EXPORT void P18RememberCalendarRecipe(CGImageRef source,
                                                 NSDateComponents *dateComponents,
                                                 NSCalendar *calendar, NSInteger format,
                                                 CGSize size, CGFloat scale, Class generatorClass);

/// Returns a cached appearance immediately, or nil while lazy preparation/rendering
/// runs on a serial background queue. A successful asynchronous result invokes
/// `completion` on the main queue; failures leave future requests able to retry.
FOUNDATION_EXPORT UIImage *_Nullable P18CalendarImageForSource(
    UIImage *source, P18IconImageStyle style, UIColor *_Nullable tint, NSString *consumerKey,
    dispatch_block_t _Nullable completion);

/// Prepares the exact variant from an icon-preview worker before publication.
FOUNDATION_EXPORT UIImage *_Nullable P18PrepareCalendarAppearance(UIImage *source,
                                                                  P18IconImageStyle style,
                                                                  UIColor *tint);

NS_ASSUME_NONNULL_END
