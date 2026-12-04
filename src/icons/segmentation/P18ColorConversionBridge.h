#import <Foundation/Foundation.h>

#import <stdbool.h>
#import <stddef.h>
#import <stdint.h>

NS_ASSUME_NONNULL_BEGIN

typedef uint32_t (*P18RandomValueCallback)(uint32_t *seed, void *context);

/// `samples` contains three normalized float components per representative RGB sample.
/// Returns false for invalid input; valid output weights sum to the native target luminance.
FOUNDATION_EXPORT bool P18ChooseBiasedGrayscaleWeights(const float *samples, size_t sampleCount,
                                                       P18RandomValueCallback _Nullable randomValue,
                                                       void *_Nullable context,
                                                       float weights[_Nonnull 3]);

NS_ASSUME_NONNULL_END
