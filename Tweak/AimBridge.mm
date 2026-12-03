#import <Foundation/Foundation.h>

// Bảng offset cho Free Fire. ĐÂY LÀ PHẦN PHẢI TỰ ĐIỀN.
// Mỗi bản game (1.9x, 2.x...) và mỗi kiến trúc máy có offset khác nhau.
// Cách lấy: tìm chuỗi/pattern trong binary FF (IDA / Hopper), hoặc dùng
// bộ "file định vị" đã có sẵn — dán giá trị vào đúng dòng dưới.

typedef struct {
    uint64_t gameState;        // con trỏ tới state của trận
    uint64_t localPlayer;      // entity của mình
    uint64_t entityList;       // mảng entity
    uint64_t entityCount;
    uint64_t viewMatrix;       // ma trận camera (world -> screen)
    uint64_t cameraPos;
    uint64_t health;
    uint64_t teamId;
    uint64_t isKnocked;
    uint64_t boneHead;
    uint64_t boneChest;
} FFOOffsets;

// TODO: điền theo version đang dùng
static FFOOffsets gOffsets = {
    .gameState   = 0x0,
    .localPlayer = 0x0,
    .entityList  = 0x0,
    .entityCount = 0x0,
    .viewMatrix  = 0x0,
    .cameraPos   = 0x0,
    .health      = 0x0,
    .teamId      = 0x0,
    .isKnocked   = 0x0,
    .boneHead    = 0x0,
    .boneChest   = 0x0,
};

static inline BOOL offsetsReady(void) {
    return gOffsets.entityList != 0 && gOffsets.viewMatrix != 0 && gOffsets.localPlayer != 0;
}

@interface AimBridge : NSObject
+ (instancetype)shared;

- (NSDictionary *)readConfig;
- (void)writeHeartbeat:(NSDictionary *)hb;

// trạng thái runtime
- (BOOL)isActive;
- (BOOL)matchRunning;
- (NSString *)gameVersion;
@end
