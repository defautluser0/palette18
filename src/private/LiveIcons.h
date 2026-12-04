#import "IconRendering.h"

/// iOS 16 Clock uses metrics-scoped image sets and class-level hand colors.
/// Keep the metrics opaque: the runtime contract passes it by pointer and the
/// hook only forwards the buffer to the two verified native methods.
@interface SBHClockApplicationIconImageView : SBIconImageView
- (void)getMetrics:(void *)metrics;
- (void)applyMetrics:(const void *)metrics;
- (NSString *)currentNumberingSystem;
- (UIImage *)contentsImage;
- (UIImage *)squareContentsImage;
- (void)prepareForReuse;
- (void)setCurrentNumberingSystem:(NSString *)numberingSystem;
- (void)setIcon:(id)icon location:(NSString *)location animated:(BOOL)animated;
- (void)updateImageAnimated:(BOOL)animated;

- (void)updateAnimatingState;
- (void)updateUnanimated;

+ (id)imageSetForMetrics:(const void *)metrics;
+ (id)makeImageSetForMetrics:(const void *)metrics;
+ (NSString *)systemNumberingSystem;
+ (UIColor *)hoursMinutesHandColor;
+ (UIColor *)secondsHandColor;
@end

@interface CUIKDefaultIconGenerator : NSObject
- (CGImageRef)iconImageWithDateComponents:(NSDateComponents *)dateComponents
                                 calendar:(NSCalendar *)calendar
                                   format:(NSInteger)format
                                     size:(CGSize)size
                                    scale:(CGFloat)scale CF_RETURNS_RETAINED;
@property (nonatomic, readonly) CGSize canvasSize;
- (void)_drawIconInContext:(CGContextRef)context iconBase:(UIImage *)iconBase;
- (UIColor *)_colorForDayOfWeek;
- (UIColor *)_iconBlackColor;
- (UIColor *)_iconRedColor;
- (void)_drawDayNumber;
- (void)_drawDateName;
@end

@interface ISImageDescriptor : NSObject
+ (instancetype)imageDescriptorNamed:(NSString *)name;
@property (nonatomic) CGSize size;
@property (nonatomic) CGFloat scale;
@property (nonatomic) BOOL shouldApplyMask;
@end

@interface ISImage : NSObject
@property (nonatomic, readonly) CGImageRef CGImage;
@end

@interface ISIcon : NSObject
- (instancetype)initWithBundleIdentifier:(NSString *)identifier;
- (instancetype)initWithType:(NSString *)type;
- (ISImage *)imageForImageDescriptor:(ISImageDescriptor *)descriptor;
@end

@interface CUIKIcon : ISIcon
@property (nonatomic, readonly) NSDateComponents *dateComponents;
@property (nonatomic, readonly) NSCalendar *calendar;
@property (nonatomic, readonly) NSInteger format;
@property (nonatomic, readonly) id iconGenerator;
- (ISImage *)imageForImageDescriptor:(ISImageDescriptor *)descriptor;
@end

@interface SBCalendarIconImageProvider : NSObject
- (CUIKIcon *)preparedISIcon;
@end

@interface SBHCalendarApplicationIcon : SBIcon
@property (nonatomic, readonly) SBCalendarIconImageProvider *imageProvider;
@end
