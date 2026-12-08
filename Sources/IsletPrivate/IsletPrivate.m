#import "IsletPrivate.h"
#import <objc/runtime.h>

BOOL IsletVirtualDisplayAvailable(void) {
    return objc_getClass("CGVirtualDisplay") != nil && objc_getClass("CGVirtualDisplayDescriptor") != nil;
}
