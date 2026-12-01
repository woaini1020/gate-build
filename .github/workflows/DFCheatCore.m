//
// DFCheatCore.m — 引擎中枢实现
//
// 职责：
//   ① 拿内核读写（kfd）
//   ② 连游戏进程（physrw 后端，免越狱）
//   ③ 自动扫描相机/实体（失败则用 Null 后端演示）
//   ④ 定时刷新数据（DF_DATA_HZ）
//   ⑤ 对外提供快照给渲染层
//
#import "DFCheatCore.h"
#import "DFGameLink.h"
#include "DFKernelBridge.h"
#include "DFAutoScan.h"
#include "DFConfig.h"
#include "DFLog.h"
#include <stdlib.h>
#include <string.h>

// 由 kfd_wire.c 提供
extern bool kfdwire_init(void *info);
extern bool kfdwire_selftest(void);

@interface DFCheatCore ()
@property (nonatomic, assign) DFGameLink *link;
@property (nonatomic, assign) DFEntity *ents;
@property (nonatomic, assign) int entsCap;
@property (nonatomic, assign) int entsN;
@property (nonatomic, assign) DFCamera cam;
@property (nonatomic, assign) BOOL hasCam;
@property (nonatomic, assign) DFVec2 aimPoint;
@property (nonatomic, assign) BOOL aimValid;
@property (nonatomic, assign) BOOL running;
@property (nonatomic, assign) NSTimer *dataTimer;
@property (nonatomic, assign) CFTimeInterval lastFrame;
@property (nonatomic, assign) int fpsCounter;
@property (nonatomic, assign) int fpsValue;
@end

@implementation DFCheatCore

+ (instancetype)shared {
    static DFCheatCore *s;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        s = [[DFCheatCore alloc] init];
        s->_entsCap = 64;
        s->_ents = calloc((size_t)s->_entsCap, sizeof(DFEntity));
        s->_statusText = @"未启动";
        s->_settings = (DFCheatSettings){
            .espOn = YES, .boxOn = YES, .skelOn = YES, .healthOn = YES,
            .distOn = YES, .aimOn = NO, .teamCheck = YES, .showFps = YES,
            .aimAlpha = DF_AIM_SMOOTH_ALPHA,
            .aimMaxStep = DF_AIM_MAX_STEP_PX,
            .aimFov = DF_AIM_FOV_DEG,
        };
    });
    return s;
}

// ---------------- 生命周期 ----------------
- (void)start {
    if (self.running) return;
    self.running = YES;
    DFLog("==== DFCheat 启动 ====");

#if DF_ENABLE_KERNEL
    // ① 内核读写
    if (kfdwire_init(NULL)) {
        _kernelReady = YES;
        DFLog("内核读写就绪");
        if (!kfdwire_selftest()) DFLog("内核自检失败（magic 不符）");
    } else {
        _kernelReady = NO;
        DFLog("内核读写不可用 → 使用演示后端");
    }
#else
    _kernelReady = NO;
    DFLog("内核功能已禁用");
#endif

    // ② 连游戏
    if (_kernelReady && [self attachGame]) {
        DFLog("已连接游戏进程");
    } else {
        DFLog("未连接游戏 → 演示模式");
    }

    // ③ 数据循环
    NSTimeInterval interval = 1.0 / (double)DF_DATA_HZ;
    self.dataTimer = [NSTimer scheduledTimerWithTimeInterval:interval
                                                      target:self
                                                    selector:@selector(tickData)
                                                    userInfo:nil
                                                     repeats:YES];
    self.lastFrame = CACurrentMediaTime();
    _statusText = _kernelReady ? @"内核就绪" : @"演示模式";
}

- (void)stop {
    self.running = NO;
    [self.dataTimer invalidate];
    self.dataTimer = nil;
    DFKBDeinit();
    DFLog("已停止");
}

// ---------------- 连接 ----------------
- (BOOL)attachGame {
    if (self.link) return YES;

    // 先试 physrw 后端（免越狱）
    DFGameLink *phys = DFGameLinkPhysCreate();
    if (phys && phys->attach(phys, DF_GAME_BUNDLE)) {
        self.link = phys;
        _gameAttached = YES;
        DFLog("physrw 后端已连接");
        return YES;
    }

    // 兜底：Null 演示后端
    DFGameLink *nulls = DFGameLinkNullCreate();
    if (nulls && nulls->attach(nulls, DF_GAME_BUNDLE)) {
        self.link = nulls;
        _gameAttached = NO;
        DFLog("使用 Null 演示后端");
        return YES;
    }
    return NO;
}

// ---------------- 扫描 ----------------
- (BOOL)runAutoScan {
#if DF_ENABLE_AUTOSCAN
    DFLog("开始自动扫描…（可能需要数秒）");
    // 扫描器需要读内存回调；这里用 link 的读取能力包装
    // 简化：先由 DFGameLinkPhys 提供 scan 支持，不支持则跳过
    extern DFAutoScanResult DFAutoScanWithLink(DFGameLink *L);
    if (!self.link) { DFLog("未连接，无法扫描"); return NO; }
    DFAutoScanResult r = DFAutoScanWithLink(self.link);
    DFLog("扫描结果: %s", r.note);
    if (r.foundViewProj) DFLog("  相机矩阵 @0x%llx", (unsigned long long)r.viewProjAddr);
    if (r.foundEntities) DFLog("  实体表 @0x%llx 步长 0x%x",
                               (unsigned long long)r.entityBase, r.entityStride);
    _statusText = r.foundViewProj ? @"扫描完成" : @"扫描未命中";
    return r.foundViewProj || r.foundEntities;
#else
    DFLog("自动扫描已禁用");
    return NO;
#endif
}

- (void)resetScan {
    DFLog("扫描状态已重置");
    _statusText = @"已重置";
}

// ---------------- 数据刷新 ----------------
- (void)tickData {
    if (!self.link) { [self attachGame]; return; }

    // FPS 统计
    CFTimeInterval now = CACurrentMediaTime();
    double dt = now - self.lastFrame;
    self.lastFrame = now;
    self.fpsCounter++;
    if (dt > 0) {
        static double acc = 0;
        acc += dt;
        if (acc >= 1.0) {
            self.fpsValue = self.fpsCounter;
            _fps = self.fpsValue;
            self.fpsCounter = 0;
            acc = 0;
        }
    }

    // 相机
    DFCamera cam;
    memset(&cam, 0, sizeof(cam));
    if (self.link->readCamera && self.link->readCamera(self.link, &cam)) {
        self.cam = cam;
        self.hasCam = YES;
    } else {
        self.hasCam = NO;
    }

    // 实体
    int n = 0;
    if (self.link->readEntities) {
        n = self.link->readEntities(self.link, self.ents, self.entsCap);
    }
    self.entsN = n;
    _entityCount = n;

    // 自瞄目标
    self.aimValid = NO;
    if (self.settings.aimOn && self.hasCam && n > 0) {
        DFVec2 cross = (DFVec2){self.cam.screenW * 0.5f, self.cam.screenH * 0.5f};
        DFVec2 tgt;
        DFCamera aimCam = self.cam;
        aimCam.fovDeg = self.settings.aimFov;
        int idx = df_pick_target(&aimCam, self.ents, n,
                                 self.settings.teamCheck ? true : false,
                                 cross,
                                 DF_AIM_MAX_DIST_M, &tgt);
        if (idx >= 0) {
            self.aimValid = YES;
            self.aimPoint = df_smooth_aim(cross, tgt,
                                          self.settings.aimAlpha,
                                          self.settings.aimMaxStep);
            if (self.link->applyAim) self.link->applyAim(self.link, self.aimPoint);
        }
    }
}

// ---------------- 快照 ----------------
- (int)copyEntities:(DFEntity *)out max:(int)max {
    int n = MIN(self.entsN, max);
    if (n > 0 && out) memcpy(out, self.ents, (size_t)n * sizeof(DFEntity));
    return n;
}

- (DFCamera)camera { return self.cam; }
- (DFVec2)aimTargetScreen { return self.aimValid ? self.aimPoint : (DFVec2){-1, -1}; }
- (BOOL)hasAimTarget { return self.aimValid; }

@end
