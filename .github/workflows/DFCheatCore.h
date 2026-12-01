//
// DFCheatCore.h — 引擎中枢（连接内核层 / 数据层 / 渲染层）
//
#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#include "DFAimMath.h"

typedef struct {
    BOOL espOn;
    BOOL boxOn;
    BOOL skelOn;
    BOOL healthOn;
    BOOL distOn;
    BOOL aimOn;
    BOOL teamCheck;
    BOOL showFps;
    float aimAlpha;
    float aimMaxStep;
    float aimFov;
} DFCheatSettings;

@interface DFCheatCore : NSObject

+ (instancetype)shared;

@property (nonatomic, assign) DFCheatSettings settings;
@property (nonatomic, readonly) BOOL kernelReady;
@property (nonatomic, readonly) BOOL gameAttached;
@property (nonatomic, readonly) int  entityCount;
@property (nonatomic, readonly) int  fps;
@property (nonatomic, readonly) NSString *statusText;

// 生命周期
- (void)start;                       // 由入口调用一次
- (void)stop;

// 操作
- (BOOL)attachGame;                  // 连游戏进程
- (BOOL)runAutoScan;                 // 自动扫描相机/实体
- (void)resetScan;

// 数据快照（供渲染层使用）
- (int)copyEntities:(DFEntity *)out max:(int)max;
- (DFCamera)camera;
- (DFVec2)aimTargetScreen;           // 当前自瞄目标屏幕坐标（无则 (-1,-1)）
- (BOOL)hasAimTarget;
@end
