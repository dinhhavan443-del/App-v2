//
//  ObjCProbe.m
//  PEDINHIOS AIMLOCK
//
//  Cầu nối Objective-C cho vài API private (LSApplicationWorkspace).
//  Mục đích: hỏi iOS "app này có trên máy không" và "container của nó ở đâu".
//  Nếu iOS không cho, hàm trả "unavailable"/nil — Swift sẽ hiển thị "KHÔNG XÁC ĐỊNH".
//

#import <Foundation/Foundation.h>
#import <objc/message.h>

static id PDWorkspace(void) {
    Class cls = NSClassFromString(@"LSApplicationWorkspace");
    if (!cls) { return nil; }
    SEL sel = NSSelectorFromString(@"defaultWorkspace");
    if (![cls respondsToSelector:sel]) { return nil; }
    return ((id (*)(id, SEL))objc_msgSend)((id)cls, sel);
}

static id PDProxy(id workspace, NSString *bundleID) {
    SEL sel = NSSelectorFromString(@"applicationProxyForIdentifier:");
    if (![workspace respondsToSelector:sel]) { return nil; }
    return ((id (*)(id, SEL, id))objc_msgSend)(workspace, sel, bundleID);
}

NSDictionary *PDInstallProbe(NSString *bundleID, NSString *selfBundleID) {
    id ws = PDWorkspace();
    if (!ws) {
        return @{ @"state": @"unavailable", @"via": @"LSApplicationWorkspace" };
    }

    // Hiệu chuẩn: nếu API không nhận ra chính app này thì nó không đáng tin.
    id selfProxy = PDProxy(ws, selfBundleID ?: @"");
    if (!selfProxy) {
        return @{ @"state": @"unavailable", @"via": @"LSApplicationWorkspace" };
    }

    id proxy = PDProxy(ws, bundleID);
    return @{
        @"state": proxy ? @"installed" : @"notInstalled",
        @"via": @"LSApplicationWorkspace"
    };
}

NSString *PDContainerPath(NSString *bundleID) {
    id ws = PDWorkspace();
    if (!ws) { return nil; }
    id proxy = PDProxy(ws, bundleID);
    if (!proxy) { return nil; }

    NSArray<NSString *> *names = @[ @"dataContainerURL", @"containerURL" ];
    for (NSString *name in names) {
        SEL sel = NSSelectorFromString(name);
        if (![proxy respondsToSelector:sel]) { continue; }
        id value = ((id (*)(id, SEL))objc_msgSend)(proxy, sel);
        if ([value isKindOfClass:[NSURL class]]) {
            return [(NSURL *)value path];
        }
        if ([value isKindOfClass:[NSString class]]) {
            return (NSString *)value;
        }
    }
    return nil;
}

#pragma mark - Dò container đa chiến lược

/// Trả về mảng @{ @"name", @"ok", @"detail", @"path" } cho từng chiến lược.
/// Không chiến lược nào tự nhận "thành công": chỉ báo đúng cái iOS trả về.
NSArray<NSDictionary *> *PDContainerProbeAll(NSString *bundleID) {
    NSMutableArray<NSDictionary *> *out = [NSMutableArray arrayWithCapacity:2];

    // ---- 1. LSApplicationProxy ------------------------------------------------
    NSString *lsPath = nil;
    NSString *lsDetail = @"Chưa chạy.";
    @try {
        id ws = PDWorkspace();
        if (!ws) {
            lsDetail = @"LSApplicationWorkspace không có trên build này.";
        } else {
            id proxy = PDProxy(ws, bundleID);
            if (!proxy) {
                lsDetail = @"Không lấy được applicationProxy cho bundle id này.";
            } else {
                for (NSString *name in @[ @"dataContainerURL", @"containerURL" ]) {
                    SEL sel = NSSelectorFromString(name);
                    if (![proxy respondsToSelector:sel]) { continue; }
                    id value = ((id (*)(id, SEL))objc_msgSend)(proxy, sel);
                    if ([value isKindOfClass:[NSURL class]]) {
                        lsPath = [(NSURL *)value path];
                    } else if ([value isKindOfClass:[NSString class]]) {
                        lsPath = (NSString *)value;
                    }
                    if (lsPath.length > 0) { break; }
                }
                lsDetail = lsPath.length > 0
                    ? @"iOS trả về đường dẫn container."
                    : @"iOS trả về nil — thiếu entitlement đọc container app khác.";
            }
        }
    } @catch (NSException *e) {
        lsDetail = [NSString stringWithFormat:@"Lỗi khi gọi proxy: %@", e.reason ?: @"?"];
    }
    [out addObject:@{
        @"name": @"LSApplicationProxy",
        @"ok": @(lsPath.length > 0),
        @"detail": lsDetail,
        @"path": lsPath ?: @""
    }];

    // ---- 2. MobileContainerManager -------------------------------------------
    NSString *mcmPath = nil;
    NSString *mcmDetail = @"Chưa chạy.";
    @try {
        Class cls = NSClassFromString(@"MCMAppDataContainer");
        if (!cls) { cls = NSClassFromString(@"MCMAppContainer"); }

        if (!cls) {
            mcmDetail = @"Build này không có class MCM trong runtime.";
        } else {
            SEL sel4 = NSSelectorFromString(@"containerWithIdentifier:createIfNecessary:existed:error:");
            SEL sel3 = NSSelectorFromString(@"containerWithIdentifier:createIfNecessary:error:");
            id container = nil;

            if ([cls respondsToSelector:sel4]) {
                BOOL existed = NO;
                NSError *err = nil;
                container = ((id (*)(id, SEL, id, BOOL, BOOL *, NSError **))objc_msgSend)(
                    (id)cls, sel4, bundleID, NO, &existed, &err);
                mcmDetail = container ? @"MCM trả về container."
                                      : [NSString stringWithFormat:@"MCM trả nil (%@).",
                                         err.localizedDescription ?: @"không nêu lỗi"];
            } else if ([cls respondsToSelector:sel3]) {
                NSError *err = nil;
                container = ((id (*)(id, SEL, id, BOOL, NSError **))objc_msgSend)(
                    (id)cls, sel3, bundleID, NO, &err);
                mcmDetail = container ? @"MCM trả về container."
                                      : [NSString stringWithFormat:@"MCM trả nil (%@).",
                                         err.localizedDescription ?: @"không nêu lỗi"];
            } else {
                mcmDetail = @"Class MCM không có selector containerWithIdentifier…";
            }

            if (container) {
                SEL pathSel = NSSelectorFromString(@"path");
                if ([container respondsToSelector:pathSel]) {
                    id value = ((id (*)(id, SEL))objc_msgSend)(container, pathSel);
                    if ([value isKindOfClass:[NSString class]]) { mcmPath = (NSString *)value; }
                }
                mcmDetail = mcmPath.length > 0 ? @"Lấy được container qua MCM."
                                               : @"Lấy được container nhưng không đọc được path.";
            }
        }
    } @catch (NSException *e) {
        mcmDetail = [NSString stringWithFormat:@"Lỗi khi gọi MCM: %@", e.reason ?: @"?"];
    }
    [out addObject:@{
        @"name": @"MobileContainerManager",
        @"ok": @(mcmPath.length > 0),
        @"detail": mcmDetail,
        @"path": mcmPath ?: @""
    }];

    return out;
}

#pragma mark - Liệt kê toàn bộ app đã cài

/// Trả về một mục cho mỗi app iOS kể cho biết:
/// @{ @"bundleID", @"name", @"container", @"bundlePath" }
/// Khi thiếu entitlement, `container` sẽ là @"" — app hiển thị đúng như vậy.
NSArray<NSDictionary *> *PDEnumerateApps(void) {
    NSMutableArray<NSDictionary *> *out = [NSMutableArray array];

    @try {
        id ws = PDWorkspace();
        if (!ws) { return out; }

        SEL allSel = NSSelectorFromString(@"allInstalledApplications");
        if (![ws respondsToSelector:allSel]) { return out; }

        id raw = ((id (*)(id, SEL))objc_msgSend)((id)ws, allSel);
        if (![raw isKindOfClass:[NSArray class]]) { return out; }

        for (id proxy in (NSArray *)raw) {
            NSString *bid = nil;

            SEL idSel = NSSelectorFromString(@"applicationIdentifier");
            if ([proxy respondsToSelector:idSel]) {
                id v = ((id (*)(id, SEL))objc_msgSend)(proxy, idSel);
                if ([v isKindOfClass:[NSString class]]) { bid = (NSString *)v; }
            }
            if (bid.length == 0) { continue; }

            NSString *name = nil;
            SEL nameSel = NSSelectorFromString(@"localizedName");
            if ([proxy respondsToSelector:nameSel]) {
                id v = ((id (*)(id, SEL))objc_msgSend)(proxy, nameSel);
                if ([v isKindOfClass:[NSString class]]) { name = (NSString *)v; }
            }

            NSString *container = @"";
            SEL cSel = NSSelectorFromString(@"dataContainerURL");
            if ([proxy respondsToSelector:cSel]) {
                id v = ((id (*)(id, SEL))objc_msgSend)(proxy, cSel);
                if ([v isKindOfClass:[NSURL class]]) { container = [(NSURL *)v path] ?: @""; }
                else if ([v isKindOfClass:[NSString class]]) { container = (NSString *)v; }
            }

            NSString *bundle = @"";
            SEL bSel = NSSelectorFromString(@"bundleURL");
            if ([proxy respondsToSelector:bSel]) {
                id v = ((id (*)(id, SEL))objc_msgSend)(proxy, bSel);
                if ([v isKindOfClass:[NSURL class]]) { bundle = [(NSURL *)v path] ?: @""; }
            }

            [out addObject:@{
                @"bundleID": bid,
                @"name": name ?: bid,
                @"container": container,
                @"bundlePath": bundle
            }];
        }
    } @catch (NSException *e) {
        // Không ném ra Swift: để Swift biết là "không lấy được", không phải "không có app".
    }

    return out;
}
