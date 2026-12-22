//
//  Fl0rkEngine.h
//  PEDINHIOS AIMLOCK · FL0RK CORE
//
//  Tầng engine: task port, đọc/ghi bộ nhớ tiến trình khác, gọi hàm từ xa
//  bằng thread_set_state, giải symbol Mach-O, toán chiếu world→screen,
//  và cấu hình sandbox qua fileport.
//
//  Nguyên tắc: mọi hàm trả về đúng những gì hệ thống trả lời.
//  Máy không cấp quyền thì trả lỗi kèm mã lỗi thật — không có số nào được bịa.
//

#import <Foundation/Foundation.h>
#import <mach/mach.h>
#import <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

NS_ASSUME_NONNULL_BEGIN

#pragma mark - Dò khả năng thật của máy

/// @{
///  @"pid"              : pid của app này
///  @"arch"             : kiến trúc đang chạy
///  @"attached"         : đã có task port chưa
///  @"target"           : pid đang giữ task port (0 = chưa)
///  @"has_task_for_pid" : có ký hiệu task_for_pid trong tiến trình này không
///  @"has_sandbox"      : có sandbox_extension_consume không
///  @"has_fileport"     : có fileport_makeport không
///  @"entitled"         : task_for_pid thử trên chính mình có qua không
///  @"note"             : câu giải thích đúng với kết quả trên
/// @}
NSDictionary<NSString *, id> *FLProbe(void);

#pragma mark - Task port

/// Mở task port cho 1 pid. Trả @{ @"ok": BOOL, @"pid": NSNumber, @"err": NSString, @"kr": NSNumber }
NSDictionary<NSString *, id> *FLAttach(NSNumber *pid);

/// Đóng task port đang giữ.
NSDictionary<NSString *, id> *FLDetach(void);

/// Task port đang giữ (MACH_PORT_NULL nếu chưa attach).
task_t FLTaskPort(void);

/// pid đang giữ (0 nếu chưa attach).
pid_t FLTargetPid(void);

#pragma mark - Bộ nhớ

/// Đọc bộ nhớ tiến trình đích. nil nếu chưa attach / lỗi / độ dài vô lý.
NSData *_Nullable FLReadMemory(NSNumber *address, NSNumber *length);

/// Đọc vào buffer có sẵn, trả số byte đọc được (0 = lỗi).
NSUInteger FLReadMemoryRaw(uint64_t address, void *buffer, NSUInteger length);

/// Ghi bộ nhớ. Trả @{ @"ok": BOOL, @"err": NSString, @"kr": NSNumber }
NSDictionary<NSString *, id> *FLWriteMemory(NSNumber *address, NSData *data);

/// Quét mẫu byte trong vùng nhớ. Trả mảng NSNumber (địa chỉ). Tối đa maxHits.
NSArray<NSNumber *> *FLScanPattern(NSNumber *start,
                                   NSNumber *length,
                                   NSData *pattern,
                                   NSNumber *maxHits);

#pragma mark - Gọi hàm từ xa

/// Gọi hàm trong tiến trình đích.
/// Cách làm giống App gốc: mach_vm_allocate → mach_vm_write (tham số + thunk BRK)
/// → thread_create_running với ARM_THREAD_STATE64 → chờ thread dừng ở thunk → đọc x0.
/// args tối đa 8 giá trị 64-bit (x0…x7).
/// Trả @{ @"ok": BOOL, @"ret": NSNumber, @"err": NSString, @"kr": NSNumber }
NSDictionary<NSString *, id> *FLRemoteCall(NSNumber *function, NSArray<NSNumber *> *args);

#pragma mark - Image & symbol

/// Danh sách image đã nạp trong tiến trình đích.
/// Mỗi phần tử: @{ @"name", @"path", @"base", @"slide", @"size" }
NSArray<NSDictionary<NSString *, id> *> *FLImages(void);

/// Giải 1 symbol trong 1 image (khớp theo tên cuối của đường dẫn hoặc chuỗi con).
/// Trả @{ @"ok": BOOL, @"addr": NSNumber, @"slide": NSNumber, @"via": NSString,
///        @"err": NSString }
NSDictionary<NSString *, id> *FLResolveSymbol(NSString *image, NSString *symbol);

#pragma mark - Toán chiếu (thuần, không cần quyền)

/// world → screen. matrix = 16 số (column-major, giống ma trận view của Unity/UE).
/// Trả @{ @"ok": BOOL, @"x": double, @"y": double, @"depth": double }
NSDictionary<NSString *, id> *FLProjectPoint(NSArray<NSNumber *> *world,
                                             NSArray<NSNumber *> *matrix,
                                             double width,
                                             double height);

/// Chọn mục tiêu trong danh sách đã chiếu.
/// entities: @[ @{ @"x", @"y", @"distance", @"health", @"knocked" } ]
/// mode 0 = đầu, 1 = ngực, 2 = gần tâm nhất; priority 0 = gần nhất, 1 = máu thấp nhất.
/// Trả index, -1 nếu không có ai hợp lệ.
NSInteger FLPickTarget(NSArray<NSDictionary<NSString *, id> *> *entities,
                       double centerX,
                       double centerY,
                       double fov,
                       NSInteger mode,
                       NSInteger priority,
                       double maxDistance,
                       BOOL ignoreKnocked);

/// Khoảng cách thật giữa 2 điểm 3D.
double FLDistance3D(NSArray<NSNumber *> *a, NSArray<NSNumber *> *b);

#pragma mark - Sandbox / fileport

/// Gọi sandbox_extension_consume trên 1 đường dẫn (token hoặc path tuỳ iOS).
/// Trả @{ @"ok": BOOL, @"handle": NSNumber, @"err": NSString, @"has_symbol": BOOL }
NSDictionary<NSString *, id> *FLSandboxConsume(NSString *path);

/// Nhả handle đã consume.
void FLSandboxRelease(NSInteger handle);

/// Biến 1 tệp thành mach port gửi được sang tiến trình khác (fileport).
/// Trả @{ @"ok": BOOL, @"port": NSNumber, @"fd": NSNumber, @"err": NSString }
NSDictionary<NSString *, id> *FLFilePort(NSString *path);

NS_ASSUME_NONNULL_END

#ifdef __cplusplus
}  /* extern "C" */
#endif
