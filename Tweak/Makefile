# Tweak — payload chạy trong Free Fire
#
# Build:  make clean && make package DEBUG=0
# Cài:    TrollFools (inject .dylib vào Free Fire) hoặc Theos + jailbreak
# Lưu ý:  đây là khung chờ offset. Chưa có bảng offset thì chưa khoá được tâm.

ARCHS = arm64 arm64e
TARGET = iphone:clang:latest:15.0
INSTALL_TARGET_PROCESSES = Free Fire

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = PedinhiosAim

PedinhiosAim_FILES = Tweak.xm AimBridge.mm AimRuntime.mm
PedinhiosAim_CFLAGS = -fobjc-arc
PedinhiosAim_FRAMEWORKS = Foundation UIKit

include $(THEOS_MAKE_PATH)/tweak.mk
