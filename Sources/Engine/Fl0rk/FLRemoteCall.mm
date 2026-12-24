//
//  FLRemoteCall.mm
//  PEDINHIOS AIMLOCK · FL0RK CORE
//
//  Task port + đọc/ghi bộ nhớ + gọi hàm từ xa + quét mẫu byte.
//
//  Không có bước nào tự nhận là "thành công" khi hệ thống từ chối:
//  mọi lỗi trả về kèm mã kern_return_t thật và câu của mach_error_string.
//

#import "Fl0rkEngine.h"

#import <mach/mach.h>
#import <mach/mach_vm.h>
#import <mach/thread_act.h>
#import <mach-o/dyld.h>
#import <dlfcn.h>
#import <string.h>
#import <unistd.h>
#import <sys/utsname.h>

#if defined(__arm64__)
#import <mach/arm/thread_status.h>
#endif

#pragma mark - Trạng thái

static task_t gTask = MACH_PORT_NULL;
static pid_t  gPid  = 0;

static kern_return_t FLVMWrite(task_t task,
                               mach_vm_address_t address,
                               const void *data,
                               mach_msg_type_number_t length) {
    return vm_write(task,
                    (vm_address_t)address,
                    (pointer_t)data,
                    length);
}

task_t FLTaskPort(void) { return gTask; }
pid_t  FLTargetPid(void) { return gPid; }

#pragma mark - Probe

NSDictionary<NSString *, id> *FLProbe(void) {
    NSMutableDictionary *d = [NSMutableDictionary dictionary];

    struct utsname u;
    NSString *arch = @"?";
    if (uname(&u) == 0) arch = [NSString stringWithUTF8String:u.machine] ?: @"?";
    d[@"arch"] = arch;
    d[@"pid"] = @(getpid());
    d[@"attached"] = @(gTask != MACH_PORT_NULL);
    d[@"target"] = @(gPid);

    void *tfpid  = dlsym(RTLD_DEFAULT, "task_for_pid");
    void *consume = dlsym(RTLD_DEFAULT, "sandbox_extension_consume");
    void *fport  = dlsym(RTLD_DEFAULT, "fileport_makeport");

    d[@"has_task_for_pid"] = @(tfpid != NULL);
    d[@"has_sandbox"] = @(consume != NULL);
    d[@"has_fileport"] = @(fport != NULL);

    // Thử task_for_pid trên chính mình: nếu qua thì ký tự quyền đang mở.
    mach_port_t selfPort = MACH_PORT_NULL;
    kern_return_t kr = task_for_pid(mach_task_self(), getpid(), &selfPort);
    BOOL entitled = (kr == KERN_SUCCESS && selfPort != MACH_PORT_NULL);
    if (selfPort != MACH_PORT_NULL) mach_port_deallocate(mach_task_self(), selfPort);
    d[@"entitled"] = @(entitled);
    d[@"kr"] = @(kr);

    NSString *note;
    if (entitled) {
        note = @"task_for_pid mở được trên máy này — tầng đọc/ghi bộ nhớ dùng được thật.";
    } else if (tfpid == NULL) {
        note = @"iOS không xuất task_for_pid cho app thường — tầng bộ nhớ phải chạy trong môi trường có quyền.";
    } else {
        note = [NSString stringWithFormat:@"task_for_pid bị từ chối (mã %d: %s). Đây là chặn của iOS, không phải app hỏng.",
                kr, mach_error_string(kr)];
    }
    d[@"note"] = note;

    return d;
}

#pragma mark - Attach / detach

NSDictionary<NSString *, id> *FLAttach(NSNumber *pid) {
    if (pid == nil || pid.intValue <= 0) {
        return @{ @"ok": @NO, @"pid": @0, @"err": @"pid không hợp lệ", @"kr": @(-1) };
    }
    mach_port_t port = MACH_PORT_NULL;
    kern_return_t kr = task_for_pid(mach_task_self(), pid.intValue, &port);
    if (kr != KERN_SUCCESS || port == MACH_PORT_NULL) {
        NSString *err = [NSString stringWithFormat:@"task_for_pid(%d) → %d (%s)",
                         pid.intValue, kr, mach_error_string(kr)];
        return @{ @"ok": @NO, @"pid": pid, @"err": err, @"kr": @(kr) };
    }
    if (gTask != MACH_PORT_NULL) {
        mach_port_deallocate(mach_task_self(), gTask);
        gTask = MACH_PORT_NULL;
    }
    gTask = port;
    gPid = pid.intValue;
    return @{ @"ok": @YES, @"pid": pid, @"err": @"", @"kr": @(KERN_SUCCESS) };
}

NSDictionary<NSString *, id> *FLDetach(void) {
    if (gTask != MACH_PORT_NULL) {
        mach_port_deallocate(mach_task_self(), gTask);
        gTask = MACH_PORT_NULL;
    }
    gPid = 0;
    return @{ @"ok": @YES, @"err": @"" };
}

#pragma mark - Đọc / ghi

NSData *FLReadMemory(NSNumber *address, NSNumber *length) {
    if (gTask == MACH_PORT_NULL) return nil;
    uint64_t addr = address.unsignedLongLongValue;
    uint64_t len  = length.unsignedLongLongValue;
    if (addr == 0 || len == 0 || len > (8ULL << 20)) return nil;

    void *buf = malloc((size_t)len);
    if (buf == NULL) return nil;

    mach_vm_size_t got = 0;
    kern_return_t kr = mach_vm_read_overwrite(gTask,
                                              (mach_vm_address_t)addr,
                                              (mach_vm_size_t)len,
                                              (mach_vm_address_t)(uintptr_t)buf,
                                              &got);
    if (kr != KERN_SUCCESS || got == 0) {
        free(buf);
        return nil;
    }
    return [NSData dataWithBytesNoCopy:buf length:(NSUInteger)got freeWhenDone:YES];
}

NSUInteger FLReadMemoryRaw(uint64_t address, void *buffer, NSUInteger length) {
    if (gTask == MACH_PORT_NULL || address == 0 || buffer == NULL || length == 0) return 0;
    mach_vm_size_t got = 0;
    kern_return_t kr = mach_vm_read_overwrite(gTask,
                                              (mach_vm_address_t)address,
                                              (mach_vm_size_t)length,
                                              (mach_vm_address_t)(uintptr_t)buffer,
                                              &got);
    if (kr != KERN_SUCCESS) return 0;
    return (NSUInteger)got;
}

NSDictionary<NSString *, id> *FLWriteMemory(NSNumber *address, NSData *data) {
    if (gTask == MACH_PORT_NULL) {
        return @{ @"ok": @NO, @"err": @"chưa attach task port", @"kr": @(KERN_INVALID_ARGUMENT) };
    }
    if (data.length == 0 || data.length > (4ULL << 20)) {
        return @{ @"ok": @NO, @"err": @"độ dài ghi không hợp lệ", @"kr": @(KERN_INVALID_ARGUMENT) };
    }
    kern_return_t kr = FLVMWrite(gTask,
                                 (mach_vm_address_t)address.unsignedLongLongValue,
                                 data.bytes,
                                 (mach_msg_type_number_t)data.length);
    if (kr != KERN_SUCCESS) {
        return @{ @"ok": @NO,
                  @"err": [NSString stringWithFormat:@"vm_write → %d (%s)", kr, mach_error_string(kr)],
                  @"kr": @(kr) };
    }
    return @{ @"ok": @YES, @"err": @"", @"kr": @(KERN_SUCCESS) };
}

#pragma mark - Quét mẫu byte

NSArray<NSNumber *> *FLScanPattern(NSNumber *start, NSNumber *length, NSData *pattern, NSNumber *maxHits) {
    if (gTask == MACH_PORT_NULL) return @[];
    if (pattern.length == 0) return @[];

    uint64_t base = start.unsignedLongLongValue;
    uint64_t len  = length.unsignedLongLongValue;
    NSUInteger cap = maxHits.unsignedIntegerValue ?: 64;
    if (cap > 4096) cap = 4096;

    const NSUInteger chunk = 1 << 20;
    const NSUInteger overlap = pattern.length > 1 ? pattern.length - 1 : 0;

    NSMutableArray<NSNumber *> *hits = [NSMutableArray array];
    NSMutableData *buffer = [NSMutableData dataWithLength:chunk + overlap];
    if (buffer.length == 0) return @[];

    uint64_t done = 0;
    while (done < len && hits.count < cap) {
        NSUInteger want = (NSUInteger)MIN((uint64_t)chunk, len - done);
        NSUInteger got = FLReadMemoryRaw(base + done, buffer.mutableBytes, want);
        if (got == 0) break;
        if (got < pattern.length) break;

        const uint8_t *hay = (const uint8_t *)buffer.bytes;
        const uint8_t *needle = (const uint8_t *)pattern.bytes;
        NSUInteger span = got;
        for (NSUInteger i = 0; i + pattern.length <= span; i++) {
            if (hay[i] == needle[0] && memcmp(hay + i, needle, pattern.length) == 0) {
                [hits addObject:@(base + done + i)];
                if (hits.count >= cap) break;
            }
        }
        done += got;
        if (got < want) break;
    }
    return hits;
}

#pragma mark - Gọi hàm từ xa

#if defined(__arm64__)

/// Thunk dừng thread: BRK #1. Sau khi hàm đích trả về, LR trỏ vào đây,
/// thread dừng lại và ta đọc được x0 = giá trị trả về.
/// thread_create_running là API riêng của kernel: có máy mở, có máy không.
/// Tra qua dlsym để bản build không vỡ liên kết và báo đúng khi hệ thống không cho.
typedef kern_return_t (*FLThreadCreateRunningFn)(thread_act_t target_act,
                                                 thread_state_flavor_t flavor,
                                                 thread_state_t new_state,
                                                 mach_msg_type_number_t new_state_count,
                                                 thread_act_t *new_thread);

static FLThreadCreateRunningFn FLThreadCreateRunning(void) {
    static FLThreadCreateRunningFn fn = NULL;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        fn = (FLThreadCreateRunningFn)dlsym(RTLD_DEFAULT, "thread_create_running");
    });
    return fn;
}

static const uint32_t kFLBreakpoint = 0xD4200020;
static const mach_vm_size_t kFLStackSize = 0x4000;

NSDictionary<NSString *, id> *FLRemoteCall(NSNumber *function, NSArray<NSNumber *> *args) {
    if (gTask == MACH_PORT_NULL) {
        return @{ @"ok": @NO, @"ret": @0, @"err": @"chưa attach task port", @"kr": @(KERN_INVALID_ARGUMENT) };
    }
    uint64_t fn = function.unsignedLongLongValue;
    if (fn == 0) {
        return @{ @"ok": @NO, @"ret": @0, @"err": @"địa chỉ hàm bằng 0", @"kr": @(KERN_INVALID_ARGUMENT) };
    }

    mach_vm_address_t remote = 0;
    kern_return_t kr = mach_vm_allocate(gTask, &remote, kFLStackSize, VM_FLAGS_ANYWHERE);
    if (kr != KERN_SUCCESS) {
        return @{ @"ok": @NO, @"ret": @0,
                  @"err": [NSString stringWithFormat:@"mach_vm_allocate → %d (%s)", kr, mach_error_string(kr)],
                  @"kr": @(kr) };
    }

    // Đặt thunk BRK ở cuối vùng cấp phát.
    mach_vm_address_t thunk = remote + kFLStackSize - 16;
    kr = FLVMWrite(gTask, thunk, &kFLBreakpoint, sizeof(kFLBreakpoint));

    // Stack riêng cho lời gọi, canh 16 byte như ABI yêu cầu.
    mach_vm_address_t sp = (remote + (kFLStackSize / 2)) & ~0xFULL;

    NSDictionary *result = nil;

    if (kr == KERN_SUCCESS) {
        arm_thread_state64_t state;
        memset(&state, 0, sizeof(state));

        NSUInteger n = MIN(args.count, (NSUInteger)8);
        for (NSUInteger i = 0; i < n; i++) {
            state.__x[i] = args[i].unsignedLongLongValue;
        }
        // Tham số thứ 9 trở đi đi qua stack (ABI arm64).
        if (args.count > 8) {
            uint64_t extra[8] = {0};
            NSUInteger m = MIN(args.count - 8, (NSUInteger)8);
            for (NSUInteger i = 0; i < m; i++) extra[i] = args[8 + i].unsignedLongLongValue;
            FLVMWrite(gTask, sp, extra, (mach_msg_type_number_t)(m * sizeof(uint64_t)));
        }

        state.__pc = fn;
        state.__lr = thunk;
        state.__sp = sp;
        state.__cpsr = 0;
        state.__fp = 0;

        thread_t thread = MACH_PORT_NULL;
        mach_msg_type_number_t count = ARM_THREAD_STATE64_COUNT;
        FLThreadCreateRunningFn create = FLThreadCreateRunning();
        if (create == NULL) {
            mach_vm_deallocate(gTask, remote, kFLStackSize);
            return @{ @"ok": @NO, @"ret": @0,
                      @"err": @"máy này không xuất thread_create_running — không tạo được thread để gọi hàm",
                      @"kr": @(KERN_NOT_SUPPORTED) };
        }
        kr = create(gTask,
                    ARM_THREAD_STATE64,
                    (thread_state_t)&state,
                    count,
                    &thread);

        if (kr != KERN_SUCCESS) {
            result = @{ @"ok": @NO, @"ret": @0,
                        @"err": [NSString stringWithFormat:@"thread_create_running → %d (%s)",
                                 kr, mach_error_string(kr)],
                        @"kr": @(kr) };
        } else {
            uint64_t ret = 0;
            BOOL stopped = NO;

            for (int i = 0; i < 400; i++) {   // ~2 giây
                usleep(5000);
                arm_thread_state64_t st;
                mach_msg_type_number_t c2 = ARM_THREAD_STATE64_COUNT;
                kern_return_t g = thread_get_state(thread, ARM_THREAD_STATE64, (thread_state_t)&st, &c2);
                if (g != KERN_SUCCESS) break;
                if (st.__pc == thunk) {
                    ret = st.__x[0];
                    stopped = YES;
                    break;
                }
            }

            thread_terminate(thread);
            mach_port_deallocate(mach_task_self(), thread);

            if (stopped) {
                result = @{ @"ok": @YES, @"ret": @(ret), @"err": @"", @"kr": @(KERN_SUCCESS) };
            } else {
                result = @{ @"ok": @NO, @"ret": @0,
                            @"err": @"thread không dừng ở thunk trong 2 giây (hàm chưa trả về hoặc crash)",
                            @"kr": @(KERN_FAILURE) };
            }
        }
    } else {
        result = @{ @"ok": @NO, @"ret": @0,
                    @"err": [NSString stringWithFormat:@"vm_write thunk → %d (%s)", kr, mach_error_string(kr)],
                    @"kr": @(kr) };
    }

    mach_vm_deallocate(gTask, remote, kFLStackSize);
    return result ?: @{ @"ok": @NO, @"ret": @0, @"err": @"không rõ lỗi", @"kr": @(-1) };
}

#else

NSDictionary<NSString *, id> *FLRemoteCall(NSNumber *function, NSArray<NSNumber *> *args) {
    (void)function; (void)args;
    return @{ @"ok": @NO, @"ret": @0,
              @"err": @"gọi hàm từ xa chỉ dựng cho arm64 — bản này build cho kiến trúc khác",
              @"kr": @(KERN_NOT_SUPPORTED) };
}

#endif
