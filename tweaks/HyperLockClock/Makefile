# iOS 15+ rootless by default (Dopamine / palera1n rootless / Sileo).
# Build rootful (iOS 14+, incl. iOS 15 palera1n-rootful) with:
#   make package FINALPACKAGE=1 THEOS_PACKAGE_SCHEME=
THEOS_PACKAGE_SCHEME ?= rootless
INSTALL_TARGET_PROCESSES = SpringBoard

# Linux CI toolchains cannot emit the iOS 14+ arm64e ABI, so ship arm64 only.
# arm64 dylibs load fine in arm64e processes (SpringBoard etc.).
ARCHS = arm64

ifeq ($(THEOS_PACKAGE_SCHEME),rootless)
TARGET := iphone:clang:latest:15.0
else
TARGET := iphone:clang:latest:14.0
endif

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = HyperLockClock

HyperLockClock_FILES = Tweak.x
HyperLockClock_CFLAGS = -fobjc-arc -Wno-deprecated-declarations
HyperLockClock_FRAMEWORKS = UIKit Foundation

include $(THEOS_MAKE_PATH)/tweak.mk
