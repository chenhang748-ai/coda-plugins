#!/usr/bin/env python3
# v81: playback resume after background + island artwork +1pt
import pathlib

shelf = pathlib.Path("Sources/Shelf/CodaPluginShelf.m")
text = shelf.read_text(encoding="utf-8")

old_activate = """    if (session.category == nil) return;
    if (CodaShelfAudioInterrupted || !CodaShelfPlayingNow()) return;
    [session setActive:YES error:nil];"""
new_activate = """    if (session.category == nil) return;
    BOOL foreground = UIApplication.sharedApplication.applicationState == UIApplicationStateActive;
    if (!foreground && (CodaShelfAudioInterrupted || !CodaShelfPlayingNow())) return;
    [session setActive:YES error:nil];"""
if old_activate in text:
    text = text.replace(old_activate, new_activate, 1)

old_foreground = """        CodaShelfAppBackgrounded = NO;
        if (CodaShelfPlayingNow()) {
            // 播放中不重连音频图，等它停了再说"""
new_foreground = """        CodaShelfAppBackgrounded = NO;
        CodaShelfAudioInterrupted = NO;
        [weakSelf activatePlaybackSession];
        if (CodaShelfPlayingNow()) {
            // 播放中不重连音频图，等它停了再说"""
if old_foreground in text:
    text = text.replace(old_foreground, new_foreground, 1)

old_active = """        CodaShelfAppBackgrounded = NO;
        if (CodaShelfPlayingNow()) [weakSelf activatePlaybackSession];"""
new_active = """        CodaShelfAppBackgrounded = NO;
        CodaShelfAudioInterrupted = NO;
        [weakSelf activatePlaybackSession];"""
if old_active in text:
    text = text.replace(old_active, new_active, 1)

shelf.write_text(text, encoding="utf-8")
print("shelf playback patched")

widget = pathlib.Path("Sources/Widget/CodaPluginsWidgetBundle.swift")
w = widget.read_text(encoding="utf-8")
w = w.replace("ArtworkBox(base64: context.state.artworkBase64, size: 26, circle: true)", "ArtworkBox(base64: context.state.artworkBase64, size: 27, circle: true)")
w = w.replace("ArtworkBox(base64: context.state.artworkBase64, size: 22, circle: true)", "ArtworkBox(base64: context.state.artworkBase64, size: 23, circle: true)")
widget.write_text(w, encoding="utf-8")
print("island artwork +1pt")
