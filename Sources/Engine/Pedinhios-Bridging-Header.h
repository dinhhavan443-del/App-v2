#import <Foundation/Foundation.h>
#import <zlib.h>

NS_ASSUME_NONNULL_BEGIN

/// Trả về @{ @"state": @"installed" | @"notInstalled" | @"unavailable", @"via": NSString }
/// Chỉ gọi API private của Objective-C runtime, không chạy gì lạ.
NSDictionary *PDInstallProbe(NSString *bundleID, NSString *selfBundleID);

/// Đường dẫn container dữ liệu của app khác, nil nếu iOS không cho.
NSString *_Nullable PDContainerPath(NSString *bundleID);

/// Dò container bằng nhiều API khác nhau. Mỗi phần tử:
/// @{ @"name": NSString, @"ok": NSNumber, @"detail": NSString, @"path": NSString }
NSArray<NSDictionary *> *PDContainerProbeAll(NSString *bundleID);

NS_ASSUME_NONNULL_END
