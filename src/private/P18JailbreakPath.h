#import <Foundation/Foundation.h>
#import <TargetConditionals.h>

#if defined(THEOS_PACKAGE_SCHEME_ROOTHIDE)
#import <roothide.h>
#elif !TARGET_OS_MACCATALYST
#import <rootless.h>
#endif

static inline NSString *P18JailbreakPath(NSString *path) {
#if defined(THEOS_PACKAGE_SCHEME_ROOTHIDE)
    return jbroot(path);
#elif TARGET_OS_MACCATALYST
    return path;
#else
    return ROOT_PATH_NS_VAR(path);
#endif
}
