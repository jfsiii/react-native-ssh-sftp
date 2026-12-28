// Calls the native methods in the order src/sshclient.ts calls them.
//   sftp     connect, connectSFTP, upload, then disconnect() as 1.11.0 does it: disconnectSFTP + disconnect
//   native   same, but native disconnect only, as 1.10 did on iOS
//   control  a deliberate double shutdown, to prove the build reports one
#import "RNSSHClient.h"

@implementation RCTEventEmitter
- (void)sendEventWithName:(NSString *)name body:(id)body {}
@end

@interface RNSSHClient (Exported)
- (void)connectToHost:(NSString *)h port:(NSInteger)p withUsername:(NSString *)u passwordOrKey:(id)k withKey:(NSString *)key withCallback:(RCTResponseSenderBlock)cb;
- (void)connectSFTP:(NSString *)key withCallback:(RCTResponseSenderBlock)cb;
- (void)sftpUpload:(NSString *)f toPath:(NSString *)p withKey:(NSString *)key withCallback:(RCTResponseSenderBlock)cb;
- (void)disconnectSFTP:(NSString *)key;
- (void)disconnect:(NSString *)key;
@end

static void step(const char *name, void (^call)(RCTResponseSenderBlock)) {
    dispatch_semaphore_t done = dispatch_semaphore_create(0);
    __block NSArray *result;
    call(^(NSArray *r) { result = r; dispatch_semaphore_signal(done); });
    if (dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, 20 * NSEC_PER_SEC))) { fprintf(stderr, "%s: timed out\n", name); exit(2); }
    if (result.count && result[0] != [NSNull null]) { fprintf(stderr, "%s: %s\n", name, [[result description] UTF8String]); exit(2); }
    fprintf(stderr, "%s: ok\n", name);
}

int main(int argc, char **argv) {
    @autoreleasepool {
        setvbuf(stderr, NULL, _IONBF, 0);
        NSString *mode = argc > 1 ? @(argv[1]) : @"sftp";
        if ([mode isEqual:@"control"]) {
            NMSSHSession *s = [NMSSHSession connectToHost:@"127.0.0.1" port:2222 withUsername:@"tester"];
            [s authenticateByPassword:@"testpass"];
            LIBSSH2_SFTP *sftp = libssh2_sftp_init(s.rawSession);
            if (!sftp) { fprintf(stderr, "control: no sftp\n"); return 2; }
            libssh2_sftp_shutdown(sftp);
            fprintf(stderr, "control: second shutdown\n");
            libssh2_sftp_shutdown(sftp);
            fprintf(stderr, "control: NOT DETECTED\n");
            return 0;
        }
        NSString *file = [NSTemporaryDirectory() stringByAppendingPathComponent:@"rnssh-repro.txt"];
        [@"hello" writeToFile:file atomically:YES encoding:NSUTF8StringEncoding error:nil];
        RNSSHClient *m = [RNSSHClient new];
        NSString *key = @"k1";
        step("connectToHost", ^(RCTResponseSenderBlock cb) { [m connectToHost:@"127.0.0.1" port:2222 withUsername:@"tester" passwordOrKey:@"testpass" withKey:key withCallback:cb]; });
        step("connectSFTP", ^(RCTResponseSenderBlock cb) { [m connectSFTP:key withCallback:cb]; });
        step("sftpUpload", ^(RCTResponseSenderBlock cb) { [m sftpUpload:file toPath:@"/config" withKey:key withCallback:cb]; });
        if ([mode isEqual:@"sftp"]) { [m disconnectSFTP:key]; fprintf(stderr, "disconnectSFTP: returned\n"); }
        [m disconnect:key];
        fprintf(stderr, "disconnect: returned\n");
    }
    return 0;
}
