#pragma once

#import <UIKit/UIKit.h>

@interface AxsDeskCatConfig : NSObject
+ (instancetype)axs_deskcat_shared;
- (BOOL)axs_deskcat_isEnabled;
- (id)axs_deskcat_valueForKey:(NSString *)key defaultValue:(id)defaultValue;
- (void)axs_deskcat_reload;

// 带类型和范围的读取，调用点不必重复判类型、夹范围。
- (NSString *)axs_deskcat_coat;
- (CGFloat)axs_deskcat_scale;
- (CGFloat)axs_deskcat_sleepMinutes;
- (BOOL)axs_deskcat_isLocked;
- (BOOL)axs_deskcat_followKeys;
- (BOOL)axs_deskcat_showsDesk;
- (BOOL)axs_deskcat_pausesWhenLocked;
@end
