#import "AxsDeskCatRootListController.h"
#import "AxsDeskCatPreferences.h"
#import <Preferences/PSSpecifier.h>
#import <UIKit/UIKit.h>
#import <math.h>

@interface AxsDeskCatRootListController ()
/// key → @{@"title":…, @"values":…, @"names":…}
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSDictionary *> *axs_deskcatCyclers;
@end

@implementation AxsDeskCatRootListController

- (NSMutableArray *)specifiers {
    if (!_specifiers) {
        self.axs_deskcatCyclers = [NSMutableDictionary dictionary];
        NSMutableArray *items = [[self loadSpecifiersFromPlistName:@"AxsDeskCatRoot"
                                                           target:self] mutableCopy];

        [items addObject:[PSSpecifier preferenceSpecifierNamed:@"外观"
                                                        target:self
                                                           set:nil
                                                           get:nil
                                                        detail:nil
                                                          cell:PSGroupCell
                                                          edit:nil]];
        [self axs_deskcat_addCyclerWithKey:@"coat" title:@"毛色"
                                    values:@[@"tuxedo", @"orange", @"tabby", @"calico", @"white", @"blue"]
                                     names:@[@"奶牛猫", @"橘猫", @"狸花猫", @"三花猫", @"白猫", @"蓝灰猫"]
                                        to:items];
        [self axs_deskcat_addCyclerWithKey:@"scale" title:@"大小"
                                    values:@[@0.45, @0.62, @0.85, @1.0]
                                     names:@[@"小", @"中", @"大", @"超大"]
                                        to:items];
        [self axs_deskcat_addCyclerWithKey:@"sleepMinutes" title:@"睡着时间"
                                    values:@[@1, @2, @5, @15, @120]
                                     names:@[@"1 分钟", @"2 分钟", @"5 分钟", @"15 分钟", @"几乎不睡"]
                                        to:items];

        [items addObject:[PSSpecifier preferenceSpecifierNamed:@"关于我们" target:self
                     set:nil get:nil detail:nil cell:PSGroupCell edit:nil]];
        [self axs_deskcat_addButton:@"Sileo 越狱源" action:@selector(axs_deskcat_openRepository:) to:items];
        [self axs_deskcat_addButton:@"TG分享频道" action:@selector(axs_deskcat_openTelegram:) to:items];
        [self axs_deskcat_addButton:@"QQ交流群组" action:@selector(axs_deskcat_openQQ:) to:items];
        _specifiers = items;
    }
    return _specifiers;
}

#pragma mark - 单值循环行

/// 面板里做「列表选择」要么另开 detail plist，要么自定义 cell。
/// 这里用最省事也最稳的一种：一行按钮，点一下切到下一个值，标题直接显示当前值。
- (void)axs_deskcat_addCyclerWithKey:(NSString *)key
                               title:(NSString *)title
                              values:(NSArray *)values
                               names:(NSArray *)names
                                  to:(NSMutableArray *)items {
    if (key.length == 0 || values.count == 0 || values.count != names.count) return;
    self.axs_deskcatCyclers[key] = @{@"title" : title, @"values" : values, @"names" : names};

    PSSpecifier *item = [PSSpecifier preferenceSpecifierNamed:[self axs_deskcat_cyclerLabelForKey:key]
                                                       target:self
                                                          set:nil
                                                          get:nil
                                                       detail:nil
                                                         cell:PSButtonCell
                                                         edit:nil];
    item.buttonAction = @selector(axs_deskcat_cycle:);
    [item setProperty:key forKey:@"axs_deskcatCyclerKey"];
    [items addObject:item];
}

- (NSUInteger)axs_deskcat_indexOfValue:(id)value inValues:(NSArray *)values {
    if ([value isKindOfClass:[NSNumber class]]) {
        double target = [value doubleValue];
        for (NSUInteger i = 0; i < values.count; i++) {
            if (fabs([values[i] doubleValue] - target) < 0.06) return i;
        }
        return 0;
    }
    NSUInteger index = [values indexOfObject:value];
    return index == NSNotFound ? 0 : index;
}

- (id)axs_deskcat_currentValueForKey:(NSString *)key {
    id value = axs_deskcat_readPreferences()[key];
    if (value) return value;
    // 与 Tweak 侧默认值保持一致：奶牛猫、中等大小、15 分钟睡着。
    if ([key isEqualToString:@"coat"]) return @"tuxedo";
    if ([key isEqualToString:@"scale"]) return @0.62;
    if ([key isEqualToString:@"sleepMinutes"]) return @15;
    return nil;
}

- (NSString *)axs_deskcat_cyclerLabelForKey:(NSString *)key {
    NSDictionary *entry = self.axs_deskcatCyclers[key];
    NSArray *values = entry[@"values"];
    NSArray *names = entry[@"names"];
    NSUInteger index = [self axs_deskcat_indexOfValue:[self axs_deskcat_currentValueForKey:key]
                                             inValues:values];
    return [NSString stringWithFormat:@"%@：%@", entry[@"title"], names[index]];
}

- (void)axs_deskcat_cycle:(PSSpecifier *)specifier {
    NSString *key = [specifier propertyForKey:@"axs_deskcatCyclerKey"];
    NSDictionary *entry = self.axs_deskcatCyclers[key];
    NSArray *values = entry[@"values"];
    if (values.count == 0) return;

    NSUInteger index = [self axs_deskcat_indexOfValue:[self axs_deskcat_currentValueForKey:key]
                                             inValues:values];
    NSUInteger next = (index + 1) % values.count;
    axs_deskcat_writePreference(key, values[next], NULL);

    [specifier setName:[self axs_deskcat_cyclerLabelForKey:key]];
    [self reloadSpecifier:specifier animated:YES];
}

#pragma mark - 通用

- (void)axs_deskcat_addButton:(NSString *)title action:(SEL)action to:(NSMutableArray *)items {
    PSSpecifier *item = [PSSpecifier preferenceSpecifierNamed:title target:self
                          set:nil get:nil detail:nil cell:PSButtonCell edit:nil];
    item.buttonAction = action;
    [items addObject:item];
}

- (id)readPreferenceValue:(PSSpecifier *)specifier {
    NSString *key = [specifier propertyForKey:@"key"];
    if (key.length == 0) return nil;
    return axs_deskcat_readPreferences()[key] ?: [specifier propertyForKey:@"default"];
}

- (void)setPreferenceValue:(id)value specifier:(PSSpecifier *)specifier {
    NSString *key = [specifier propertyForKey:@"key"];
    if (key.length == 0) return;
    NSError *error = nil;
    if (!axs_deskcat_writePreference(key, value, &error)) {
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"设置未保存"
            message:error.localizedDescription ?: @"请检查配置文件路径和写入权限。"
            preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleDefault handler:nil]];
        [self presentViewController:alert animated:YES completion:nil];
        [self reloadSpecifiers];
    }
}

- (void)axs_deskcat_openURL:(NSURL *)url fallback:(NSURL *)fallback {
    if (!url) return;
    [[UIApplication sharedApplication] openURL:url options:@{} completionHandler:^(BOOL success) {
        if (success) return;
        if (fallback) {
            [self axs_deskcat_openURL:fallback fallback:nil];
        } else {
            UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"无法打开链接"
                message:@"请确认已安装对应应用。" preferredStyle:UIAlertControllerStyleAlert];
            [alert addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleDefault handler:nil]];
            [self presentViewController:alert animated:YES completion:nil];
        }
    }];
}

- (void)axs_deskcat_openRepository:(id)sender {
    NSString *source = @"https://axs66.github.io/pro";
    NSString *encoded = [source stringByAddingPercentEncodingWithAllowedCharacters:NSCharacterSet.URLQueryAllowedCharacterSet];
    NSURL *primary = [NSURL URLWithString:[@"sileo://source/" stringByAppendingString:encoded ?: source]];
    [self axs_deskcat_openURL:primary fallback:[NSURL URLWithString:source]];
}

- (void)axs_deskcat_openTelegram:(id)sender {
    [self axs_deskcat_openURL:[NSURL URLWithString:@"tg://resolve?domain=wxfx8"]
                   fallback:[NSURL URLWithString:@"https://t.me/wxfx8"]];
}

- (void)axs_deskcat_openQQ:(id)sender {
    [self axs_deskcat_openURL:[NSURL URLWithString:@"mqqapi://card/show_pslcard?src_type=internal&version=1&uin=678055716&card_type=group&source=qrcode"] fallback:nil];
}

@end
