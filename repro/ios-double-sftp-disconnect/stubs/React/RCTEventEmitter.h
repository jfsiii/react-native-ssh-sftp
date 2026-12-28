#import <React/RCTBridgeModule.h>
@interface RCTEventEmitter : NSObject
- (void)sendEventWithName:(NSString *)name body:(id)body;
@end
