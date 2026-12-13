ROOT := $(shell pwd)
SDK ?= $(shell xcrun --sdk iphoneos --show-sdk-path)
TARGET := arm64-apple-ios16.2
BUILD := $(ROOT)/build

CFLAGS := -target $(TARGET) -isysroot $(SDK) -fobjc-arc -O2 -Wall
SWIFTFLAGS := -target $(TARGET) -sdk $(SDK) -O -swift-version 5

.PHONY: all dylibs widget intents clean

all: dylibs widget intents metadata

$(BUILD):
	mkdir -p $(BUILD)

dylibs: $(BUILD)/CodaAutoPlay.dylib $(BUILD)/CodaLiveActivity.dylib

$(BUILD)/CodaAutoPlay.dylib: Sources/AutoPlay/CodaAutoPlay.m | $(BUILD)
	clang $(CFLAGS) -dynamiclib \
		-framework Foundation -framework UIKit -framework AVFoundation -framework MediaPlayer -framework QuartzCore \
		-install_name @rpath/CodaAutoPlay.dylib \
		-o $@ $<

$(BUILD)/Bootstrap.o: Sources/LiveActivity/Bootstrap.c | $(BUILD)
	clang $(CFLAGS) -c -o $@ $<

$(BUILD)/CodaLiveActivity.dylib: Sources/LiveActivity/CodaPluginsActivityAttributes.swift \
                                 Sources/LiveActivity/CodaLiveActivity.swift \
                                 $(BUILD)/Bootstrap.o | $(BUILD)
	swiftc $(SWIFTFLAGS) -module-name CodaPluginsLiveActivity -emit-library -o $@ \
		Sources/LiveActivity/CodaPluginsActivityAttributes.swift \
		Sources/LiveActivity/CodaLiveActivity.swift \
		$(BUILD)/Bootstrap.o \
		-framework UIKit -framework MediaPlayer -framework ActivityKit \
		-Xlinker -install_name -Xlinker @rpath/CodaLiveActivity.dylib

intents: $(BUILD)/CodaIntents.dylib

# 先编成 .o 再链接：可重定位文件里保留了私有符号，
# nm 能读到 Swift 真实的 mangled name（链接后的 dylib 会被 strip 掉）。
$(BUILD)/CodaIntents.o: Sources/Intents/CodaIntents.swift | $(BUILD)
	swiftc $(SWIFTFLAGS) -module-name CodaIOS -parse-as-library -c -o $@ \
		Sources/Intents/CodaIntents.swift \
		-framework AppIntents -framework MediaPlayer -framework AVFoundation -framework UIKit

$(BUILD)/CodaIntents.dylib: $(BUILD)/CodaIntents.o
	swiftc $(SWIFTFLAGS) -emit-library -o $@ $(BUILD)/CodaIntents.o \
		-framework AppIntents -framework MediaPlayer -framework AVFoundation -framework UIKit \
		-Xlinker -install_name -Xlinker @rpath/CodaIntents.dylib

# 元数据：直接用 0.1.6/official-live 那份（Xcode 26.3 产出，含 supportedModes 字段）。
# 之前用 Xcode 16.4 壳 App 现生成的那份缺 supportedModes，iOS 17+ 会把动作过滤掉。
metadata:
	rm -rf $(BUILD)/Metadata.appintents
	cp -R Resources/Metadata.appintents $(BUILD)/
widget:
	cd Sources/Widget && xcodegen generate
	xcodebuild -project Sources/Widget/CodaPluginsWidget.xcodeproj \
		-scheme CodaPluginsLiveActivity \
		-configuration Release \
		-sdk iphoneos \
		-derivedDataPath $(BUILD)/DerivedData \
		CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO \
		build
	rm -rf $(BUILD)/CodaPluginsLiveActivity.appex
	cp -R $(BUILD)/DerivedData/Build/Products/Release-iphoneos/CodaPluginsLiveActivity.appex $(BUILD)/

clean:
	rm -rf $(BUILD) Sources/Widget/CodaPluginsWidget.xcodeproj