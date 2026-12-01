# DFCheat 构建（arm64 iOS dylib）
# 用法（在 macOS + Xcode 或 Linux + iOS SDK 下）：
#   make            # 编译 DFCheat.dylib
#   make clean

SDK     ?= $(shell xcrun --sdk iphoneos --show-sdk-path 2>/dev/null)
CC      ?= clang
TARGET  := DFCheat.dylib

SRCS := DFAutoScan.m DFAutoScanLink.m DFCheatCore.m DFGameLink.m \
        DFGameLinkPhys.m DFKernelBridge.m DFKernelRW.c DFLog.m \
        DFMain.m DFMenu.m DFOverlay.m DFUIUtil.m kfd_wire.c

CFLAGS := -target arm64-apple-ios15.0 -isysroot $(SDK) \
          -dynamiclib -fobjc-arc -O2 -I. \
          -Wall -Wno-unused-parameter -Wno-unused-function \
          -framework Foundation -framework UIKit -framework Security \
          -framework QuartzCore \
          -Wl,-undefined,dynamic_lookup \
          -Wl,-install_name,@executable_path/DFCheat.dylib

all: $(TARGET)

$(TARGET): $(SRCS) $(wildcard *.h)
	$(CC) $(CFLAGS) $(SRCS) -o $@
	@echo "构建完成: $(TARGET)"
	@ls -lh $(TARGET)

clean:
	rm -f $(TARGET)

.PHONY: all clean
