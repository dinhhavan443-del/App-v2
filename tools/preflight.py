#!/usr/bin/env python3
"""
Preflight cho PEDINHIOS AIMLOCK.

Mục đích: bắt lỗi "thiếu tệp nhưng vẫn build ra app thiếu màn" trước khi build.
Chạy: python3 tools/preflight.py            (thoát 0 = OK, khác 0 = có lỗi)

Kiểm tra:
  1. Các tệp nguồn bắt buộc phải có (mỗi màn hình / engine một tệp).
  2. project.pbxproj: mọi fileRef có path phải tồn tại trên đĩa; mọi tệp .swift/.m/.h
     trên đĩa phải được tham chiếu (tránh tệp "mồ côi" không được biên dịch).
  3. Ngoặc {}, (), [] cân bằng trong từng tệp Swift (bỏ chuỗi và comment).
  4. Không có 2 khai báo top-level trùng tên (trừ `private`/`fileprivate`).
"""

import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.path.join(ROOT, "Sources")
PBX = os.path.join(ROOT, "AimlockPedinhios.xcodeproj", "project.pbxproj")

REQUIRED = [
    "Sources/App.swift",
    "Sources/Theme.swift",
    "Sources/Components.swift",
    "Sources/DashboardView.swift",
    "Sources/Engine/AimEngine.swift",
    "Sources/Engine/CapabilityProbe.swift",
    "Sources/Engine/ContainerAccess.swift",
    "Sources/Engine/DataScout.swift",
    "Sources/Engine/DeviceProfile.swift",
    "Sources/Engine/EngineBridge.swift",
    "Sources/Engine/FileBrowser.swift",
    "Sources/Engine/FileVault.swift",
    "Sources/Engine/IPALab.swift",
    "Sources/Engine/KernelImage.swift",
    "Sources/Engine/KernelSupportMatrix.swift",
    "Sources/Engine/MachO.swift",
    "Sources/Engine/ObjCProbe.m",
    "Sources/Engine/Fl0rk/Fl0rkEngine.h",
    "Sources/Engine/Fl0rk/FLRemoteCall.mm",
    "Sources/Engine/Fl0rk/FLImage.mm",
    "Sources/Engine/Fl0rk/FLAim.mm",
    "Sources/Engine/Fl0rk/FLSandbox.mm",
    "Sources/Engine/Fl0rkCore.swift",
    "Sources/Engine/OffsetCore.swift",
    "Sources/Engine/Patch3105.swift",
    "Sources/Engine/PowerGuard.swift",
    "Sources/Engine/ZipKit.swift",
    "Sources/Views/AimView.swift",
    "Sources/Views/BrowserView.swift",       # màn QUẢN LÝ TỆP (kiểu Filza)
    "Sources/Views/Chrome.swift",
    "Sources/Views/FilesView.swift",
    "Sources/Views/Fl0rkView.swift",
    "Sources/Views/Fl0rkESPView.swift",
    "Sources/Views/Fl0rkDNSView.swift",
    "Sources/Views/Fl0rkLogView.swift",

    "Sources/Views/GuideView.swift",
    "Sources/Views/KernelView.swift",
    "Sources/Views/LabView.swift",
    "Sources/Views/MatrixView.swift",        # màn MA TRẬN KERNEL
    "Sources/Views/PatchView.swift",
    "Sources/Views/RootView.swift",
    "Sources/Views/ScoutView.swift",
    "Sources/Views/SystemView.swift",
    "Sources/Views/VisualView.swift",
    "Sources/Resources/Info.plist",
    "Sources/Resources/AimlockPedinhios.entitlements",
    "Sources/Resources/Entitlements/TrollStore.entitlements",
    "Sources/Resources/Offsets/offset-manifest.json",
    "Sources/Resources/Patches/Goc_FFM.3105",
    "Sources/Resources/Patches/Goc_FFTH.3105",
    "Sources/Resources/Patches/NECK_FFM.3105",
    "Sources/Resources/Patches/Neck_FFTH.3105",
]

errors = []
warnings = []


def strip_code(text: str) -> str:
    text = re.sub(r'"""(?:.|\n)*?"""', '""', text)
    text = re.sub(r'"(?:\\.|[^"\\])*"', '""', text)
    text = re.sub(r"'(?:\\.|[^'\\])*'", "''", text)
    text = re.sub(r"//[^\n]*", "", text)
    text = re.sub(r"/\*(?:.|\n)*?\*/", "", text)
    return text


def swift_files():
    for base, _dirs, files in os.walk(SRC):
        for f in files:
            if f.endswith(".swift"):
                yield os.path.join(base, f)


# 1. tệp bắt buộc
for rel in REQUIRED:
    if not os.path.exists(os.path.join(ROOT, rel)):
        errors.append("THIẾU TỆP: " + rel)

# 2. pbxproj refs
if os.path.exists(PBX):
    text = open(PBX, encoding="utf8", errors="replace").read()
    refs = set()
    for m in re.finditer(r'path = ("?)([^";]+\.(?:swift|mm|m|h|plist|json|xcassets|xcprivacy|entitlements|3105))\1;', text):
        refs.add(m.group(2))
    base_names = {os.path.basename(r) for r in refs}
    disk = set()
    for base, _dirs, files in os.walk(SRC):
        for f in files:
            disk.add(f)
    for r in sorted(refs):
        if os.path.basename(r) not in disk:
            errors.append("project.pbxproj trỏ tới tệp không có: " + r)
    for f in sorted(disk):
        if f.split(".")[-1] in ("swift", "m", "mm", "h") and f not in base_names:
            warnings.append("Tệp chưa nằm trong Sources phase: " + f)
else:
    warnings.append("Không thấy project.pbxproj (workflow dùng project.yml / xcodegen).")

# 3. ngoặc + 4. trùng tên top-level
decls = {}
for path in swift_files():
    rel = os.path.relpath(path, ROOT)
    code = strip_code(open(path, encoding="utf8", errors="replace").read())
    for a, b in (("{", "}"), ("(", ")"), ("[", "]")):
        if code.count(a) != code.count(b):
            errors.append("Ngoặc lệch %s%s trong %s (%d vs %d)" % (a, b, rel, code.count(a), code.count(b)))
    for line in open(path, encoding="utf8", errors="replace"):
        m = re.match(r"(public |internal |final |open )*(struct|class|enum|protocol|actor)\s+(\w+)", line)
        if not m:
            continue
        name = m.group(3)
        if name in decls and decls[name] != rel:
            errors.append("TRÙNG TÊN top-level '%s': %s ↔ %s" % (name, decls[name], rel))
        decls.setdefault(name, rel)


# 5. ObjC / ObjC++: ngoặc cân bằng + mọi hàm FL* khai báo phải có định nghĩa
FL_HEADER = os.path.join(SRC, "Engine", "Fl0rk", "Fl0rkEngine.h")
objc_files = []
for base, _dirs, files in os.walk(SRC):
    for f in files:
        if f.endswith((".m", ".mm", ".h")):
            objc_files.append(os.path.join(base, f))

declared = set()
if os.path.exists(FL_HEADER):
    htext = open(FL_HEADER, encoding="utf8", errors="replace").read()
    declared = set(re.findall(r"\b(FL[A-Za-z0-9]+)\s*\(", htext))
    # .mm là C++: thiếu extern "C" thì hàm bị name-mangling, Swift/ObjC gọi sẽ lỗi liên kết.
    if "__cplusplus" not in htext or 'extern "C"' not in htext:
        errors.append("Fl0rkEngine.h thiếu khối extern \"C\": .mm định nghĩa sẽ bị mangle, link với Swift thất bại")
else:
    errors.append("THIẾU TỆP: Sources/Engine/Fl0rk/Fl0rkEngine.h")

defined = set()
for path in objc_files:
    rel = os.path.relpath(path, ROOT)
    raw = open(path, encoding="utf8", errors="replace").read()
    code = strip_code(raw)
    for a, b in (("{", "}"), ("(", ")"), ("[", "]")):
        if code.count(a) != code.count(b):
            errors.append("Ngoặc lệch %s%s trong %s (%d vs %d)"
                          % (a, b, rel, code.count(a), code.count(b)))
    if path.endswith((".m", ".mm")):
        for m in re.finditer(r"(FL[A-Za-z0-9]+)\s*\([^;{}()]*\)\s*\{", code):
            defined.add(m.group(1))

for fn in sorted(declared - defined):
    errors.append("Khai báo nhưng không có định nghĩa: %s" % fn)

# 6. Swift gọi hàm FL* nào thì header phải có
for path in swift_files():
    rel = os.path.relpath(path, ROOT)
    code = strip_code(open(path, encoding="utf8", errors="replace").read())
    for m in re.finditer(r"\b(FL[A-Za-z0-9]+)\s*\(", code):
        if declared and m.group(1) not in declared:
            errors.append("Swift gọi %s nhưng header không khai báo (%s)" % (m.group(1), rel))

# 7. bridging header phải import header engine
bridge = os.path.join(SRC, "Engine", "Pedinhios-Bridging-Header.h")
if os.path.exists(bridge):
    btext = open(bridge, encoding="utf8", errors="replace").read()
    if "Fl0rkEngine.h" not in btext:
        errors.append("Bridging header chưa import Fl0rk/Fl0rkEngine.h")
else:
    errors.append("THIẾU TỆP: Sources/Engine/Pedinhios-Bridging-Header.h")

print("== PEDINHIOS AIMLOCK preflight ==")
print("Tệp Swift: %d · ObjC/C++: %d · kiểu top-level: %d · hàm FL*: %d khai báo / %d định nghĩa"
      % (sum(1 for _ in swift_files()), len(objc_files), len(decls), len(declared), len(defined)))
for w in warnings:
    print("  ! " + w)
for e in errors:
    print("  ✗ " + e)
if errors:
    print("KẾT QUẢ: FAIL (%d lỗi, %d cảnh báo)" % (len(errors), len(warnings)))
    sys.exit(1)
print("KẾT QUẢ: OK (0 lỗi, %d cảnh báo)" % len(warnings))
