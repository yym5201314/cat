#import "AxsDeskCatScene.h"

#import <SceneKit/SceneKit.h>
#import <QuartzCore/QuartzCore.h>
#import <math.h>
#include <stdlib.h>

// ---------------------------------------------------------------------------
// 说明：网页版（cat.js）用 three.js 程序化搭了一只卡通猫。这里用 SceneKit 的
// 基本几何体把它重画一遍，比例、配色、动作和 mac 版对齐；不依赖任何网页引擎。
// ---------------------------------------------------------------------------

static const CGFloat kAxsCatHeadY = 0.72;
static const CGFloat kAxsCatHeadZ = 0.02;
static const NSUInteger kAxsCatBubbleCount = 5;

static UIColor *axs_cat_color(uint32_t rgb) {
    return [UIColor colorWithRed:((rgb >> 16) & 0xFF) / 255.0
                           green:((rgb >> 8) & 0xFF) / 255.0
                            blue:(rgb & 0xFF) / 255.0
                           alpha:1.0];
}

static SCNVector3 axs_cat_v(CGFloat x, CGFloat y, CGFloat z) {
    return SCNVector3Make((float)x, (float)y, (float)z);
}

/// 按键 code → 头顶冒出来的那个字符；画不出来的键（空格、退格、Shift）返回 nil。
static NSString *axs_cat_bubbleText(NSString *code) {
    if (code.length == 4 && [code hasPrefix:@"Key"]) {
        return [[code substringFromIndex:3] lowercaseString];
    }
    if (code.length == 6 && [code hasPrefix:@"Digit"]) {
        return [code substringFromIndex:5];
    }
    static NSDictionary<NSString *, NSString *> *symbols;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        symbols = @{
            @"Comma" : @",", @"Period" : @".", @"Slash" : @"/",
            @"Semicolon" : @";", @"Quote" : @"'", @"Minus" : @"-",
            @"Equal" : @"=", @"BracketLeft" : @"[", @"BracketRight" : @"]",
            @"Backslash" : @"\\", @"Backquote" : @"`",
        };
    });
    return symbols[code];
}

/// 毛色表照抄 cat.js 的 COATS：fur 主体、patch 白肚皮/口鼻、line 深色线、
/// eye 眼睛、whisker 胡须、stripe 尾巴条纹、inner 耳朵内侧。
static NSDictionary<NSString *, NSNumber *> *axs_cat_palette(NSString *coat) {
    static NSDictionary<NSString *, NSDictionary<NSString *, NSNumber *> *> *palettes;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        palettes = @{
            @"tuxedo" : @{@"fur" : @0x151515, @"patch" : @0xf8f6ef, @"line" : @0x8b8f86,
                          @"eye" : @0xe2b93b, @"whisker" : @0xf4f4ee, @"stripe" : @0x151515,
                          @"inner" : @0x151515},
            @"orange" : @{@"fur" : @0xe9973f, @"patch" : @0xfbe8c9, @"line" : @0x7a4312,
                          @"eye" : @0x5c8a3a, @"whisker" : @0xfffaf0, @"stripe" : @0xc26a1f,
                          @"inner" : @0xe9973f},
            @"tabby"  : @{@"fur" : @0xa08a6c, @"patch" : @0xa08a6c, @"line" : @0x3f3324,
                          @"eye" : @0x8fae4a, @"whisker" : @0xf4f0e4, @"stripe" : @0x4d3d2b,
                          @"inner" : @0xd9a79a},
            @"calico" : @{@"fur" : @0xf8f6ef, @"patch" : @0xf8f6ef, @"line" : @0x8a8676,
                          @"eye" : @0xc79a2e, @"whisker" : @0xb5b1a2, @"stripe" : @0xf8f6ef,
                          @"inner" : @0xf2b9b0},
            @"white"  : @{@"fur" : @0xf8f6ef, @"patch" : @0xf8f6ef, @"line" : @0x8a8676,
                          @"eye" : @0x5aa9c9, @"whisker" : @0xb5b1a2, @"stripe" : @0xf8f6ef,
                          @"inner" : @0xf2b9b0},
            @"blue"   : @{@"fur" : @0x8090a0, @"patch" : @0x8090a0, @"line" : @0x3c4650,
                          @"eye" : @0xe0a63a, @"whisker" : @0xf4f4ee, @"stripe" : @0x667686,
                          @"inner" : @0xc59aa0},
        };
    });
    NSDictionary *palette = palettes[coat];
    return palette ?: palettes[@"tuxedo"];
}

static void axs_cat_paint(SCNNode *node, UIColor *color) {
    if (!node.geometry) return;
    SCNMaterial *material = [SCNMaterial material];
    material.diffuse.contents = color;
    material.lightingModelName = SCNLightingModelBlinn;
    material.locksAmbientWithDiffuse = YES;
    material.specular.contents = [UIColor colorWithWhite:1.0 alpha:0.10];
    material.shininess = 0.18;
    node.geometry.materials = @[ material ];
}

static SCNNode *axs_cat_sphere(CGFloat radius, UIColor *color) {
    SCNSphere *sphere = [SCNSphere sphereWithRadius:radius];
    sphere.segmentCount = 32;
    SCNNode *node = [SCNNode nodeWithGeometry:sphere];
    axs_cat_paint(node, color);
    return node;
}

static SCNNode *axs_cat_capsule(CGFloat radius, CGFloat height, UIColor *color) {
    SCNCapsule *capsule = [SCNCapsule capsuleWithCapRadius:radius height:height];
    capsule.radialSegmentCount = 20;
    SCNNode *node = [SCNNode nodeWithGeometry:capsule];
    axs_cat_paint(node, color);
    return node;
}

static SCNNode *axs_cat_cone(CGFloat topRadius, CGFloat bottomRadius, CGFloat height, UIColor *color) {
    SCNCone *cone = [SCNCone coneWithTopRadius:topRadius bottomRadius:bottomRadius height:height];
    cone.radialSegmentCount = 24;
    SCNNode *node = [SCNNode nodeWithGeometry:cone];
    axs_cat_paint(node, color);
    return node;
}

static SCNNode *axs_cat_box(CGFloat width, CGFloat height, CGFloat length,
                            CGFloat chamfer, UIColor *color) {
    SCNBox *box = [SCNBox boxWithWidth:width height:height length:length chamferRadius:chamfer];
    SCNNode *node = [SCNNode nodeWithGeometry:box];
    axs_cat_paint(node, color);
    return node;
}

static SCNNode *axs_cat_cylinder(CGFloat radius, CGFloat height, UIColor *color) {
    SCNCylinder *cylinder = [SCNCylinder cylinderWithRadius:radius height:height];
    cylinder.radialSegmentCount = 10;
    SCNNode *node = [SCNNode nodeWithGeometry:cylinder];
    axs_cat_paint(node, color);
    return node;
}

@interface AxsDeskCatScene () <SCNSceneRendererDelegate>

@property (nonatomic, strong) SCNView *axs_deskcat_view;
@property (nonatomic, strong) SCNScene *axs_deskcat_scene;

// 需要按毛色重画的节点
@property (nonatomic, strong) NSMutableArray<SCNNode *> *axs_deskcat_furNodes;
@property (nonatomic, strong) NSMutableArray<SCNNode *> *axs_deskcat_patchNodes;
@property (nonatomic, strong) NSMutableArray<SCNNode *> *axs_deskcat_innerNodes;
@property (nonatomic, strong) NSMutableArray<SCNNode *> *axs_deskcat_eyeNodes;
@property (nonatomic, strong) NSMutableArray<SCNNode *> *axs_deskcat_whiskerNodes;
@property (nonatomic, strong) NSMutableArray<SCNNode *> *axs_deskcat_stripeNodes;

// 骨架
@property (nonatomic, strong) SCNNode *axs_deskcat_root;
@property (nonatomic, strong) SCNNode *axs_deskcat_head;
@property (nonatomic, strong) SCNNode *axs_deskcat_torso;
@property (nonatomic, strong) SCNNode *axs_deskcat_pawLeft;
@property (nonatomic, strong) SCNNode *axs_deskcat_pawRight;
@property (nonatomic, strong) SCNNode *axs_deskcat_legLeft;
@property (nonatomic, strong) SCNNode *axs_deskcat_legRight;
@property (nonatomic, strong) SCNNode *axs_deskcat_earLeft;
@property (nonatomic, strong) SCNNode *axs_deskcat_earRight;
@property (nonatomic, strong) SCNNode *axs_deskcat_desk;
@property (nonatomic, strong) SCNNode *axs_deskcat_zzz;
@property (nonatomic, strong) NSMutableArray<SCNNode *> *axs_deskcat_bubbles;
@property (nonatomic, strong) NSMutableArray<SCNText *> *axs_deskcat_bubbleTexts;
@property (nonatomic, assign) NSUInteger axs_deskcat_bubbleIndex;
@property (nonatomic, strong) NSMutableDictionary<NSString *, SCNNode *> *axs_deskcat_keyNodes;
@property (nonatomic, strong) NSMutableArray<SCNNode *> *axs_deskcat_eyeContainers;
@property (nonatomic, strong) NSMutableArray<SCNNode *> *axs_deskcat_tailSegments;

- (void)axs_buildScene;
- (void)axs_buildCamera;
- (void)axs_buildLights;
- (void)axs_buildCat;
- (void)axs_buildDesk;
- (void)axs_buildSleepMarks;
- (void)axs_buildBubblePool;
- (void)axs_noteInteraction;
- (void)axs_wake;
- (void)axs_fallAsleep;
- (void)axs_aimAtPoint:(CGPoint)point;
- (void)axs_playAct:(NSString *)name;
- (void)axs_flashKey:(NSString *)code;
- (void)axs_reachKey:(SCNNode *)key;
- (void)axs_movePaw:(SCNNode *)paw leg:(SCNNode *)leg to:(SCNVector3)target
               rest:(SCNVector3)rest ease:(CGFloat)ease;
- (void)axs_popBubble:(NSString *)text at:(SCNVector3)position;
- (void)axs_tick:(CGFloat)dt;

@end

@implementation AxsDeskCatScene {
    NSTimeInterval _lastTime;
    CGFloat _clock;
    CGFloat _blinkTimer;
    CGFloat _blinkCooldown;
    CGFloat _earTwitchTimer;
    CGFloat _lookX;
    CGFloat _lookY;
    CGFloat _lookTargetX;
    CGFloat _lookTargetY;
    CGFloat _sleepMinutes;
    CGFloat _gazeTimer;
    CGFloat _idleActTimer;
    NSTimeInterval _typingUntil;
    SCNVector3 _pawRestLeft;
    SCNVector3 _pawRestRight;
    SCNVector3 _pawTargetLeft;
    SCNVector3 _pawTargetRight;
    NSTimeInterval _pawUntilLeft;
    NSTimeInterval _pawUntilRight;
    BOOL _sleeping;
    BOOL _acting;
    BOOL _pointerDown;
    NSTimeInterval _actingUntil;
    NSTimeInterval _happyUntil;
    NSTimeInterval _lastInteraction;
    NSMutableSet<NSString *> *_litKeys;
}

#pragma mark - 构造

+ (instancetype)axs_deskcat_scene {
    AxsDeskCatScene *scene = [[self alloc] init];
    [scene axs_buildScene];
    return scene;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _axs_deskcat_furNodes = [NSMutableArray array];
        _axs_deskcat_patchNodes = [NSMutableArray array];
        _axs_deskcat_innerNodes = [NSMutableArray array];
        _axs_deskcat_eyeNodes = [NSMutableArray array];
        _axs_deskcat_whiskerNodes = [NSMutableArray array];
        _axs_deskcat_stripeNodes = [NSMutableArray array];
        _axs_deskcat_eyeContainers = [NSMutableArray array];
        _axs_deskcat_tailSegments = [NSMutableArray array];
        _axs_deskcat_keyNodes = [NSMutableDictionary dictionary];
        _axs_deskcat_bubbles = [NSMutableArray array];
        _axs_deskcat_bubbleTexts = [NSMutableArray array];
        _litKeys = [NSMutableSet set];
        _pawRestLeft = axs_cat_v(-0.13, 0.075, 0.19);
        _pawRestRight = axs_cat_v(0.13, 0.075, 0.19);
        _pawTargetLeft = _pawRestLeft;
        _pawTargetRight = _pawRestRight;
        _sleepMinutes = 15.0;
        _blinkCooldown = 2.0;
        _earTwitchTimer = 3.0;
        _gazeTimer = 1.2;
        _idleActTimer = 14.0;
        _lastInteraction = CACurrentMediaTime();
    }
    return self;
}

- (void)axs_buildScene {
    self.axs_deskcat_scene = [SCNScene scene];

    SCNView *view = [[SCNView alloc] initWithFrame:CGRectMake(0, 0, 400, 340)];
    view.scene = self.axs_deskcat_scene;
    view.backgroundColor = [UIColor clearColor];
    view.opaque = NO;
    view.allowsCameraControl = NO;
    view.userInteractionEnabled = NO;      // 触摸统一交给 GestureView
    view.antialiasingMode = SCNAntialiasingModeMultisampling4X;
    view.preferredFramesPerSecond = 30;
    view.rendersContinuously = YES;
    view.playing = YES;
    view.jitteringEnabled = NO;
    view.delegate = self;
    self.axs_deskcat_view = view;

    SCNNode *root = [SCNNode node];
    [self.axs_deskcat_scene.rootNode addChildNode:root];
    self.axs_deskcat_root = root;

    [self axs_buildCamera];
    [self axs_buildLights];
    [self axs_buildCat];
    [self axs_buildDesk];
    [self axs_buildSleepMarks];
    [self axs_buildBubblePool];

    [self axs_deskcat_setCoat:@"tuxedo"];
}

- (void)axs_buildCamera {
    SCNCamera *camera = [SCNCamera camera];
    camera.fieldOfView = 38.0;
    camera.zNear = 0.05;
    camera.zFar = 30.0;
    camera.wantsHDR = NO;
    camera.wantsExposureAdaptation = NO;
    SCNNode *node = [SCNNode node];
    node.camera = camera;
    node.position = axs_cat_v(0, 0.66, 2.05);
    node.eulerAngles = axs_cat_v(-0.12, 0, 0);
    [self.axs_deskcat_scene.rootNode addChildNode:node];
    self.axs_deskcat_view.pointOfView = node;
}

- (void)axs_buildLights {
    SCNNode *ambient = [SCNNode node];
    SCNLight *ambientLight = [SCNLight light];
    ambientLight.type = SCNLightTypeAmbient;
    ambientLight.color = [UIColor colorWithWhite:0.68 alpha:1.0];
    ambientLight.intensity = 700.0;
    ambient.light = ambientLight;
    [self.axs_deskcat_scene.rootNode addChildNode:ambient];

    SCNNode *key = [SCNNode node];
    SCNLight *keyLight = [SCNLight light];
    keyLight.type = SCNLightTypeDirectional;
    keyLight.color = [UIColor colorWithWhite:1.0 alpha:1.0];
    keyLight.intensity = 620.0;
    key.light = keyLight;
    key.eulerAngles = axs_cat_v(-0.95, -0.55, 0);
    [self.axs_deskcat_scene.rootNode addChildNode:key];

    SCNNode *fill = [SCNNode node];
    SCNLight *fillLight = [SCNLight light];
    fillLight.type = SCNLightTypeDirectional;
    fillLight.color = [UIColor colorWithRed:0.72 green:0.80 blue:1.0 alpha:1.0];
    fillLight.intensity = 260.0;
    fill.light = fillLight;
    fill.eulerAngles = axs_cat_v(-0.45, 1.9, 0);
    [self.axs_deskcat_scene.rootNode addChildNode:fill];
}

- (void)axs_buildCat {
    UIColor *fur = axs_cat_color(0x151515);
    UIColor *patch = axs_cat_color(0xf8f6ef);
    UIColor *inner = axs_cat_color(0x151515);
    UIColor *eye = axs_cat_color(0xe2b93b);

    // 身体
    SCNNode *torso = axs_cat_sphere(0.30, fur);
    torso.position = axs_cat_v(0, 0.34, -0.02);
    torso.scale = axs_cat_v(1.0, 1.02, 0.86);
    [self.axs_deskcat_root addChildNode:torso];
    self.axs_deskcat_torso = torso;
    [self.axs_deskcat_furNodes addObject:torso];

    SCNNode *belly = axs_cat_sphere(0.20, patch);
    belly.position = axs_cat_v(0, -0.04, 0.14);
    belly.scale = axs_cat_v(0.95, 1.05, 0.70);
    [torso addChildNode:belly];
    [self.axs_deskcat_patchNodes addObject:belly];

    // 后臀
    for (NSInteger side = -1; side <= 1; side += 2) {
        SCNNode *haunch = axs_cat_sphere(0.155, fur);
        haunch.position = axs_cat_v(0.20 * side, 0.19, -0.10);
        haunch.scale = axs_cat_v(0.90, 1.0, 1.0);
        [self.axs_deskcat_root addChildNode:haunch];
        [self.axs_deskcat_furNodes addObject:haunch];
    }

    // 前腿与爪子
    for (NSInteger side = -1; side <= 1; side += 2) {
        SCNNode *leg = axs_cat_capsule(0.07, 0.15, fur);
        leg.position = axs_cat_v(0.13 * side, 0.16, 0.14);
        [self.axs_deskcat_root addChildNode:leg];
        [self.axs_deskcat_furNodes addObject:leg];
        if (side < 0) self.axs_deskcat_legLeft = leg;
        else self.axs_deskcat_legRight = leg;

        SCNNode *paw = axs_cat_sphere(0.075, patch);
        paw.position = axs_cat_v(0.13 * side, 0.075, 0.19);
        paw.scale = axs_cat_v(1.0, 0.58, 1.18);
        [self.axs_deskcat_root addChildNode:paw];
        [self.axs_deskcat_patchNodes addObject:paw];
        if (side < 0) self.axs_deskcat_pawLeft = paw;
        else self.axs_deskcat_pawRight = paw;
    }

    // 头
    SCNNode *head = [SCNNode node];
    head.position = axs_cat_v(0, kAxsCatHeadY, kAxsCatHeadZ);
    [self.axs_deskcat_root addChildNode:head];
    self.axs_deskcat_head = head;

    SCNNode *skull = axs_cat_sphere(0.30, fur);
    skull.scale = axs_cat_v(0.98, 0.94, 0.92);
    [head addChildNode:skull];
    [self.axs_deskcat_furNodes addObject:skull];

    // 脸颊
    for (NSInteger side = -1; side <= 1; side += 2) {
        SCNNode *cheek = axs_cat_sphere(0.12, fur);
        cheek.position = axs_cat_v(0.115 * side, -0.065, 0.12);
        cheek.scale = axs_cat_v(1.0, 0.90, 0.85);
        [head addChildNode:cheek];
        [self.axs_deskcat_furNodes addObject:cheek];
    }

    // 口鼻
    SCNNode *muzzle = axs_cat_sphere(0.10, patch);
    muzzle.position = axs_cat_v(0, -0.075, 0.215);
    muzzle.scale = axs_cat_v(1.35, 0.82, 0.55);
    [head addChildNode:muzzle];
    [self.axs_deskcat_patchNodes addObject:muzzle];

    SCNNode *nose = axs_cat_sphere(0.024, inner);
    nose.position = axs_cat_v(0, -0.048, 0.283);
    nose.scale = axs_cat_v(1.15, 0.85, 0.8);
    [head addChildNode:nose];
    [self.axs_deskcat_innerNodes addObject:nose];

    // 眼睛（容器负责眨眼，里面放眼球和瞳孔）
    for (NSInteger side = -1; side <= 1; side += 2) {
        SCNNode *container = [SCNNode node];
        container.position = axs_cat_v(0.105 * side, 0.015, 0.225);
        [head addChildNode:container];
        [self.axs_deskcat_eyeContainers addObject:container];

        SCNNode *ball = axs_cat_sphere(0.062, eye);
        ball.scale = axs_cat_v(1.0, 1.0, 0.62);
        [container addChildNode:ball];
        [self.axs_deskcat_eyeNodes addObject:ball];

        SCNNode *pupil = axs_cat_sphere(0.023, axs_cat_color(0x141414));
        pupil.position = axs_cat_v(0, 0, 0.042);
        pupil.scale = axs_cat_v(1.0, 1.15, 0.6);
        [container addChildNode:pupil];
    }

    // 耳朵
    for (NSInteger side = -1; side <= 1; side += 2) {
        SCNNode *ear = axs_cat_cone(0.004, 0.115, 0.24, fur);
        ear.position = axs_cat_v(0.145 * side, 0.215, -0.02);
        ear.eulerAngles = axs_cat_v(0, 0, -0.30 * side);
        [head addChildNode:ear];
        [self.axs_deskcat_furNodes addObject:ear];
        if (side < 0) self.axs_deskcat_earLeft = ear;
        else self.axs_deskcat_earRight = ear;

        SCNNode *inside = axs_cat_cone(0.002, 0.075, 0.16, inner);
        inside.position = axs_cat_v(0.145 * side, 0.190, 0.022);
        inside.eulerAngles = axs_cat_v(0, 0, -0.30 * side);
        [head addChildNode:inside];
        [self.axs_deskcat_innerNodes addObject:inside];
    }

    // 胡须
    for (NSInteger side = -1; side <= 1; side += 2) {
        for (NSInteger row = 0; row < 3; row++) {
            SCNNode *whisker = axs_cat_cylinder(0.0035, 0.20, patch);
            whisker.position = axs_cat_v(0.13 * side, -0.045 - row * 0.022, 0.20);
            whisker.eulerAngles = axs_cat_v(0, 0, M_PI_2 + (0.18 - row * 0.13) * side);
            [head addChildNode:whisker];
            [self.axs_deskcat_whiskerNodes addObject:whisker];
        }
    }

    // 尾巴：一串球做链式摆动
    SCNNode *parent = self.axs_deskcat_root;
    SCNNode *previous = nil;
    for (NSInteger i = 0; i < 7; i++) {
        CGFloat radius = 0.075 - i * 0.005;
        SCNNode *segment = axs_cat_sphere(radius, fur);
        if (!previous) {
            segment.position = axs_cat_v(0, 0.33, -0.28);
            segment.eulerAngles = axs_cat_v(-0.55, 0, 0);
        } else {
            segment.position = axs_cat_v(0, radius * 1.35, -radius * 1.4);
            segment.eulerAngles = axs_cat_v(0, 0, (i % 2 == 0 ? 0.10 : -0.10));
        }
        [parent addChildNode:segment];
        [self.axs_deskcat_furNodes addObject:segment];
        [self.axs_deskcat_tailSegments addObject:segment];
        // 尾巴上的深色条纹
        if (i >= 3 && i % 2 == 1) {
            SCNNode *ring = axs_cat_sphere(radius * 1.02, axs_cat_color(0x151515));
            ring.scale = axs_cat_v(1.0, 0.45, 1.0);
            [segment addChildNode:ring];
            [self.axs_deskcat_stripeNodes addObject:ring];
        }
        previous = segment;
        parent = segment;
    }
}

- (void)axs_buildDesk {
    SCNNode *desk = [SCNNode node];
    desk.position = axs_cat_v(0, 0, 0.33);
    [self.axs_deskcat_root addChildNode:desk];
    self.axs_deskcat_desk = desk;

    SCNNode *board = axs_cat_box(0.47, 0.022, 0.175, 0.008, axs_cat_color(0x23252b));
    board.position = axs_cat_v(0, 0.012, 0);
    [desk addChildNode:board];

    // 四行十列，键位和真实键盘对应，按键时能按 code 精确点亮。
    NSArray<NSArray<NSString *> *> *rows = @[
        @[@"Digit1", @"Digit2", @"Digit3", @"Digit4", @"Digit5",
          @"Digit6", @"Digit7", @"Digit8", @"Digit9", @"Digit0"],
        @[@"KeyQ", @"KeyW", @"KeyE", @"KeyR", @"KeyT",
          @"KeyY", @"KeyU", @"KeyI", @"KeyO", @"KeyP"],
        @[@"KeyA", @"KeyS", @"KeyD", @"KeyF", @"KeyG",
          @"KeyH", @"KeyJ", @"KeyK", @"KeyL", @"Semicolon"],
        @[@"KeyZ", @"KeyX", @"KeyC", @"KeyV", @"KeyB",
          @"KeyN", @"KeyM", @"Comma", @"Period", @"Slash"],
    ];
    UIColor *keyColor = axs_cat_color(0xe9ebb6);
    for (NSInteger row = 0; row < (NSInteger)rows.count; row++) {
        NSArray<NSString *> *codes = rows[row];
        for (NSInteger column = 0; column < (NSInteger)codes.count; column++) {
            SCNNode *key = axs_cat_box(0.032, 0.014, 0.030, 0.004, keyColor);
            key.position = axs_cat_v(-0.180 + column * 0.040, 0.030, -0.060 + row * 0.040);
            [desk addChildNode:key];
            self.axs_deskcat_keyNodes[codes[column]] = key;
        }
    }

    SCNNode *mouse = axs_cat_sphere(0.052, axs_cat_color(0xd8d8cf));
    mouse.position = axs_cat_v(0.33, 0.028, 0.005);
    mouse.scale = axs_cat_v(0.85, 0.60, 1.25);
    [desk addChildNode:mouse];

    SCNNode *wheel = axs_cat_box(0.006, 0.006, 0.05, 0.002, axs_cat_color(0x8d8d86));
    wheel.position = axs_cat_v(0.33, 0.056, 0.02);
    [desk addChildNode:wheel];
}

// 键帽上方飘的白色圆角气泡：敲什么就冒什么，按池子轮换，最多同时 5 个。
- (void)axs_buildBubblePool {
    for (NSUInteger i = 0; i < kAxsCatBubbleCount; i++) {
        SCNNode *holder = [SCNNode node];
        holder.hidden = YES;
        holder.opacity = 0.0;

        SCNPlane *plane = [SCNPlane planeWithWidth:0.105 height:0.105];
        plane.cornerRadius = 0.026;
        SCNMaterial *background = [SCNMaterial material];
        background.diffuse.contents = [UIColor colorWithWhite:0.99 alpha:0.97];
        background.lightingModelName = SCNLightingModelConstant;
        plane.materials = @[ background ];
        [holder addChildNode:[SCNNode nodeWithGeometry:plane]];

        SCNText *text = [SCNText textWithString:@"A" extrusionDepth:0.0];
        text.font = [UIFont systemFontOfSize:26.0 weight:UIFontWeightBold];
        SCNMaterial *ink = [SCNMaterial material];
        ink.diffuse.contents = [UIColor colorWithWhite:0.12 alpha:1.0];
        ink.lightingModelName = SCNLightingModelConstant;
        text.materials = @[ ink ];
        SCNNode *textNode = [SCNNode nodeWithGeometry:text];
        textNode.scale = axs_cat_v(0.0026, 0.0026, 0.0026);
        textNode.position = axs_cat_v(-0.020, -0.030, 0.004);
        [holder addChildNode:textNode];

        [self.axs_deskcat_root addChildNode:holder];
        [self.axs_deskcat_bubbles addObject:holder];
        [self.axs_deskcat_bubbleTexts addObject:text];
    }
}

- (void)axs_buildSleepMarks {
    SCNText *text = [SCNText textWithString:@"z" extrusionDepth:0.0];
    text.font = [UIFont systemFontOfSize:16.0 weight:UIFontWeightBold];
    SCNMaterial *material = [SCNMaterial material];
    material.diffuse.contents = [UIColor colorWithWhite:0.18 alpha:1.0];
    material.lightingModelName = SCNLightingModelConstant;
    text.materials = @[ material ];
    SCNNode *node = [SCNNode nodeWithGeometry:text];
    node.scale = axs_cat_v(0.0045, 0.0045, 0.0045);
    node.position = axs_cat_v(0.24, 0.95, 0.05);
    node.hidden = YES;
    [self.axs_deskcat_root addChildNode:node];
    self.axs_deskcat_zzz = node;
}

#pragma mark - 毛色

- (void)axs_deskcat_setCoat:(NSString *)coatID {
    NSDictionary<NSString *, NSNumber *> *palette = axs_cat_palette(coatID);
    UIColor *fur = axs_cat_color(palette[@"fur"].unsignedIntValue);
    UIColor *patch = axs_cat_color(palette[@"patch"].unsignedIntValue);
    UIColor *inner = axs_cat_color(palette[@"inner"].unsignedIntValue);
    UIColor *eye = axs_cat_color(palette[@"eye"].unsignedIntValue);
    UIColor *whisker = axs_cat_color(palette[@"whisker"].unsignedIntValue);
    UIColor *stripe = axs_cat_color(palette[@"stripe"].unsignedIntValue);

    for (SCNNode *node in self.axs_deskcat_furNodes) axs_cat_paint(node, fur);
    for (SCNNode *node in self.axs_deskcat_patchNodes) axs_cat_paint(node, patch);
    for (SCNNode *node in self.axs_deskcat_innerNodes) axs_cat_paint(node, inner);
    for (SCNNode *node in self.axs_deskcat_eyeNodes) axs_cat_paint(node, eye);
    for (SCNNode *node in self.axs_deskcat_whiskerNodes) axs_cat_paint(node, whisker);
    for (SCNNode *node in self.axs_deskcat_stripeNodes) axs_cat_paint(node, stripe);
}

#pragma mark - 外部状态

- (void)axs_deskcat_setSleepMinutes:(CGFloat)minutes {
    _sleepMinutes = minutes;
}

- (void)axs_deskcat_setShowsDesk:(BOOL)shows {
    self.axs_deskcat_desk.hidden = !shows;
}

- (void)axs_deskcat_setPressedKeys:(NSSet<NSString *> *)keys {
    if (!keys.count) {
        _litKeys = [NSMutableSet set];
        return;
    }
    // 控制器每次给的是「当前按住的全部键」，只有这次新按下的才闪一下。
    NSMutableSet<NSString *> *current = [NSMutableSet setWithSet:keys];
    NSMutableSet<NSString *> *fresh = [NSMutableSet setWithSet:current];
    [fresh minusSet:_litKeys];
    _litKeys = current;
    _typingUntil = CACurrentMediaTime() + 0.9;
    [self axs_noteInteraction];
    for (NSString *code in fresh) [self axs_flashKey:code];
}

- (void)axs_flashKey:(NSString *)code {
    SCNNode *key = self.axs_deskcat_keyNodes[code];
    if (key) {
        [self axs_reachKey:key];
        if (key.geometry.firstMaterial) {
            SCNMaterial *material = key.geometry.firstMaterial;
            material.emission.contents = [UIColor colorWithRed:1.0 green:0.66 blue:0.18 alpha:1.0];
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.14 * NSEC_PER_SEC)),
                           dispatch_get_main_queue(), ^{
                material.emission.contents = [UIColor blackColor];
            });
        }
    } else {
        // 画不出来的键（空格、退格、Shift）也让右爪往键盘中间按一下，别一动不动。
        _pawTargetRight = axs_cat_v(0.08, 0.070, 0.385);
        _pawUntilRight = CACurrentMediaTime() + 0.16;
    }

    NSString *text = axs_cat_bubbleText(code);
    if (text.length == 0) return;
    CGFloat kx = key ? key.position.x + self.axs_deskcat_desk.position.x : 0.0;
    CGFloat ky = key ? key.position.y + self.axs_deskcat_desk.position.y : 0.03;
    CGFloat kz = key ? key.position.z + self.axs_deskcat_desk.position.z : 0.33;
    [self axs_popBubble:text at:axs_cat_v(kx, ky + 0.11, kz + 0.05)];
}

- (void)axs_reachKey:(SCNNode *)key {
    if (!key) return;
    // key.position 是相对桌面的，桌面挂在 root 的 (0, 0, 0.33) 上。
    CGFloat x = key.position.x + self.axs_deskcat_desk.position.x;
    CGFloat z = key.position.z + self.axs_deskcat_desk.position.z + 0.015;
    NSTimeInterval now = CACurrentMediaTime();
    // 爪子落在键帽上方一点：再低就陷进键盘板里了。
    SCNVector3 target = axs_cat_v(x, 0.070, z);
    if (x < 0.0) {
        _pawTargetLeft = target;
        _pawUntilLeft = now + 0.16;
    } else {
        _pawTargetRight = target;
        _pawUntilRight = now + 0.16;
    }
}

- (void)axs_movePaw:(SCNNode *)paw leg:(SCNNode *)leg to:(SCNVector3)target
               rest:(SCNVector3)rest ease:(CGFloat)ease {
    if (!paw) return;
    SCNVector3 p = paw.position;
    p = SCNVector3Make(p.x + (target.x - p.x) * ease,
                       p.y + (target.y - p.y) * ease,
                       p.z + (target.z - p.z) * ease);
    paw.position = p;
    if (!leg) return;
    // 腿只跟一半，看起来是伸出去够键，而不是爪子飞出去。
    CGFloat side = (paw == self.axs_deskcat_pawLeft) ? -0.13 : 0.13;
    leg.position = axs_cat_v(side + (p.x - rest.x) * 0.55,
                             0.16 + (p.y - rest.y) * 0.55,
                             0.14 + (p.z - rest.z) * 0.55);
}

- (void)axs_popBubble:(NSString *)text at:(SCNVector3)position {
    if (text.length == 0 || self.axs_deskcat_bubbles.count == 0) return;
    NSUInteger index = self.axs_deskcat_bubbleIndex % self.axs_deskcat_bubbles.count;
    self.axs_deskcat_bubbleIndex = index + 1;
    SCNNode *holder = self.axs_deskcat_bubbles[index];
    SCNText *geometry = self.axs_deskcat_bubbleTexts[index];
    if (![geometry isKindOfClass:[SCNText class]]) return;
    geometry.string = text;

    [holder removeAllActions];
    holder.hidden = NO;
    holder.opacity = 1.0;
    holder.position = position;
    holder.scale = axs_cat_v(0.6, 0.6, 1.0);
    SCNAction *pop = [SCNAction sequence:@[
        [SCNAction scaleTo:1.0 duration:0.12],
        [SCNAction waitForDuration:0.34],
        [SCNAction fadeOutWithDuration:0.34],
        [SCNAction runBlock:^(SCNNode *n) { n.hidden = YES; } queue:dispatch_get_main_queue()],
    ]];
    SCNAction *rise = [SCNAction sequence:@[
        [SCNAction waitForDuration:0.30],
        [SCNAction moveByX:0.0 y:0.07 z:0.0 duration:0.50],
    ]];
    [holder runAction:[SCNAction group:@[ pop, rise ]]];
}

- (void)setAxs_deskcat_paused:(BOOL)paused {
    _axs_deskcat_paused = paused;
    self.axs_deskcat_view.playing = !paused;
}

- (void)axs_noteInteraction {
    _lastInteraction = CACurrentMediaTime();
    if (_sleeping) [self axs_wake];
}

- (void)axs_wake {
    _sleeping = NO;
    self.axs_deskcat_zzz.hidden = YES;
}

- (void)axs_fallAsleep {
    if (_sleeping) return;
    _sleeping = YES;
    self.axs_deskcat_zzz.hidden = NO;
}

#pragma mark - 触摸

- (void)axs_deskcat_pointerDownAtPoint:(CGPoint)point {
    _pointerDown = YES;
    [self axs_noteInteraction];
    [self axs_aimAtPoint:point];
    _happyUntil = CACurrentMediaTime() + 1.1;
}

- (void)axs_deskcat_pointerMoveToPoint:(CGPoint)point {
    [self axs_aimAtPoint:point];
}

- (void)axs_deskcat_pointerUpAtPoint:(CGPoint)point {
    _pointerDown = NO;
    [self axs_aimAtPoint:point];
}

- (void)axs_aimAtPoint:(CGPoint)point {
    CGSize size = self.axs_deskcat_view.bounds.size;
    if (size.width <= 0.0 || size.height <= 0.0) return;
    CGFloat nx = point.x / size.width - 0.5;
    CGFloat ny = 0.44 - point.y / size.height;
    _lookTargetX = MAX(-0.7, MIN(0.7, nx * 1.8));
    _lookTargetY = MAX(-0.5, MIN(0.7, ny * 2.2));
}

#pragma mark - 指令

- (void)axs_deskcat_spin {
    [self axs_noteInteraction];
    SCNAction *spin = [SCNAction rotateByX:0 y:M_PI * 2 z:0 duration:1.05];
    spin.timingMode = SCNActionTimingModeEaseInEaseOut;
    [self.axs_deskcat_root runAction:spin];
}

- (void)axs_deskcat_sleepNow {
    _lastInteraction = CACurrentMediaTime();
    [self axs_fallAsleep];
}

- (void)axs_deskcat_performAct:(NSString *)name {
    [self axs_noteInteraction];
    [self axs_playAct:name];
}

// 自己给自己找点事做：不刷新交互时间，所以不会阻止它自己睡着。
- (void)axs_playAct:(NSString *)name {
    _acting = YES;
    _actingUntil = CACurrentMediaTime() + 2.0;

    if ([name isEqualToString:@"stretch"]) {
        SCNAction *up = [SCNAction scaleTo:1.14 duration:0.45];
        up.timingMode = SCNActionTimingModeEaseInEaseOut;
        SCNAction *down = [SCNAction scaleTo:1.0 duration:0.55];
        down.timingMode = SCNActionTimingModeEaseInEaseOut;
        [self.axs_deskcat_torso runAction:
            [SCNAction sequence:@[ up, [SCNAction waitForDuration:0.25], down ]]];
        SCNAction *lift = [SCNAction rotateToX:0.10 y:0 z:0 duration:0.45];
        lift.timingMode = SCNActionTimingModeEaseInEaseOut;
        SCNAction *back = [SCNAction rotateToX:0 y:0 z:0 duration:0.55];
        back.timingMode = SCNActionTimingModeEaseInEaseOut;
        [self.axs_deskcat_head runAction:
            [SCNAction sequence:@[ lift, [SCNAction waitForDuration:0.25], back ]]];
    } else if ([name isEqualToString:@"groom"]) {
        SCNAction *down = [SCNAction rotateToX:0.34 y:0.14 z:0 duration:0.32];
        down.timingMode = SCNActionTimingModeEaseInEaseOut;
        SCNAction *side = [SCNAction rotateToX:0.30 y:-0.16 z:0 duration:0.30];
        side.timingMode = SCNActionTimingModeEaseInEaseOut;
        SCNAction *back = [SCNAction rotateToX:0 y:0 z:0 duration:0.34];
        back.timingMode = SCNActionTimingModeEaseInEaseOut;
        [self.axs_deskcat_head runAction:
            [SCNAction sequence:@[ down, side, down, side, back ]]];
    } else if ([name isEqualToString:@"roll"]) {
        SCNAction *left = [SCNAction rotateToX:0 y:0 z:0.22 duration:0.36];
        left.timingMode = SCNActionTimingModeEaseInEaseOut;
        SCNAction *right = [SCNAction rotateToX:0 y:0 z:-0.22 duration:0.42];
        right.timingMode = SCNActionTimingModeEaseInEaseOut;
        SCNAction *back = [SCNAction rotateToX:0 y:0 z:0 duration:0.36];
        back.timingMode = SCNActionTimingModeEaseInEaseOut;
        [self.axs_deskcat_root runAction:
            [SCNAction sequence:@[ left, right, left, back ]]];
    }
}

#pragma mark - 每帧动画

- (void)renderer:(id<SCNSceneRenderer>)renderer updateAtTime:(NSTimeInterval)time {
    if (self.axs_deskcat_paused) {
        _lastTime = time;
        return;
    }
    if (_lastTime <= 0.0) {
        _lastTime = time;
        return;
    }
    CGFloat dt = (CGFloat)(time - _lastTime);
    _lastTime = time;
    if (dt > 0.25) dt = 0.25;      // 卡顿或后台回来时别让动作跳帧
    [self axs_tick:dt];
}

- (void)axs_tick:(CGFloat)dt {
    _clock += dt;
    NSTimeInterval now = CACurrentMediaTime();
    if (_acting && now > _actingUntil) _acting = NO;

    // 睡着计时
    if (!_sleeping && _sleepMinutes > 0.0 &&
        (now - _lastInteraction) > _sleepMinutes * 60.0) {
        [self axs_fallAsleep];
    }

    BOOL typing = now < _typingUntil;
    CGFloat breatheSpeed = _sleeping ? 1.2 : 2.6;
    CGFloat breatheDepth = _sleeping ? 0.030 : 0.020;

    if (!_acting) {
        CGFloat breathe = 1.0 + breatheDepth * (CGFloat)sin(_clock * breatheSpeed);
        self.axs_deskcat_torso.scale = axs_cat_v(1.0, 1.02 * breathe, 0.86);
    }
    // 脑袋跟着呼吸轻微上下浮动，不然整只猫像一张静止的图。
    self.axs_deskcat_head.position =
        axs_cat_v(0, kAxsCatHeadY + 0.012 * (CGFloat)sin(_clock * 1.7), kAxsCatHeadZ);

    // 尾巴摆动
    NSUInteger index = 0;
    for (SCNNode *segment in self.axs_deskcat_tailSegments) {
        CGFloat phase = _clock * (_sleeping ? 1.0 : 2.6) - index * 0.42;
        CGFloat amplitude = 0.42 / (1.0 + index * 0.26);
        SCNVector3 euler = segment.eulerAngles;
        if (index == 0) {
            euler.x = -0.55f + (float)(0.10 * sin(phase));
        } else {
            euler.z = (float)((index % 2 == 0 ? 0.10 : -0.10) + amplitude * sin(phase));
        }
        segment.eulerAngles = euler;
        index += 1;
    }

    // 视线：打字时低头看键盘，手指按着时跟手指，其余时间自己东张西望。
    if (typing) {
        _lookTargetX = 0.18;
        _lookTargetY = -0.62;
    } else if (!_pointerDown) {
        _gazeTimer -= dt;
        if (_gazeTimer <= 0.0) {
            _gazeTimer = 2.6 + (CGFloat)arc4random_uniform(400) / 100.0;
            _lookTargetX = ((CGFloat)arc4random_uniform(201) - 100.0) / 100.0 * 0.55;
            _lookTargetY = ((CGFloat)arc4random_uniform(121) - 60.0) / 100.0 * 0.35;
        }
    }

    // 没人理它的时候，自己伸懒腰 / 洗脸 / 打个滚。
    _idleActTimer -= dt;
    if (_idleActTimer <= 0.0) {
        _idleActTimer = 16.0 + (CGFloat)arc4random_uniform(2400) / 100.0;
        if (!_sleeping && !_acting && !typing && !_pointerDown) {
            NSArray<NSString *> *acts = @[@"stretch", @"groom", @"roll", @"stretch"];
            [self axs_playAct:acts[arc4random_uniform((uint32_t)acts.count)]];
        }
    }

    // 头部：看向手指 / 睡着时垂头
    CGFloat lookEase = MIN(1.0, dt * 5.0);
    _lookX += (_lookTargetX - _lookX) * lookEase;
    _lookY += (_lookTargetY - _lookY) * lookEase;
    if (!_acting) {
        CGFloat headX = _sleeping ? 0.26 : (-0.05 - _lookY * 0.28);
        CGFloat headY = _sleeping ? 0.10 : _lookX * 0.55;
        self.axs_deskcat_head.eulerAngles = axs_cat_v(headX, headY, 0);
    }

    // 眨眼 / 闭眼
    CGFloat shut = 1.0;
    if (_sleeping) {
        shut = 0.10;
    } else if (now < _happyUntil) {
        shut = 0.45;
    } else {
        _blinkCooldown -= dt;
        if (_blinkCooldown <= 0.0) {
            _blinkTimer = 0.14;
            _blinkCooldown = 2.4 + (CGFloat)arc4random_uniform(320) / 100.0;
        }
        if (_blinkTimer > 0.0) {
            _blinkTimer -= dt;
            shut = 0.12;
        }
    }
    CGFloat eyeEase = MIN(1.0, dt * 26.0);
    for (SCNNode *container in self.axs_deskcat_eyeContainers) {
        CGFloat current = container.scale.y;
        container.scale = axs_cat_v(1.0, current + (shut - current) * eyeEase, 1.0);
    }

    // 前爪：有键按下就伸到那个键上，松开后回位；腿跟着走一半。
    CGFloat pawEase = MIN(1.0, dt * 26.0);
    SCNVector3 leftTarget = (now < _pawUntilLeft) ? _pawTargetLeft : _pawRestLeft;
    SCNVector3 rightTarget = (now < _pawUntilRight) ? _pawTargetRight : _pawRestRight;
    [self axs_movePaw:self.axs_deskcat_pawLeft leg:self.axs_deskcat_legLeft
                   to:leftTarget rest:_pawRestLeft ease:pawEase];
    [self axs_movePaw:self.axs_deskcat_pawRight leg:self.axs_deskcat_legRight
                   to:rightTarget rest:_pawRestRight ease:pawEase];

    // 耳朵偶尔抖一下
    _earTwitchTimer -= dt;
    if (_earTwitchTimer <= 0.0) {
        _earTwitchTimer = 2.6 + (CGFloat)arc4random_uniform(400) / 100.0;
        SCNAction *twitch = [SCNAction rotateByX:0 y:0 z:0.16 duration:0.09];
        SCNAction *back = [SCNAction rotateByX:0 y:0 z:-0.16 duration:0.16];
        SCNNode *ear = (arc4random_uniform(2) == 0) ? self.axs_deskcat_earLeft : self.axs_deskcat_earRight;
        [ear runAction:[SCNAction sequence:@[ twitch, back ]]];
    }

    // 睡着的 Z 字
    if (_sleeping) {
        CGFloat phase = (CGFloat)fmod(_clock * 0.55, 1.0);
        self.axs_deskcat_zzz.position = axs_cat_v(0.24 + phase * 0.10, 0.92 + phase * 0.22, 0.05);
        self.axs_deskcat_zzz.opacity = (CGFloat)(sin(phase * M_PI));
    } else {
        self.axs_deskcat_zzz.opacity = 0.0;
    }
}

@end
