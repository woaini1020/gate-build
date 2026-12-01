//
// DFGameLink.h — 游戏数据读取抽象层
//
// 说明（重要）：
//   透视/自瞄要工作，必须拿到游戏进程里的实体数据（坐标、血量、队伍、可见性）。
//   这一步需要「跨进程读内存」，在 iOS 上只有三条路：
//
//   路径 A：越狱 + task_for_pid
//       task_for_pid(mach_task_self(), game_pid, &task);
//       mach_vm_read_overwrite(task, addr, size, buf, &out);
//       需要：越狱环境、get-task-allow 或 task_for_pid-allow 权限
//
//   路径 B：内核页表读写（原版辅助用的就是这类）
//       先拿到内核读写原语（physrw），再按进程 CR3/页表映射读目标虚拟地址
//       需要：可用的内核漏洞链（iOS 16.x 上通常要越狱或特定漏洞）
//
//   路径 C：注入游戏进程（越狱 + dylib 注入）
//       直接把本框架以 dylib 形式加载进游戏，同进程读内存最简单
//       代价：进程内检测面最大
//
//   本文件只定义接口。DFGameLinkNull（模拟数据）可直接跑通渲染与瞄准链路，
//   用于验证 UI 与数学；接真实数据只需实现 DFGameLink 的四个函数。
//
#ifndef DF_GAME_LINK_H
#define DF_GAME_LINK_H

#include "DFAimMath.h"
#include <stdint.h>
#include <stddef.h>
#include <stdbool.h>

typedef struct DFGameLink DFGameLink;

struct DFGameLink {
    // 返回 false 表示当前无法读取（未连接 / 无权限）
    bool (*attach)(DFGameLink *self, const char *bundleId);
    // 读相机（视投影矩阵、屏幕尺寸、位置、FOV）
    bool (*readCamera)(DFGameLink *self, DFCamera *out);
    // 读实体列表，返回实际数量
    int  (*readEntities)(DFGameLink *self, DFEntity *out, int maxCount);
    // 写瞄准（把准星移动到屏幕坐标；不实现则返回 false）
    bool (*applyAim)(DFGameLink *self, DFVec2 screenPoint);
    void *ctx;
};

// ---------------- 后端 1：模拟（无需权限，用于验证 UI/数学） ----------------
DFGameLink *DFGameLinkNullCreate(void);

// ---------------- 后端 3：physrw（免越狱，TrollStore 可用） ----------------
// 用内核读写找游戏页表根，不依赖 task_for_pid
DFGameLink *DFGameLinkPhysCreate(void);
// physrw 后端的原始读接口（供扫描器使用）
bool DFPhysReadGame(void *ctx, uint64_t gva, void *out, size_t len);

// ---------------- 后端 2：越狱 task_for_pid（示例骨架） ----------------
// 在越狱设备上把下面的 TODO 换成真实地址即可工作
DFGameLink *DFGameLinkTaskCreate(void);

#endif // DF_GAME_LINK_H
