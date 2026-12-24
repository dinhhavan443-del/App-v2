//
//  FLImage.mm
//  PEDINHIOS AIMLOCK · FL0RK CORE
//
//  Liệt kê image đã nạp trong tiến trình đích, tính slide thật,
//  và giải symbol bằng LC_SYMTAB trước, thiếu thì đi export trie của LC_DYLD_INFO.
//
//  Slide = địa chỉ nạp thật − vmaddr của __TEXT (lấy từ chính Mach-O header đọc được).
//  Đây đúng là chỗ bản trước bị sai: cộng nhầm slide của image khác.
//

#import "Fl0rkEngine.h"

#import <mach-o/dyld.h>
#import <mach-o/dyld_images.h>
#import <mach-o/loader.h>
#import <mach-o/nlist.h>
#import <string.h>
#import <stdlib.h>

#pragma mark - Đọc bộ nhớ (task port hoặc chính tiến trình này)

static NSUInteger FLReadAt(uint64_t addr, void *buf, NSUInteger len) {
    if (addr == 0 || buf == NULL || len == 0) return 0;
    if (FLTaskPort() != MACH_PORT_NULL) {
        return FLReadMemoryRaw(addr, buf, len);
    }
    memcpy(buf, (const void *)(uintptr_t)addr, len);
    return len;
}

#pragma mark - Thông tin 1 image

typedef struct {
    uint64_t textVmaddr;
    uint64_t textFileoff;
    uint64_t textSize;
    uint64_t symoff;
    uint64_t nsyms;
    uint64_t stroff;
    uint64_t strsize;
    uint64_t exportOff;
    uint64_t exportSize;
    BOOL hasSymtab;
    BOOL hasExport;
} FLImageLayout;

static BOOL FLParseImage(uint64_t base, FLImageLayout *out) {
    if (base == 0 || out == NULL) return NO;

    uint8_t hdr[32];
    if (FLReadAt(base, hdr, sizeof(hdr)) != sizeof(hdr)) return NO;

    uint32_t magic = 0;
    memcpy(&magic, hdr, 4);
    if (magic != MH_MAGIC_64) return NO;

    uint32_t ncmds = 0, sizeofcmds = 0;
    memcpy(&ncmds, hdr + 16, 4);
    memcpy(&sizeofcmds, hdr + 20, 4);
    if (ncmds == 0 || ncmds > 20000 || sizeofcmds == 0 || sizeofcmds > (16u << 20)) return NO;

    NSMutableData *cmds = [NSMutableData dataWithLength:sizeofcmds];
    if (cmds.length != sizeofcmds) return NO;
    if (FLReadAt(base + sizeof(hdr), cmds.mutableBytes, sizeofcmds) != sizeofcmds) return NO;

    memset(out, 0, sizeof(*out));

    const uint8_t *p = (const uint8_t *)cmds.bytes;
    NSUInteger off = 0;

    for (uint32_t i = 0; i < ncmds; i++) {
        if (off + 8 > sizeofcmds) break;
        uint32_t cmd = 0, cmdsize = 0;
        memcpy(&cmd, p + off, 4);
        memcpy(&cmdsize, p + off + 4, 4);
        if (cmdsize < 8 || off + cmdsize > sizeofcmds) break;

        if (cmd == LC_SEGMENT_64 && cmdsize >= 72) {
            char segname[17];
            memset(segname, 0, sizeof(segname));
            memcpy(segname, p + off + 8, 16);

            uint64_t vmaddr = 0, vmsize = 0, fileoff = 0;
            memcpy(&vmaddr, p + off + 24, 8);
            memcpy(&vmsize, p + off + 32, 8);
            memcpy(&fileoff, p + off + 40, 8);

            if (strcmp(segname, "__TEXT") == 0) {
                out->textVmaddr = vmaddr;
                out->textFileoff = fileoff;
                out->textSize = vmsize;
            }
        } else if (cmd == LC_SYMTAB && cmdsize >= 24) {
            uint32_t symoff = 0, nsyms = 0, stroff = 0, strsize = 0;
            memcpy(&symoff, p + off + 8, 4);
            memcpy(&nsyms,  p + off + 12, 4);
            memcpy(&stroff, p + off + 16, 4);
            memcpy(&strsize, p + off + 20, 4);
            out->symoff = symoff;
            out->nsyms = nsyms;
            out->stroff = stroff;
            out->strsize = strsize;
            out->hasSymtab = (nsyms > 0 && strsize > 0);
        } else if ((cmd == LC_DYLD_INFO || cmd == LC_DYLD_INFO_ONLY) && cmdsize >= 48) {
            uint32_t eoff = 0, esize = 0;
            memcpy(&eoff, p + off + 40, 4);
            memcpy(&esize, p + off + 44, 4);
            out->exportOff = eoff;
            out->exportSize = esize;
            out->hasExport = (esize > 0);
        }
        off += cmdsize;
    }

    return out->textVmaddr != 0;
}

#pragma mark - Danh sách image

static NSArray<NSDictionary<NSString *, id> *> *FLImagesLocal(void) {
    NSMutableArray *rows = [NSMutableArray array];
    uint32_t count = _dyld_image_count();
    for (uint32_t i = 0; i < count; i++) {
        const struct mach_header *h = _dyld_get_image_header(i);
        const char *name = _dyld_get_image_name(i);
        if (h == NULL || name == NULL) continue;

        uint64_t base = (uint64_t)(uintptr_t)h;
        intptr_t slide = _dyld_get_image_vmaddr_slide(i);

        [rows addObject:@{
            @"name": [NSString stringWithUTF8String:name].lastPathComponent ?: @"?",
            @"path": [NSString stringWithUTF8String:name] ?: @"",
            @"base": @(base),
            @"slide": @(slide),
            @"size": @0,
            @"local": @YES
        }];
    }
    return rows;
}

NSArray<NSDictionary<NSString *, id> *> *FLImages(void) {
    if (FLTaskPort() == MACH_PORT_NULL) {
        return FLImagesLocal();
    }

    struct task_dyld_info tdi;
    mach_msg_type_number_t count = TASK_DYLD_INFO_COUNT;
    kern_return_t kr = task_info(FLTaskPort(), TASK_DYLD_INFO, (task_info_t)&tdi, &count);
    if (kr != KERN_SUCCESS) return @[];

    uint64_t allAddr = tdi.all_image_info_addr;
    uint32_t allSize = tdi.all_image_info_size;
    if (allAddr == 0 || allSize < 32) return @[];

    NSData *blob = FLReadMemory(@(allAddr), @(allSize));
    if (blob.length < 32) return @[];

    uint32_t infoCount = 0;
    uint64_t infoArray = 0;
    memcpy(&infoCount, (const uint8_t *)blob.bytes + 4, 4);
    memcpy(&infoArray, (const uint8_t *)blob.bytes + 8, 8);
    if (infoCount == 0 || infoCount > 20000 || infoArray == 0) return @[];

    // dyld_image_info: imageLoadAddress (8), imageFilePath (8), imageFileModDate (8)
    const NSUInteger entrySize = 24;
    NSMutableArray *rows = [NSMutableArray arrayWithCapacity:infoCount];

    for (uint32_t i = 0; i < infoCount; i++) {
        uint8_t entry[24];
        if (FLReadMemoryRaw(infoArray + i * entrySize, entry, sizeof(entry)) != sizeof(entry)) continue;

        uint64_t base = 0, pathPtr = 0;
        memcpy(&base, entry, 8);
        memcpy(&pathPtr, entry + 8, 8);
        if (base == 0) continue;

        NSString *path = @"";
        if (pathPtr != 0) {
            NSData *raw = FLReadMemory(@(pathPtr), @(1024));
            if (raw.length > 0) {
                path = [NSString stringWithUTF8String:(const char *)raw.bytes] ?: @"";
            }
        }
        if (path.length == 0) path = [NSString stringWithFormat:@"image-%u", i];

        FLImageLayout layout;
        BOOL ok = FLParseImage(base, &layout);
        uint64_t slide = ok ? (base - layout.textVmaddr) : 0;

        [rows addObject:@{
            @"name": path.lastPathComponent ?: @"?",
            @"path": path,
            @"base": @(base),
            @"slide": @(slide),
            @"size": ok ? @(layout.textSize) : @0,
            @"local": @NO
        }];
    }
    return rows;
}

#pragma mark - ULEB128

static BOOL FLReadULEB(const uint8_t *p, NSUInteger len, NSUInteger *cursor, uint64_t *out) {
    uint64_t value = 0;
    int shift = 0;
    while (*cursor < len && shift <= 63) {
        uint8_t b = p[*cursor];
        (*cursor)++;
        value |= ((uint64_t)(b & 0x7F)) << shift;
        if ((b & 0x80) == 0) {
            *out = value;
            return YES;
        }
        shift += 7;
    }
    return NO;
}

#pragma mark - Export trie

#define FL_EXPORT_REEXPORT          0x08
#define FL_EXPORT_STUB_RESOLVER     0x10

static BOOL FLWalkTrieNode(const uint8_t *trie,
                           NSUInteger trieLen,
                           NSUInteger nodeOffset,
                           NSString *prefix,
                           NSString *target,
                           uint64_t *foundAddress,
                           NSString **foundVia,
                           int depth) {
    if (depth > 96 || nodeOffset >= trieLen) return NO;

    NSUInteger cursor = nodeOffset;
    uint64_t terminalSize = 0;
    if (!FLReadULEB(trie, trieLen, &cursor, &terminalSize)) return NO;

    NSUInteger terminalEnd = cursor + (NSUInteger)terminalSize;
    if (terminalEnd > trieLen) return NO;

    if (terminalSize > 0 && [prefix isEqualToString:target]) {
        NSUInteger c = cursor;
        uint64_t flags = 0;
        if (!FLReadULEB(trie, trieLen, &c, &flags)) return NO;

        if (flags & FL_EXPORT_REEXPORT) {
            // reexport: bỏ qua, không phải địa chỉ thật trong image này
        } else {
            if (flags & FL_EXPORT_STUB_RESOLVER) {
                uint64_t other = 0;
                if (!FLReadULEB(trie, trieLen, &c, &other)) return NO;
            }
            uint64_t addr = 0;
            if (FLReadULEB(trie, trieLen, &c, &addr)) {
                *foundAddress = addr;
                if (foundVia) *foundVia = @"export trie";
                return YES;
            }
        }
    }

    NSUInteger afterTerminal = terminalEnd;
    if (afterTerminal >= trieLen) return NO;

    uint8_t childCount = trie[afterTerminal];
    NSUInteger c = afterTerminal + 1;

    for (uint8_t i = 0; i < childCount; i++) {
        if (c >= trieLen) return NO;
        NSString *edge = [NSString stringWithUTF8String:(const char *)(trie + c)] ?: @"";
        c += edge.length + 1;
        if (c > trieLen) return NO;

        uint64_t childOffset = 0;
        if (!FLReadULEB(trie, trieLen, &c, &childOffset)) return NO;

        NSString *next = [prefix stringByAppendingString:edge];
        // Chỉ đi sâu khi nhánh này còn là tiền tố của target — cắt nhánh cho nhanh.
        if (![target hasPrefix:next]) continue;
        if (FLWalkTrieNode(trie, trieLen, (NSUInteger)childOffset, next,
                           target, foundAddress, foundVia, depth + 1)) {
            return YES;
        }
    }
    return NO;
}

#pragma mark - Resolve symbol

NSDictionary<NSString *, id> *FLResolveSymbol(NSString *image, NSString *symbol) {
    if (image.length == 0 || symbol.length == 0) {
        return @{ @"ok": @NO, @"addr": @0, @"slide": @0, @"via": @"",
                  @"err": @"tên image hoặc symbol rỗng" };
    }

    NSArray<NSDictionary<NSString *, id> *> *images = FLImages();
    if (images.count == 0) {
        return @{ @"ok": @NO, @"addr": @0, @"slide": @0, @"via": @"",
                  @"err": FLTaskPort() == MACH_PORT_NULL
                         ? @"chưa attach — không đọc được danh sách image của tiến trình đích"
                         : @"hệ thống không trả danh sách image" };
    }

    NSDictionary *hit = nil;
    for (NSDictionary *row in images) {
        NSString *path = row[@"path"];
        NSString *name = row[@"name"];
        if ([name isEqualToString:image] || [path.lastPathComponent isEqualToString:image]
            || [path containsString:image]) {
            hit = row;
            break;
        }
    }
    if (hit == nil) {
        return @{ @"ok": @NO, @"addr": @0, @"slide": @0, @"via": @"",
                  @"err": [NSString stringWithFormat:@"không thấy image '%@' trong %lu image đã nạp",
                           image, (unsigned long)images.count] };
    }

    uint64_t base = [hit[@"base"] unsignedLongLongValue];
    FLImageLayout layout;
    if (!FLParseImage(base, &layout)) {
        return @{ @"ok": @NO, @"addr": @0, @"slide": @0, @"via": @"",
                  @"err": @"không đọc được Mach-O header của image này" };
    }
    uint64_t slide = base - layout.textVmaddr;

    // 1) LC_SYMTAB — chính xác nhất khi binary chưa strip.
    if (layout.hasSymtab && layout.nsyms < 2000000 && layout.strsize < (32u << 20)) {
        uint64_t symAddr = base + (layout.symoff - layout.textFileoff);
        uint64_t strAddr = base + (layout.stroff - layout.textFileoff);

        NSData *strtab = FLReadMemory(@(strAddr), @(layout.strsize));
        if (strtab.length > 0) {
            const char *strings = (const char *)strtab.bytes;
            NSUInteger strLen = strtab.length;

            const NSUInteger chunk = 4096;   // đọc từng khối nlist_64 cho nhẹ
            uint8_t *buf = (uint8_t *)malloc(chunk * sizeof(struct nlist_64));
            if (buf != NULL) {
                for (uint64_t done = 0; done < layout.nsyms; done += chunk) {
                    uint64_t take = MIN((uint64_t)chunk, layout.nsyms - done);
                    NSUInteger bytes = (NSUInteger)(take * sizeof(struct nlist_64));
                    NSUInteger got = FLReadMemoryRaw(symAddr + done * sizeof(struct nlist_64), buf, bytes);
                    if (got < sizeof(struct nlist_64)) break;

                    NSUInteger n = got / sizeof(struct nlist_64);
                    for (NSUInteger i = 0; i < n; i++) {
                        struct nlist_64 nl;
                        memcpy(&nl, buf + i * sizeof(struct nlist_64), sizeof(nl));

                        if ((nl.n_type & N_STAB) != 0) continue;
                        if (nl.n_un.n_strx == 0 || nl.n_un.n_strx >= strLen) continue;

                        const char *name = strings + nl.n_un.n_strx;
                        const char *want = symbol.UTF8String;
                        if (name[0] == '_' && want[0] != '_') {
                            // Mach-O thêm '_' trước symbol C
                            if (strcmp(name + 1, want) != 0) continue;
                        } else if (strcmp(name, want) != 0) {
                            continue;
                        }

                        uint8_t type = nl.n_type & N_TYPE;
                        if (type != N_SECT && type != N_ABS) continue;

                        uint64_t addr = (type == N_ABS) ? nl.n_value : (nl.n_value + slide);
                        free(buf);
                        return @{ @"ok": @YES, @"addr": @(addr), @"slide": @(slide),
                                  @"via": @"LC_SYMTAB",
                                  @"err": @"" };
                    }
                }
                free(buf);
            }
        }
    }

    // 2) Export trie — dùng khi symtab bị strip.
    if (layout.hasExport && layout.exportSize < (16u << 20)) {
        uint64_t trieAddr = base + (layout.exportOff - layout.textFileoff);
        NSData *trie = FLReadMemory(@(trieAddr), @(layout.exportSize));
        if (trie.length > 0) {
            uint64_t offset = 0;
            NSString *via = nil;
            NSString *target = symbol;
            if ([target hasPrefix:@"_"]) target = [target substringFromIndex:1];

            if (FLWalkTrieNode((const uint8_t *)trie.bytes, trie.length, 0, @"",
                               target, &offset, &via, 0)) {
                return @{ @"ok": @YES, @"addr": @(base + offset), @"slide": @(slide),
                          @"via": @"export trie", @"err": @"" };
            }
        }
    }

    return @{ @"ok": @NO, @"addr": @0, @"slide": @(slide), @"via": @"",
              @"err": [NSString stringWithFormat:
                       @"không thấy symbol '%@' trong %@ (symtab: %@, export: %@)",
                       symbol, hit[@"name"],
                       layout.hasSymtab ? @"có" : @"strip",
                       layout.hasExport ? @"có" : @"không"] };
}
