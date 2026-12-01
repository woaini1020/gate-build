//
// DFGameLink.m — 数据后端实现（精简版，不依赖 mach/task_for_pid）
//
// 只保留：
//   ① Null 后端（演示数据，验证渲染链路）
//   ② Task 后端的占位（返回 NULL，保留接口兼容）
//
// 真实数据走 DFGameLinkPhys.m（physrw，免越狱）——那里只用到
// proc_listpids / proc_name（已由 DFProc.h 自行声明）。
//
#include "DFGameLink.h"
#include <stdlib.h>
#include <string.h>
#include <math.h>
#include "DFProc.h"

// ============================================================
// ① Null 后端（模拟数据）
// ============================================================
typedef struct {
    float t;
    DFVec3 camPos;
    float  fov;
} NullCtx;

static void make_vp(DFMat4 *M, DFVec3 camPos, float fovDeg, float aspect) {
    float f = 1.0f / tanf((fovDeg * 0.5f) * 3.14159265f / 180.0f);
    float near = 0.1f, far = 2000.0f;
    memset(M, 0, sizeof(*M));
    M->m[0] = f / aspect;
    M->m[5] = f;
    M->m[10] = (far + near) / (near - far);
    M->m[11] = -1.0f;
    M->m[14] = (2 * far * near) / (near - far);
    M->m[12] = -camPos.x * M->m[0];
    M->m[13] = -camPos.y * M->m[5];
    M->m[14] += -camPos.z * M->m[10];
    M->m[15] += -camPos.z * M->m[11];
}

static bool null_attach(DFGameLink *self, const char *bundleId) {
    NullCtx *c = (NullCtx *)self->ctx;
    (void)bundleId;
    c->t = 0;
    c->camPos = (DFVec3){0, 1.6f, 0};
    c->fov = 60.0f;
    return true;
}

static bool null_camera(DFGameLink *self, DFCamera *out) {
    NullCtx *c = (NullCtx *)self->ctx;
    c->t += 0.016f;
    c->camPos.x = sinf(c->t * 0.4f) * 2.0f;
    out->cameraPos = c->camPos;
    out->fovDeg = c->fov;
    out->screenW = 1920;
    out->screenH = 1080;
    make_vp(&out->viewProj, c->camPos, c->fov, 1920.0f / 1080.0f);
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
        pos.z = c->camPos.z - dist;
        out[i].origin = pos;
        out[i].head   = (DFVec3){pos.x, pos.y + 0.85f, pos.z};
        out[i].chest  = (DFVec3){pos.x, pos.y + 0.45f, pos.z};
        out[i].pelvis = (DFVec3){pos.x, pos.y - 0.10f, pos.z};
        out[i].health = 1.0f - i * 0.22f;
        out[i].team   = (i == 2) ? 1 : 0;
        out[i].visible = true;
        out[i].distance = dist;
    }
    return n;
}

static bool null_aim(DFGameLink *self, DFVec2 p) {
    (void)self; (void)p;
    return false;
}

DFGameLink *DFGameLinkNullCreate(void) {
    DFGameLink *L = calloc(1, sizeof(DFGameLink));
    NullCtx *c = calloc(1, sizeof(NullCtx));
    if (!L || !c) { free(L); free(c); return NULL; }
    L->ctx = c;
    L->attach = null_attach;
    L->readCamera = null_camera;
    L->readEntities = null_entities;
    L->applyAim = null_aim;
    return L;
}

// ============================================================
// ② Task 后端占位（需要越狱，当前不使用）
// ============================================================
DFGameLink *DFGameLinkTaskCreate(void) {
    return NULL;
}
