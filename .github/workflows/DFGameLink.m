//
// DFGameLink.m — 两个后端实现
//   ① Null 后端：产生圆周运动的假实体，用于验证渲染 + 瞄准链路
//   ② Task 后端：越狱 task_for_pid 骨架（TODO 处填真实偏移）
//
#include "DFGameLink.h"
#include "DFProc.h"
#include <stdlib.h>
#include <string.h>
#include <math.h>

// ============================================================
// ① Null 后端（模拟数据）
// ============================================================
typedef struct {
    float t;
    DFVec3 camPos;
    float  fov;
    DFMat4 vp;
} NullCtx;

static void make_vp(DFMat4 *M, DFVec3 camPos, float fovDeg, float aspect) {
    // 简易透视 × 平移（相机朝 -Z）
    float f = 1.0f / tanf((fovDeg * 0.5f) * 3.14159265f / 180.0f);
    float near = 0.1f, far = 2000.0f;
    memset(M, 0, sizeof(*M));
    M->m[0] = f / aspect;
    M->m[5] = f;
    M->m[10] = (far + near) / (near - far);
    M->m[11] = -1.0f;
    M->m[14] = (2 * far * near) / (near - far);
    // 相机平移（视图矩阵的逆）
    M->m[12] = -camPos.x * M->m[0];
    M->m[13] = -camPos.y * M->m[5];
    M->m[14] += -camPos.z * M->m[10];
    M->m[15] += -camPos.z * M->m[11];
}

static bool null_attach(DFGameLink *self, const char *bundleId) {
    NullCtx *c = (NullCtx *)self->ctx;
    c->t = 0;
    c->camPos = (DFVec3){0, 1.6f, 0};
    c->fov = 60.0f;
    return true;
}

static bool null_camera(DFGameLink *self, DFCamera *out) {
    NullCtx *c = (NullCtx *)self->ctx;
    c->t += 0.016f;
    // 相机轻微左右摆动，模拟玩家移动
    c->camPos.x = sinf(c->t * 0.4f) * 2.0f;
    out->cameraPos = c->camPos;
    out->fovDeg = c->fov;
    out->screenW = 1920;
    out->screenH = 1080;
    make_vp(&out->viewProj, c->camPos, c->fov, 1920.0f/1080.0f);
    return true;
}

static int null_entities(DFGameLink *self, DFEntity *out, int maxCount) {
    NullCtx *c = (NullCtx *)self->ctx;
    int n = 3;
    if (n > maxCount) n = maxCount;
    for (int i = 0; i < n; i++) {
        float phase = c->t * 0.7f + i * 2.1f;
        float dist = 12.0f + i * 14.0f;
        DFVec3 pos;
        pos.x = c->camPos.x + sinf(phase) * dist * 0.35f;
        pos.y = c->camPos.y;
        pos.z = c->camPos.z - dist;          // 前方
        out[i].origin = pos;
        out[i].head   = (DFVec3){pos.x, pos.y + 0.85f, pos.z};
        out[i].chest  = (DFVec3){pos.x, pos.y + 0.45f, pos.z};
        out[i].pelvis = (DFVec3){pos.x, pos.y - 0.1f, pos.z};
        out[i].health = 1.0f - i * 0.22f;
        out[i].team   = (i == 2) ? 1 : 0;
        out[i].visible = true;
        out[i].distance = dist;
    }
    return n;
}

static bool null_aim(DFGameLink *self, DFVec2 p) {
    (void)self; (void)p;
    return false;   // 模拟后端不写回
}

DFGameLink *DFGameLinkNullCreate(void) {
    DFGameLink *L = calloc(1, sizeof(DFGameLink));
    NullCtx *c = calloc(1, sizeof(NullCtx));
    L->ctx = c;
    L->attach = null_attach;
    L->readCamera = null_camera;
    L->readEntities = null_entities;
    L->applyAim = null_aim;
    return L;
}

// ============================================================
// ② Task 后端（越狱骨架）
// ============================================================
// 以下偏移必须由你自己逆向得到（每个游戏版本都不同）：
//
//   OFF_CAMERA_MATRIX   视投影矩阵在相机对象里的偏移（16 个 float）
//   OFF_ENTITY_LIST     实体数组基址
//   OFF_ENTITY_STRIDE   每个实体结构大小
//   OFF_ENTITY_POS      坐标偏移（3 个 float）
//   OFF_ENTITY_HP       血量偏移
//   OFF_ENTITY_TEAM     队伍偏移
//   GAME_BUNDLE_ID      游戏 Bundle ID（三角洲：com.tencent.tmgp.dfm）
//
// 有了这些，剩下的就是标准 mach_vm_read_overwrite 循环。

#include <mach/mach.h>
#include <mach/mach_vm.h>
#include <sys/sysctl.h>

#define GAME_BUNDLE_ID "com.tencent.tmgp.dfm"

typedef struct {
    task_t       task;
    uint64_t     base;          // 游戏模块基址
    // TODO: 填入逆向得到的偏移
    uint64_t     offCameraMatrix;
    uint64_t     offEntityList;
    uint64_t     offEntityStride;
    uint64_t     offEntityPos;
    uint64_t     offEntityHp;
    uint64_t     offEntityTeam;
} TaskCtx;

static pid_t find_pid(const char *bundleId) {
    (void)bundleId;
    // 示例：遍历所有进程名匹配
    int nm = proc_listpids(DF_PROC_ALL_PIDS, 0, NULL, 0);
    if (nm <= 0) return -1;
    pid_t *pids = malloc(nm);
    nm = proc_listpids(DF_PROC_ALL_PIDS, 0, pids, nm);
    int cnt = nm / sizeof(pid_t);
    char name[256];
    for (int i = 0; i < cnt; i++) {
        if (!pids[i]) continue;
        memset(name, 0, sizeof(name));
        if (proc_name(pids[i], name, sizeof(name)) > 0) {
            if (strstr(name, "dfm") || strstr(name, "Delta")) {
                pid_t r = pids[i];
                free(pids);
                return r;
            }
        }
    }
    free(pids);
    return -1;
}

static bool task_attach(DFGameLink *self, const char *bundleId) {
    TaskCtx *c = (TaskCtx *)self->ctx;
    pid_t pid = find_pid(bundleId ? bundleId : GAME_BUNDLE_ID);
    if (pid <= 0) return false;
    kern_return_t kr = task_for_pid(mach_task_self(), pid, &c->task);
    if (kr != KERN_SUCCESS) return false;
    // TODO: 用 dyld 镜像信息取 base
    return true;
}

static bool task_read(TaskCtx *c, uint64_t addr, void *buf, size_t len) {
    mach_vm_size_t out = 0;
    kern_return_t kr = mach_vm_read_overwrite(c->task, addr, len,
                                              (mach_vm_address_t)buf, &out);
    return kr == KERN_SUCCESS && out == len;
}

static bool task_camera(DFGameLink *self, DFCamera *out) {
    TaskCtx *c = (TaskCtx *)self->ctx;
    if (!c->task || !c->offCameraMatrix) return false;
    float m[16];
    if (!task_read(c, c->base + c->offCameraMatrix, m, sizeof(m))) return false;
    memcpy(out->viewProj.m, m, sizeof(m));
    out->screenW = 1920;
    out->screenH = 1080;
    out->fovDeg = 60.0f;
    out->cameraPos = (DFVec3){0, 0, 0};
    return true;
}

static int task_entities(DFGameLink *self, DFEntity *out, int maxCount) {
    TaskCtx *c = (TaskCtx *)self->ctx;
    if (!c->task || !c->offEntityList) return 0;
    int n = 0;
    for (int i = 0; i < maxCount; i++) {
        uint64_t ent = c->base + c->offEntityList + (uint64_t)i * c->offEntityStride;
        float pos[3];
        if (!task_read(c, ent + c->offEntityPos, pos, sizeof(pos))) break;
        float hp = 1.0f;
        int team = 0;
        task_read(c, ent + c->offEntityHp, &hp, sizeof(hp));
        task_read(c, ent + c->offEntityTeam, &team, sizeof(team));
        out[n].origin = (DFVec3){pos[0], pos[1], pos[2]};
        out[n].head   = (DFVec3){pos[0], pos[1] + 0.85f, pos[2]};
        out[n].chest  = (DFVec3){pos[0], pos[1] + 0.45f, pos[2]};
        out[n].pelvis = (DFVec3){pos[0], pos[1] - 0.1f, pos[2]};
        out[n].health = hp;
        out[n].team = team;
        out[n].visible = true;
        DFVec3 origin0 = {0, 0, 0};
        out[n].distance = df_len(df_sub(out[n].chest, origin0));
        n++;
    }
    return n;
}

static bool task_aim(DFGameLink *self, DFVec2 p) {
    (void)self; (void)p;
    // 写瞄准需要"写入游戏内存"或"注入触摸事件"，两者都涉及额外权限
    // 建议实现方式：
    //   ① 越狱：往游戏的输入结构写转向量
    //   ② 或：用 IOHIDEvent 注入触摸（需 private framework）
    return false;
}

DFGameLink *DFGameLinkTaskCreate(void) {
    DFGameLink *L = calloc(1, sizeof(DFGameLink));
    TaskCtx *c = calloc(1, sizeof(TaskCtx));
    L->ctx = c;
    L->attach = task_attach;
    L->readCamera = task_camera;
    L->readEntities = task_entities;
    L->applyAim = task_aim;
    return L;
}
