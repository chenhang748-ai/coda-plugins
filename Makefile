ROOT := $(shell pwd)
SDK ?= $(shell xcrun --sdk iphoneos --show-sdk-path)
TARGET := arm64-apple-ios16.2
BUILD := $(ROOT)/build

CFLAGS := -target $(TARGET) -isysroot $(SDK) -fobjc-arc -O2 -Wall
SWIFTFLAGS := -target $(TARGET) -sdk $(SDK) -O -swift-version 5

.PHONY: all dylibs widget intents clean

all: prepare dylibs widget intents metadata

prepare:
	python3 Scripts/patch_lyrics_v83.py
	python3 Scripts/patch_lyrics_v84.py
	python3 Scripts/patch_lyrics_v85.py
	python3 Scripts/patch_lyrics_v91.py
	python3 Scripts/patch_lyrics_v92.py
	python3 Scripts/patch_lyrics_v93.py
	python3 Scripts/patch_lyrics_v94.py
	python3 Scripts/patch_shelf_interrupt.py
	python3 Scripts/patch_lyrics_v96.py
	python3 Scripts/patch_live_keepalive.py

$(BUILD):
	mkdir -p $(BUILD)

dylibs: $(BUILD)/CodaAutoPlay.dylib $(BUILD)/CodaLiveActivity.dylib $(BUILD)/CodaPluginShelf.dylib $(BUILD)/CodaAutoNext.dylib $(BUILD)/CodaArtRound.dylib

$(BUILD)/CodaPluginShelf.dylib: Sources/Shelf/CodaPluginShelf.m | $(BUILD)
	clang $(CFLAGS) -dynamiclib \
		-framework Foundation -framework UIKit -framework CoreGraphics -framework QuartzCore \
		-framework AVFoundation -framework AVFAudio -framework MediaPlayer \
		-install_name @rpath/CodaPluginShelf.dylib \
		-o $@ $<

$(BUILD)/CodaAutoPlay.dylib: Sources/AutoPlay/CodaAutoPlay.m | $(BUILD)
	clang $(CFLAGS) -dynamiclib \
		-framework Foundation -framework UIKit -framework AVFoundation -framework MediaPlayer -framework QuartzCore \
		-install_name @rpath/CodaAutoPlay.dylib \
		-o $@ $<

$(BUILD)/CodaAutoNext.dylib: Sources/AutoNext/CodaAutoNext.m | $(BUILD)
	clang $(CFLAGS) -dynamiclib \
		-framework Foundation -framework UIKit -framework MediaPlayer \
		-install_name @rpath/CodaAutoNext.dylib \
		-o $@ $<

$(BUILD)/CodaArtRound.dylib: Sources/ArtRound/CodaArtRound.m | $(BUILD)
	clang $(CFLAGS) -dynamiclib \
		-framework Foundation -framework UIKit -framework MediaPlayer -framework CoreGraphics -framework QuartzCore \
		-install_name @rpath/CodaArtRound.dylib \
		-o $@ $<

$(BUILD)/Bootstrap.o: Sources/LiveActivity/Bootstrap.c | $(BUILD)
	clang $(CFLAGS) -c -o $@ $<

$(BUILD)/CodaArtworkCapture.o: Sources/LiveActivity/CodaArtworkCapture.m | $(BUILD)
	clang $(CFLAGS) -c -o $@ $<

$(BUILD)/CodaHostBridge.o: Sources/LiveActivity/CodaHostBridge.m | $(BUILD)
	clang $(CFLAGS) -c -o $@ $<

$(BUILD)/CodaLiveHostNotify.o: Sources/LiveActivity/CodaLiveHostNotify.m | $(BUILD)
	clang $(CFLAGS) -c -o $@ $<

$(BUILD)/CodaLiveActivity.dylib: Sources/LiveActivity/CodaPluginsActivityAttributes.swift \
                                 Sources/LiveActivity/CodaLiveActivity.swift \
                                 Sources/LiveActivity/CodaLyricBatch.swift \
                                 Sources/LiveActivity/CodaBackgroundKeeper.swift \
                                 Sources/LiveActivity/CodaLiveControlIntents.swift \
                                 Sources/LiveActivity/CodaExit.swift \
                                 $(BUILD)/CodaArtworkCapture.o \
                                 $(BUILD)/CodaHostBridge.o \
                                 $(BUILD)/CodaLiveHostNotify.o \
                                 $(BUILD)/Bootstrap.o | $(BUILD)
	swiftc $(SWIFTFLAGS) -module-name CodaPluginsLiveActivityV2 -emit-library -o $@ \
		Sources/LiveActivity/CodaPluginsActivityAttributes.swift \
		Sources/LiveActivity/CodaLiveActivity.swift \
		Sources/LiveActivity/CodaLyricBatch.swift \
		Sources/LiveActivity/CodaBackgroundKeeper.swift \
		Sources/LiveActivity/CodaLiveControlIntents.swift \
		Sources/LiveActivity/CodaExit.swift \
		$(BUILD)/CodaArtworkCapture.o \
		$(BUILD)/CodaHostBridge.o \
		$(BUILD)/CodaLiveHostNotify.o \
		$(BUILD)/Bootstrap.o \
		-framework UIKit -framework MediaPlayer -framework ActivityKit -framework AppIntents -framework CoreLocation \
		-Xlinker -install_name -Xlinker @rpath/CodaLiveActivity.dylib

intents: $(BUILD)/CodaIntents.dylib

$(BUILD)/CodaIntents.o: Sources/Intents/CodaIntents.swift | $(BUILD)
	swiftc $(SWIFTFLAGS) -module-name CodaIOS -parse-as-library -c -o $@ \
		Sources/Intents/CodaIntents.swift \
		-framework AppIntents -framework MediaPlayer -framework AVFoundation -framework UIKit

$(BUILD)/CodaIntents.dylib: $(BUILD)/CodaIntents.o
	swiftc $(SWIFTFLAGS) -emit-library -o $@ $(BUILD)/CodaIntents.o \
		-framework AppIntents -framework MediaPlayer -framework AVFoundation -framework UIKit \
		-Xlinker -install_name -Xlinker @rpath/CodaIntents.dylib

metadata:
	cd Sources/Intents && xcodegen generate
	xcodebuild -project Sources/Intents/CodaIntentsStub.xcodeproj \
		-scheme CodaIntentsStub \
		-configuration Release \
		-sdk iphoneos \
		-derivedDataPath $(BUILD)/DerivedIntents \
		CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO \
		build
	rm -rf $(BUILD)/Metadata.appintents
	cp -R $(BUILD)/DerivedIntents/Build/Products/Release-iphoneos/CodaIOS.app/Metadata.appintents $(BUILD)/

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
