#import "AxsDeskCatConfig.h"
#import "AxsDeskCatPreferences.h"

@interface AxsDeskCatConfig ()
@property (atomic, copy) NSDictionary *snapshot;
@property (nonatomic, strong) dispatch_queue_t reloadQueue;
@end

static void axs_deskcat_preferencesDidChange(CFNotificationCenterRef center, void *observer,
                                          CFStringRef name, const void *object, CFDictionaryRef info) {
    AxsDeskCatConfig *config = (__bridge AxsDeskCatConfig *)observer;
    dispatch_async(config.reloadQueue, ^{
        [config axs_deskcat_reload];
    });
}

@implementation AxsDeskCatConfig

+ (instancetype)axs_deskcat_shared {
    static AxsDeskCatConfig *instance;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[self alloc] init];
    });
    return instance;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _reloadQueue = dispatch_queue_create("com.axs.deskcat.preferences", DISPATCH_QUEUE_SERIAL);
        [self axs_deskcat_reload];
        CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(),
            (__bridge const void *)self, axs_deskcat_preferencesDidChange,
            (__bridge CFStringRef)AxsDeskCatPreferencesChanged, NULL,
            CFNotificationSuspensionBehaviorDeliverImmediately);
        // Close the window between the first read and observer registration.
        dispatch_async(_reloadQueue, ^{ [self axs_deskcat_reload]; });
    }
    return self;
}

- (void)axs_deskcat_reload {
    self.snapshot = axs_deskcat_readPreferences();
    dispatch_async(dispatch_get_main_queue(), ^{
        [[NSNotificationCenter defaultCenter] postNotificationName:AxsDeskCatPreferencesChanged object:self];
    });
}

- (id)axs_deskcat_valueForKey:(NSString *)key defaultValue:(id)defaultValue {
    return self.snapshot[key] ?: defaultValue;
}

- (BOOL)axs_deskcat_isEnabled {
    id value = [self axs_deskcat_valueForKey:@"enabled" defaultValue:@(YES)];
    return [value isKindOfClass:[NSNumber class]] ? [value boolValue] : YES;
}

- (NSNumber *)axs_deskcat_numberForKey:(NSString *)key defaultValue:(double)fallback {
    id value = [self axs_deskcat_valueForKey:key defaultValue:nil];
    return [value isKindOfClass:[NSNumber class]] ? value : @(fallback);
}

- (NSString *)axs_deskcat_coat {
    id value = [self axs_deskcat_valueForKey:@"coat" defaultValue:nil];
    if ([value isKindOfClass:[NSString class]] && [value length] > 0) return value;
    return @"tuxedo";
}

- (CGFloat)axs_deskcat_scale {
    // iPhone 屏宽只有 390pt 左右，macOS 那个 400x340 的基准必须整体缩小才放得下。
    double value = [self axs_deskcat_numberForKey:@"scale" defaultValue:0.62].doubleValue;
    return MIN(MAX(value, 0.30), 1.50);
}

- (CGFloat)axs_deskcat_sleepMinutes {
    double value = [self axs_deskcat_numberForKey:@"sleepMinutes" defaultValue:15.0].doubleValue;
    return MIN(MAX(value, 1.0), 120.0);
}

- (BOOL)axs_deskcat_isLocked {
    id value = [self axs_deskcat_valueForKey:@"locked" defaultValue:nil];
    return [value isKindOfClass:[NSNumber class]] ? [value boolValue] : NO;
}

- (BOOL)axs_deskcat_followKeys {
    id value = [self axs_deskcat_valueForKey:@"followKeys" defaultValue:nil];
    return [value isKindOfClass:[NSNumber class]] ? [value boolValue] : YES;
}

- (BOOL)axs_deskcat_showsDesk {
    id value = [self axs_deskcat_valueForKey:@"showDesk" defaultValue:nil];
    return [value isKindOfClass:[NSNumber class]] ? [value boolValue] : YES;
}

- (BOOL)axs_deskcat_pausesWhenLocked {
    id value = [self axs_deskcat_valueForKey:@"pauseOnLock" defaultValue:nil];
    return [value isKindOfClass:[NSNumber class]] ? [value boolValue] : YES;
}

- (void)dealloc {
    CFNotificationCenterRemoveEveryObserver(CFNotificationCenterGetDarwinNotifyCenter(),
                                            (__bridge const void *)self);
}

@end
