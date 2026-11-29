#pragma once

#import <Foundation/Foundation.h>

/**
 * 按键 code 全表。Keys 侧按它拼 Darwin 通知名，SpringBoard 侧按它注册观察者，
 * 两边必须一一对应，所以放在同一个头文件里。
 *
 * 命名沿用 DOM KeyboardEvent.code：KeyA、Digit1、Semicolon……
 */
static inline NSArray<NSString *> *axs_deskcat_key_codes(void) {
    return @[
        @"KeyA", @"KeyB", @"KeyC", @"KeyD", @"KeyE", @"KeyF", @"KeyG",
        @"KeyH", @"KeyI", @"KeyJ", @"KeyK", @"KeyL", @"KeyM", @"KeyN",
        @"KeyO", @"KeyP", @"KeyQ", @"KeyR", @"KeyS", @"KeyT", @"KeyU",
        @"KeyV", @"KeyW", @"KeyX", @"KeyY", @"KeyZ",
        @"Digit0", @"Digit1", @"Digit2", @"Digit3", @"Digit4",
        @"Digit5", @"Digit6", @"Digit7", @"Digit8", @"Digit9",
        @"Space", @"Enter", @"Tab", @"Backspace", @"ShiftLeft",
        @"Minus", @"Equal", @"BracketLeft", @"BracketRight", @"Backslash",
        @"Semicolon", @"Quote", @"Comma", @"Period", @"Slash", @"Backquote",
    ];
}

/// Darwin 通知名：方向 + code 全在名字里，因为通知中心不传 payload。
static inline NSString *axs_deskcat_key_notification_name(NSString *code, BOOL down) {
    return [NSString stringWithFormat:@"com.axs.deskcat.k%@.%@", down ? @"d" : @"u", code];
}
