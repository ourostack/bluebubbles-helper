// Loads a built BlueBubblesHelper.dylib outside Messages, points its socket at a made-up server, and prints every command it acts on.
// Nothing here can send: the two places the helper reaches Messages from (getChat, sendMessage) are replaced before it connects.
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <dlfcn.h>
static int port;
static void say(NSString *s) { printf("%s\n", s.UTF8String); fflush(stdout); }
@interface FakeChat : NSObject @end
@implementation FakeChat
- (void)setLocalUserIsTyping:(BOOL)on { say(on ? @"typing-on" : @"typing-off"); }
@end
@interface NSObject (Helper)
+ (id)sharedInstance; - (void)initializeNetworkController; - (void)sendMessage:(NSDictionary *)d;
- (BOOL)connectToHost:(NSString *)h onPort:(uint16_t)p withTimeout:(NSTimeInterval)t error:(NSError **)e;
@end
static void replace(Class c, NSString *sel, id block) {
    Method m = class_getInstanceMethod(c, NSSelectorFromString(sel));
    if (!m) { say([@"NO METHOD " stringByAppendingString:sel]); exit(2); }
    method_setImplementation(m, imp_implementationWithBlock(block));
}
int main(int argc, char **argv) { @autoreleasepool {
    if (!dlopen(argv[1], RTLD_NOW)) { printf("LOAD %s\n", dlerror()); return 2; }
    port = atoi(argv[2]);
    Class h = NSClassFromString(@"BlueBubblesHelper"), n = NSClassFromString(@"NetworkController");
    FakeChat *chat = [FakeChat new];
    replace(object_getClass(h), @"getChat::", ^id(id s, NSString *g, NSString *t) { return chat; });
    replace(object_getClass(h), @"sendMessage:transfers:attributedString:transaction:", ^(id s, NSDictionary *d, NSArray *t, id a, NSString *tx) {
        say([@"send " stringByAppendingString:[d[@"message"] length] > 60 ? [NSString stringWithFormat:@"%lu chars", (unsigned long)[d[@"message"] length]] : d[@"message"]]);
        [[n sharedInstance] sendMessage:@{@"transactionId": tx, @"identifier": @"made-up"}];
    });
    replace(NSClassFromString(@"GCDAsyncSocket"), @"connectToHost:onPort:error:", ^BOOL(id s, NSString *host, uint16_t p, NSError **e) {
        return [s connectToHost:@"127.0.0.1" onPort:(uint16_t)port withTimeout:-1 error:e];
    });
    [[h sharedInstance] initializeNetworkController];
    [[NSRunLoop mainRunLoop] run];
} return 0; }
