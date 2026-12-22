//
//  FLAim.mm
//  PEDINHIOS AIMLOCK · FL0RK CORE
//
//  Toán chiếu world→screen và chọn mục tiêu.
//  Toàn bộ file này là toán thuần: không gọi hệ thống, không cần quyền.
//  Nhờ vậy nó chạy được ở mọi máy và kiểm được bằng số cụ thể.
//

#import "Fl0rkEngine.h"
#import <math.h>

double FLDistance3D(NSArray<NSNumber *> *a, NSArray<NSNumber *> *b) {
    if (a.count < 3 || b.count < 3) return -1.0;
    double dx = a[0].doubleValue - b[0].doubleValue;
    double dy = a[1].doubleValue - b[1].doubleValue;
    double dz = a[2].doubleValue - b[2].doubleValue;
    return sqrt(dx * dx + dy * dy + dz * dz);
}

NSDictionary<NSString *, id> *FLProjectPoint(NSArray<NSNumber *> *world,
                                             NSArray<NSNumber *> *matrix,
                                             double width,
                                             double height) {
    if (world.count < 3 || matrix.count < 16 || width <= 0 || height <= 0) {
        return @{ @"ok": @NO, @"x": @0.0, @"y": @0.0, @"depth": @0.0 };
    }

    double x = world[0].doubleValue;
    double y = world[1].doubleValue;
    double z = world[2].doubleValue;

    // Column-major: cột 0 = m[0..3], cột 1 = m[4..7], …
    double cx = matrix[0].doubleValue * x + matrix[4].doubleValue * y
              + matrix[8].doubleValue * z + matrix[12].doubleValue;
    double cy = matrix[1].doubleValue * x + matrix[5].doubleValue * y
              + matrix[9].doubleValue * z + matrix[13].doubleValue;
    double cw = matrix[3].doubleValue * x + matrix[7].doubleValue * y
              + matrix[11].doubleValue * z + matrix[15].doubleValue;

    // w <= 0 nghĩa là điểm nằm sau camera: không chiếu, không vẽ.
    if (cw <= 0.0001) {
        return @{ @"ok": @NO, @"x": @0.0, @"y": @0.0, @"depth": @(cw) };
    }

    double ndcX = cx / cw;
    double ndcY = cy / cw;

    double sx = (ndcX * 0.5 + 0.5) * width;
    double sy = (1.0 - (ndcY * 0.5 + 0.5)) * height;

    return @{ @"ok": @YES, @"x": @(sx), @"y": @(sy), @"depth": @(cw) };
}

NSInteger FLPickTarget(NSArray<NSDictionary<NSString *, id> *> *entities,
                       double centerX,
                       double centerY,
                       double fov,
                       NSInteger mode,
                       NSInteger priority,
                       double maxDistance,
                       BOOL ignoreKnocked) {
    if (entities.count == 0 || fov <= 0) return -1;

    NSInteger bestIndex = -1;
    double bestScore = 1e18;

    for (NSUInteger i = 0; i < entities.count; i++) {
        NSDictionary *e = entities[i];

        double ex = [e[@"x"] doubleValue];
        double ey = [e[@"y"] doubleValue];
        double distance = [e[@"distance"] doubleValue];
        double health = [e[@"health"] doubleValue];

        if (ignoreKnocked && [e[@"knocked"] boolValue]) continue;
        if (maxDistance > 0 && distance > maxDistance) continue;

        double dx = ex - centerX;
        double dy = ey - centerY;
        double radial = sqrt(dx * dx + dy * dy);
        if (radial > fov) continue;

        // Điểm ngắm: đầu / ngực / gần tâm. Ở đây x,y đã là điểm cần ngắm,
        // nên mode chỉ đổi trọng số — không tự bịa thêm toạ độ.
        double aimWeight = 1.0;
        if (mode == 0) aimWeight = 1.0;        // ưu tiên đúng điểm đã chọn
        if (mode == 1) aimWeight = 0.85;       // ngực chịu lệch tâm hơn một chút
        if (mode == 2) aimWeight = 1.25;       // gần tâm là quan trọng nhất

        double score = radial * aimWeight;

        if (priority == 0) {
            score += distance * 0.05;          // gần mình trước
        } else {
            score += health * 0.35;            // máu thấp trước
        }

        if (score < bestScore) {
            bestScore = score;
            bestIndex = (NSInteger)i;
        }
    }

    return bestIndex;
}
