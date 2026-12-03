#import <Foundation/Foundation.h>
#import "AimBridge.h"

@implementation AimBridge {
    NSDictionary *_config;
    NSTimeInterval _lastRead;
    dispatch_queue_t _q;
}

+ (instancetype)shared {
    static AimBridge *s;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ s = [AimBridge new]; });
    return s;
}

- (instancetype)init {
    if ((self = [super init])) {
        _q = dispatch_queue_create("pedinhios.aim.bridge", DISPATCH_QUEUE_SERIAL);
        _config = @{};
        _lastRead = 0;
        [self startReader];
    }
    return self;
}

// Payload đọc file trong chính container của game — không cần quyền của app kia.
static NSString *configPath(void) {
    NSString *base = NSHomeDirectory();
    return [[base stringByAppendingPathComponent:@"Documents/Pedinhios"] stringByAppendingPathComponent:@"aimlock.json"];
}
static NSString *heartbeatPath(void) {
    NSString *base = NSHomeDirectory();
    return [[base stringByAppendingPathComponent:@"Documents/Pedinhios"] stringByAppendingPathComponent:@"heartbeat.json"];
}

- (void)startReader {
    dispatch_source_t timer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, _q);
    dispatch_source_set_timer(timer, dispatch_time(DISPATCH_TIME_NOW, 0),
                              1ull * NSEC_PER_SEC, 200ull * NSEC_PER_MSEC);
    __weak typeof(self) weakSelf = self;
    dispatch_source_set_event_handler(timer, ^{
        [weakSelf reload];
    });
    dispatch_resume(timer);
}

- (void)reload {
    NSData *data = [NSData dataWithContentsOfFile:configPath()];
    if (!data) return;
    NSError *err = nil;
    id obj = [NSJSONSerialization JSONObjectWithData:data options:0 error:&err];
    if ([obj isKindOfClass:[NSDictionary class]] && !err) {
        _config = obj;
        _lastRead = [NSDate date].timeIntervalSince1970;
    }
}

- (NSDictionary *)readConfig { return _config ?: @{}; }

- (BOOL)isActive {
    NSNumber *armed = _config[@"armed"];
    return armed.boolValue;
}

- (BOOL)matchRunning { return NO; }
- (NSString *)gameVersion {
    return [[NSBundle mainBundle] objectForInfoDictionaryKey:@"CFBundleShortVersionString"] ?: @"";
}

- (void)writeHeartbeat:(NSDictionary *)hb {
    NSMutableDictionary *out = [hb mutableCopy] ?: [NSMutableDictionary dictionary];
    out[@"updatedAt"] = @([[NSDate date] timeIntervalSince1970]);
    out[@"gameVersion"] = [self gameVersion];
    out[@"alive"] = @YES;

    NSString *dir = [configPath() stringByDeletingLastPathComponent];
    [[NSFileManager defaultManager] createDirectoryAtPath:dir
                              withIntermediateDirectories:YES attributes:nil error:nil];
    NSData *data = [NSJSONSerialization dataWithJSONObject:out options:0 error:nil];
    [data writeToFile:heartbeatPath() atomically:YES];
}

@end
