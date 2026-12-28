// Minimal stand-in so RNSSHClient.m compiles without React Native.
#import <Foundation/Foundation.h>
typedef void (^RCTResponseSenderBlock)(NSArray *response);
@protocol RCTBridgeModule <NSObject>
@end
#define RCT_EXPORT_MODULE(name)
#define RCT_EXPORT_METHOD(method) - (void)method
