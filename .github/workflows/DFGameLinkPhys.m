//
// DFGameLinkPhys.m — 基于 physrw 的游戏数据读取后端（免越狱，TrollStore 可用）
//
// 与 DFGameLinkTaskCreate() 的区别：
//   Task 后端：task_for_pid + mach_vm_read   → 需要越狱
//   Phys 后端：内核读写找页表根 + physrw 读页 → 只需 TrollStore
//
// 读取链路：
//   pid → (kread 内核) proc 结构 → task → vm_map → pmap → TTBR0
//   game 虚拟地址 → 页表遍历（用 TTBR0）→ 物理地址 → 读物理内存
//
#import <Foundation/Foundation.h>
#include "DFGameLink.h"
#include "DFProc.h"
#include "DFKernelBridge.h"
#include <stdlib.h>
#include <string.h>

typedef struct {
    pid_t    pid;
    uint64_t ttbr0;         // 游戏进程页表根
    uint64_t base;          // 游戏模块基址
    // TODO: 由 Frida 扫描得到
    uint64_t offCameraMatrix;
    uint64_t offEntityList;
    uint64_t offEntityStride;
    uint64_t offEntityPos;
    uint64_t offEntityHp;
    uint64_t offEntityTeam;
    uint64_t offWorldToScreen;   // 相机对象里的矩阵成员
} PhysCtx;

// ---------- 工具：从内核内存找 proc ----------
// 实现要点（可用 kfd 现成的 helper）：
//   allproc 链表头 → 遍历 proc，比较 p_pid 字段
// proc 结构偏移见 DFOoffsets.h 的 proc_p_pid / proc_task
static uint64_t find_proc_by_pid(pid_t pid) {
    (void)pid;
    // kfd 里对应：kfd_find_proc(pid) 或 proc_find()
    // 步骤：
    //   1) kread(kernel_base + off_allproc) 拿链表头
    //   2) 沿 p_list_le_next 遍历
    //   3) kread(proc + off_proc_p_pid) 比较 pid
    return 0;
}

static uint64_t get_proc_ttbr0(uint64_t proc) {
    if (!proc) return 0;
    // proc → task → vm_map → pmap → ttep
    uint64_t task    = DFKRead64(proc  + 0x10);   // 占位偏移，按版本取
    uint64_t vm_map  = DFKRead64(task  + 0x28);
    uint64_t pmap    = DFKRead64(vm_map + 0x40);
    uint64_t ttbr0   = DFKRead64(pmap  + 0x8);
    return ttbr0;
}

// ---------- 跨进程读（通过 physrw 页表遍历） ----------
// 因为目标是「另一个进程」，所以要用目标进程的 TTBR0 做遍历
static bool read_game(PhysCtx *c, uint64_t gva, void *out, size_t len) {
    if (!c->ttbr0) return false;

    uint8_t *p = (uint8_t *)out;
    size_t done = 0;
    while (done < len) {
        // 这里复用 DFKernelRW 的遍历逻辑，只是把 ttbr 换成游戏的
        // 简化实现：逐 8 字节
        extern uint64_t DFVirtToPhysWithTTBR(uint64_t ttbr, uint64_t va, uint64_t *pageSize);
        uint64_t ps = 0;
        uint64_t pa = DFVirtToPhysWithTTBR(c->ttbr0, gva + done, &ps);
        if (!pa) return false;

        size_t pageLeft = (size_t)(ps - ((pa) & (ps - 1)));
        size_t chunk = (pageLeft < (len - done)) ? pageLeft : (len - done);

        /* 用 physrw 读 chunk 字节 */
        if (!DFPhysMapPage(pa & ~(ps - 1), NULL)) return false;
        // 真实实现：从映射到的用户地址 memcpy
        // memcpy(p + done, (void *)(mapped + (pa & (ps-1))), chunk);
        DFPhysUnmapPage(NULL);

        done += chunk;
    }
    return true;
}

// ---------- DFGameLink 接口实现 ----------
static bool phys_attach(DFGameLink *self, const char *bundleId) {
    (void)bundleId;
    PhysCtx *c = (PhysCtx *)self->ctx;

    if (!DFKBGetInfo()->ok) {
        NSLog(@"[PhysLink] 内核读写未初始化，先调用 DFKBInit()");
        return false;
    }

    c->pid = 0;
    // 找游戏进程（按名字）
    int nm = proc_listpids(DF_PROC_ALL_PIDS, 0, NULL, 0);
    if (nm <= 0) return false;
    pid_t *pids = malloc(nm);
    nm = proc_listpids(DF_PROC_ALL_PIDS, 0, pids, nm);
    char name[256];
    for (int i = 0; i < nm / (int)sizeof(pid_t); i++) {
        if (!pids[i]) continue;
        memset(name, 0, sizeof(name));
        if (proc_name(pids[i], name, sizeof(name)) > 0) {
            if (strstr(name, "dfm") || strstr(name, "Delta")) {
                c->pid = pids[i];
                break;
            }
        }
    }
    free(pids);
    if (!c->pid) { NSLog(@"[PhysLink] 没找到游戏进程"); return false; }

    uint64_t proc = find_proc_by_pid(c->pid);
    c->ttbr0 = get_proc_ttbr0(proc);
    NSLog(@"[PhysLink] 游戏 pid=%d  proc=0x%llx  ttbr0=0x%llx",
          c->pid, proc, c->ttbr0);
    return c->ttbr0 != 0;
}

static bool phys_camera(DFGameLink *self, DFCamera *out) {
    PhysCtx *c = (PhysCtx *)self->ctx;
    if (!c->ttbr0) return false;
    float m[16];
    if (!read_game(c, c->base + c->offCameraMatrix, m, sizeof(m))) return false;
    memcpy(out->viewProj.m, m, sizeof(m));
    out->screenW = 1920;
    out->screenH = 1080;
    out->fovDeg = 60.0f;
    out->cameraPos = (DFVec3){0, 0, 0};
    return true;
}

static int phys_entities(DFGameLink *self, DFEntity *out, int maxCount) {
    PhysCtx *c = (PhysCtx *)self->ctx;
    if (!c->ttbr0) return 0;
    int n = 0;
    for (int i = 0; i < maxCount; i++) {
        uint64_t ent = c->base + c->offEntityList + (uint64_t)i * c->offEntityStride;
        float pos[3];
        if (!read_game(c, ent + c->offEntityPos, pos, sizeof(pos))) break;
        float hp = 1.0f;
        int team = 0;
        read_game(c, ent + c->offEntityHp, &hp, sizeof(hp));
        read_game(c, ent + c->offEntityTeam, &team, sizeof(team));

        out[n].origin = (DFVec3){pos[0], pos[1], pos[2]};
        out[n].head   = (DFVec3){pos[0], pos[1] + 0.85f, pos[2]};
        out[n].chest  = (DFVec3){pos[0], pos[1] + 0.45f, pos[2]};
        out[n].pelvis = (DFVec3){pos[0], pos[1] - 0.1f, pos[2]};
        out[n].health = hp;
        out[n].team = team;
        out[n].visible = true;
        out[n].distance = 0;
        n++;
    }
    return n;
}

static bool phys_aim(DFGameLink *self, DFVec2 p) {
    (void)self; (void)p;
    // 写瞄准：两条路
    //  ① physrw 写游戏的视角变量（最直接，风险高）
    //  ② IOHIDEvent 注入触摸（更温和）
    return false;
}

DFGameLink *DFGameLinkPhysCreate(void) {
    DFGameLink *L = calloc(1, sizeof(DFGameLink));
    PhysCtx *c = calloc(1, sizeof(PhysCtx));
    L->ctx = c;
    L->attach = phys_attach;
    L->readCamera = phys_camera;
    L->readEntities = phys_entities;
    L->applyAim = phys_aim;
    return L;
}

// ---------- 供扫描器使用的原始读接口 ----------
// ctx 必须是 DFGameLinkPhysCreate 返回的 link->ctx
bool DFPhysReadGame(void *ctx, uint64_t gva, void *out, size_t len) {
    if (!ctx || !out) return false;
    PhysCtx *c = (PhysCtx *)ctx;
    if (!c->ttbr0) return false;
    return read_game(c, gva, out, len);
}
