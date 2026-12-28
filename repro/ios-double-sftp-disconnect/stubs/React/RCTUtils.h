#import <Foundation/Foundation.h>
static inline NSDictionary *RCTJSErrorFromNSError(NSError *e) { return @{@"message": e.localizedDescription ?: @""}; }
