//
// DFMain.m — dylib 入口
//
// 流程：
//   ① 等 App 界面就绪（1.2 秒）
//   ② 启动核心（内核 + 数据循环）
//   ③ 装 ESP 覆盖层
//   ④ 装悬浮球菜单
//
#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#include "DFConfig.h"
#include "DFCheatCore.h"
#include "DFLog.h"

extern void DFOverlayShow(void);
extern void DFMenuInstall(void);

__attribute__((constructor))
static void dfcheat_boot(void) {
    @autoreleasepool {
        DFLog("======== DFCheat 加载 ========");
        DFLog("版本: 1.0  ESP:%d AIM:%d KERNEL:%d SCAN:%d",
              DF_ENABLE_ESP, DF_ENABLE_AIM, DF_ENABLE_KERNEL, DF_ENABLE_AUTOSCAN);

        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.2 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            [[DFCheatCore shared] start];
#if DF_ENABLE_ESP
            DFOverlayShow();
#endif
            DFMenuInstall();
            DFLog("初始化完成，日志: %@", DFLogFilePath());
        });
    }
}
