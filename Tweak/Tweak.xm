#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import "AimBridge.h"

// ---------------------------------------------------------------------------
// Pedinhios Aim — payload
// Đọc cấu hình do app Aimlock Pedinhios ghi vào container của game,
// rồi áp dụng lên vòng lặp render của Free Fire.
//
// Hook chính: -[UIView layoutSubviews] không dùng được cho game engine,
// nên phần áp dụng dùng timer ở tần số cao (60Hz) — nhẹ, không chặn main thread.
// Khi có offset thật, thay phần đọc bộ nhớ bằng read64() của kernel bridge.
// ---------------------------------------------------------------------------

extern FFOOffsets gOffsets;
extern BOOL offsetsReady(void);

static uint64_t gTask = 0;         // task port của chính process game (có task_for_pid-allow)

static inline uint64_t read64(uint64_t addr) {
    if (!addr) return 0;
    return *(volatile uint64_t *)addr;
}

static inline float readF32(uint64_t addr) {
    if (!addr) return 0.f;
    return *(volatile float *)addr;
}

static inline uint64_t readPtr(uint64_t base, uint64_t off) {
    return read64(base + off);
}

// Chiếu toạ độ thế giới sang màn hình bằng view matrix.
static BOOL worldToScreen(float wx, float wy, float wz, uint64_t vmAddr,
                          CGSize screen, CGPoint *out) {
    if (!vmAddr) return NO;
    float m[16];
    for (int i = 0; i < 16; i++) m[i] = readF32(vmAddr + i * 4);

    float cx = m[0] * wx + m[1] * wy + m[2] * wz + m[3];
    float cy = m[4] * wx + m[5] * wy + m[6] * wz + m[7];
    float cw = m[12] * wx + m[13] * wy + m[14] * wz + m[15];
    if (cw < 0.001f) return NO;

    float ndcX = cx / cw, ndcY = cy / cw;
    out->x = (screen.width  * 0.5f) * (1.f + ndcX);
    out->y = (screen.height * 0.5f) * (1.f - ndcY);
    return (out->x > 0 && out->y > 0 && out->x < screen.width && out->y < screen.height);
}

// Một bước aim: chọn mục tiêu gần tâm nhất trong FOV rồi kéo tâm về đó.
static void stepAim(void) {
    AimBridge *bridge = [AimBridge shared];
    NSDictionary *cfg = [bridge readConfig];
    if (!bridge.isActive || ![cfg[@"aimOn"] boolValue]) return;
    if (!offsetsReady()) return;   // chưa có offset -> không làm gì, tránh crash

    CGFloat fov   = [cfg[@"fovRadius"] doubleValue];
    CGFloat smoothK = [cfg[@"smooth"] doubleValue];
    int targetMode = [cfg[@"targetMode"] intValue];

    uint64_t state = readPtr(0, gOffsets.gameState);   // TODO: base thật của module
    uint64_t local = readPtr(state, gOffsets.localPlayer);
    uint64_t list  = readPtr(state, gOffsets.entityList);
    int count      = (int)read64(state + gOffsets.entityCount);
    uint64_t vm    = state + gOffsets.viewMatrix;
    if (!local || !list || count <= 0) return;

    CGSize screen = [UIScreen mainScreen].bounds.size;
    CGPoint center = CGPointMake(screen.width * 0.5, screen.height * 0.5);

    CGPoint best = CGPointZero;
    CGFloat bestDist = fov;
    BOOL found = NO;

    for (int i = 0; i < count && i < 64; i++) {
        uint64_t ent = readPtr(list, i * 8);
        if (!ent || ent == local) continue;
        if ([cfg[@"ignoreKnocked"] boolValue] && read64(ent + gOffsets.isKnocked)) continue;

        uint64_t bone = (targetMode == 1) ? gOffsets.boneChest : gOffsets.boneHead;
        float px = readF32(ent + 0x10);   // TODO: toạ độ thật theo offset bản game
        float py = readF32(ent + 0x14);
        float pz = readF32(ent + 0x18);

        CGPoint p;
        if (!worldToScreen(px, py, pz + readF32(ent + bone), vm, screen, &p)) continue;

        CGFloat dx = p.x - center.x, dy = p.y - center.y;
        CGFloat d = sqrt(dx * dx + dy * dy);
        if (d < bestDist) { bestDist = d; best = p; found = YES; }
    }

    if (!found) return;

    // Đẩy tâm về mục tiêu theo hệ số smooth (1.0 = bám cứng, thấp = mượt tay).
    CGFloat k = MAX(0.05, MIN(1.0, smoothK));
    CGFloat moveX = (best.x - center.x) * k;
    CGFloat moveY = (best.y - center.y) * k;

    dispatch_async(dispatch_get_main_queue(), ^{
        // TODO: nối vào hàm set rotation của engine game (cần offset camera).
        // Ở đây chỉ minh hoạ luồng: dx/dy đã tính xong, chờ nối.
        (void)moveX; (void)moveY;
    });
}

__attribute__((constructor))
static void pedinhios_init(void) {
    NSLog(@"[Pedinhios] payload loaded, offsets ready = %d", offsetsReady());

    dispatch_source_t timer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0,
                                                     dispatch_get_global_queue(QOS_CLASS_USER_INTERACTIVE, 0));
    dispatch_source_set_timer(timer, dispatch_time(DISPATCH_TIME_NOW, 0),
                              16ull * NSEC_PER_MSEC, 4ull * NSEC_PER_MSEC);   // ~60Hz
    dispatch_source_set_event_handler(timer, ^{
        @autoreleasepool {
            stepAim();
        }
    });
    dispatch_resume(timer);

    // heartbeat để app biết payload còn sống
    dispatch_source_t hb = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0,
                                                  dispatch_get_global_queue(QOS_CLASS_UTILITY, 0));
    dispatch_source_set_timer(hb, dispatch_time(DISPATCH_TIME_NOW, 0), 3ull * NSEC_PER_SEC, 1ull * NSEC_PER_SEC);
    dispatch_source_set_event_handler(hb, ^{
        [[AimBridge shared] writeHeartbeat:@{ @"matchActive": @NO, @"entities": @0, @"locked": @NO }];
    });
    dispatch_resume(hb);
}
