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
