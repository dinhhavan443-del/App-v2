//
//  FLSandbox.mm
//  PEDINHIOS AIMLOCK · FL0RK CORE
//
//  Cấu hình sandbox qua sandbox_extension_consume và chuyển tệp thành mach port
//  (fileport) — đúng cơ chế App gốc dùng để đưa cấu hình DNS vào tiến trình game.
//
//  Cả hai API đều là private: có máy có ký hiệu, có máy không.
//  Không có ký hiệu thì trả has_symbol = NO và nói thẳng, không giả vờ đã ăn.
//

#import "Fl0rkEngine.h"

#import <dlfcn.h>
#import <unistd.h>
#import <fcntl.h>
#import <errno.h>
#import <string.h>

typedef int64_t (*FLConsumeFn)(const char *);
typedef int     (*FLReleaseFn)(int64_t);
typedef int     (*FLMakePortFn)(int, mach_port_t *);

NSDictionary<NSString *, id> *FLSandboxConsume(NSString *path) {
    if (path.length == 0) {
        return @{ @"ok": @NO, @"handle": @0, @"has_symbol": @NO, @"err": @"chuỗi rỗng" };
    }

    void *sym = dlsym(RTLD_DEFAULT, "sandbox_extension_consume");
    if (sym == NULL) {
        return @{ @"ok": @NO, @"handle": @0, @"has_symbol": @NO,
                  @"err": @"iOS không xuất sandbox_extension_consume cho tiến trình này" };
    }

    FLConsumeFn fn = (FLConsumeFn)sym;
    int64_t handle = fn(path.UTF8String);
    if (handle < 0) {
        return @{ @"ok": @NO, @"handle": @0, @"has_symbol": @YES,
                  @"err": [NSString stringWithFormat:
                           @"sandbox_extension_consume trả %lld (errno %d: %s)",
                           handle, errno, strerror(errno)] };
    }
    return @{ @"ok": @YES, @"handle": @(handle), @"has_symbol": @YES, @"err": @"" };
}

void FLSandboxRelease(NSInteger handle) {
    if (handle <= 0) return;
    void *sym = dlsym(RTLD_DEFAULT, "sandbox_extension_release");
    if (sym == NULL) return;
    FLReleaseFn fn = (FLReleaseFn)sym;
    fn((int64_t)handle);
}

NSDictionary<NSString *, id> *FLFilePort(NSString *path) {
    if (path.length == 0) {
        return @{ @"ok": @NO, @"port": @0, @"fd": @0, @"err": @"đường dẫn rỗng" };
    }

    void *sym = dlsym(RTLD_DEFAULT, "fileport_makeport");
    if (sym == NULL) {
        return @{ @"ok": @NO, @"port": @0, @"fd": @0,
                  @"err": @"iOS không xuất fileport_makeport cho tiến trình này" };
    }

    int fd = open(path.fileSystemRepresentation, O_RDONLY);
    if (fd < 0) {
        return @{ @"ok": @NO, @"port": @0, @"fd": @0,
                  @"err": [NSString stringWithFormat:@"mở tệp lỗi (errno %d: %s)",
                           errno, strerror(errno)] };
    }

    mach_port_t port = MACH_PORT_NULL;
    FLMakePortFn fn = (FLMakePortFn)sym;
    int rc = fn(fd, &port);
    close(fd);

    if (rc != 0 || port == MACH_PORT_NULL) {
        return @{ @"ok": @NO, @"port": @0, @"fd": @0,
                  @"err": [NSString stringWithFormat:@"fileport_makeport trả %d (errno %d: %s)",
                           rc, errno, strerror(errno)] };
    }

    return @{ @"ok": @YES, @"port": @((uint64_t)port), @"fd": @0, @"err": @"" };
}
