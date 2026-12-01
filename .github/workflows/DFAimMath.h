//
// DFAimMath.h — 透视/自瞄的核心数学（纯 C，可在电脑上单元测试）
//
// 提供：
//   ① 世界坐标 → 屏幕坐标 投影（列主序 4x4 视投影矩阵）
//   ② 目标筛选（距离/视线/屏幕内）
//   ③ 平滑瞄准（指数平滑 + 最大角速度限制）
//   ④ 骨骼点投影辅助
//
#ifndef DF_AIM_MATH_H
#define DF_AIM_MATH_H

#include <math.h>
#include <stdbool.h>

typedef struct { float x, y, z; } DFVec3;
typedef struct { float x, y; }    DFVec2;
typedef struct { float m[16]; }   DFMat4;   // 列主序

typedef struct {
    DFVec3 head, chest, pelvis;   // 世界坐标骨骼点
    DFVec3 origin;                // 脚下
    float  health;                // 0~1
    int    team;                  // 队伍
    bool   visible;               // 射线可见
    float  distance;              // 米
} DFEntity;

typedef struct {
    DFMat4 viewProj;              // 视投影矩阵
    float  screenW, screenH;
    DFVec3 cameraPos;             // 相机世界坐标（用于 FOV 判定）
    float  fovDeg;                // 相机视场角
} DFCamera;

// ---------- 基础 ----------
static inline DFVec3 df_sub(DFVec3 a, DFVec3 b) { DFVec3 r = {a.x-b.x, a.y-b.y, a.z-b.z}; return r; }
static inline DFVec3 df_add(DFVec3 a, DFVec3 b) { DFVec3 r = {a.x+b.x, a.y+b.y, a.z+b.z}; return r; }
static inline DFVec3 df_mul(DFVec3 a, float k)  { DFVec3 r = {a.x*k, a.y*k, a.z*k}; return r; }
static inline float  df_len(DFVec3 a)           { return sqrtf(a.x*a.x + a.y*a.y + a.z*a.z); }
static inline DFVec3 df_norm(DFVec3 a) {
    float l = df_len(a);
    if (l < 1e-6f) { DFVec3 z = {0,0,0}; return z; }
    return df_mul(a, 1.0f/l);
}
static inline float df_dot(DFVec3 a, DFVec3 b) { return a.x*b.x + a.y*b.y + a.z*b.z; }

// ---------- 矩阵 × 点（列主序，w 分量用于透视除法） ----------
static inline DFVec3 df_transform(const DFMat4 *M, DFVec3 p, float *wOut) {
    DFVec3 r;
    r.x = M->m[0]*p.x + M->m[4]*p.y + M->m[8] *p.z + M->m[12];
    r.y = M->m[1]*p.x + M->m[5]*p.y + M->m[9] *p.z + M->m[13];
    r.z = M->m[2]*p.x + M->m[6]*p.y + M->m[10]*p.z + M->m[14];
    float w = M->m[3]*p.x + M->m[7]*p.y + M->m[11]*p.z + M->m[15];
    if (wOut) *wOut = w;
    return r;
}

// ---------- 世界 → 屏幕（返回 false 表示在相机后方） ----------
static inline bool df_world_to_screen(const DFCamera *cam, DFVec3 world, DFVec2 *out) {
    float w = 0;
    DFVec3 clip = df_transform(&cam->viewProj, world, &w);
    if (w <= 1e-4f) return false;                  // 在相机背后
    float ndcX = clip.x / w;
    float ndcY = clip.y / w;
    out->x = (ndcX * 0.5f + 0.5f) * cam->screenW;
    out->y = (1.0f - (ndcY * 0.5f + 0.5f)) * cam->screenH;   // 屏幕 Y 向下
    return true;
}

// ---------- 目标是否在相机 FOV 内 ----------
static inline bool df_in_fov(const DFCamera *cam, DFVec3 target) {
    DFVec3 dir = df_norm(df_sub(target, cam->cameraPos));
    // 用投影矩阵的第 3 列（相机朝向，列主序 m[2],m[6],m[10]）近似前向
    DFVec3 fwd = df_norm((DFVec3){cam->viewProj.m[2], cam->viewProj.m[6], cam->viewProj.m[10]});
    float c = df_dot(dir, df_mul(fwd, -1.0f));
    float halfRad = (cam->fovDeg * 0.5f) * 3.14159265f / 180.0f;
    return c >= cosf(halfRad);
}

// ---------- 屏幕距离 ----------
static inline float df_screen_dist(DFVec2 a, DFVec2 b) {
    float dx = a.x - b.x, dy = a.y - b.y;
    return sqrtf(dx*dx + dy*dy);
}

// ---------- 选目标 ----------
// 优先级：可见 > 距离近 > 屏幕中心近
static inline int df_pick_target(const DFCamera *cam, const DFEntity *ents, int n,
                                 bool teamCheck, DFVec2 crosshair, float maxDistM,
                                 DFVec2 *outScreen) {
    int best = -1;
    float bestScore = 1e30f;
    for (int i = 0; i < n; i++) {
        const DFEntity *e = &ents[i];
        if (teamCheck && e->team == 1) continue;
        if (e->distance > maxDistM) continue;
        if (!df_in_fov(cam, e->chest)) continue;

        DFVec2 s;
        if (!df_world_to_screen(cam, e->chest, &s)) continue;
        if (s.x < 0 || s.y < 0 || s.x > cam->screenW || s.y > cam->screenH) continue;

        // 分数：屏幕距离为主，不可见与距离远作为惩罚
        float score = df_screen_dist(s, crosshair)
                    + (e->visible ? 0.0f : 180.0f)
                    + e->distance * 0.35f;
        if (score < bestScore) {
            bestScore = score;
            best = i;
            if (outScreen) *outScreen = s;
        }
    }
    return best;
}

// ---------- 平滑瞄准 ----------
// cur / want 为屏幕坐标；返回本帧应移动到的位置
// alpha: 0~1，越大越快（0.12 适合手机）
// maxStep: 每帧最大像素位移（防瞬移感）
static inline DFVec2 df_smooth_aim(DFVec2 cur, DFVec2 want, float alpha, float maxStep) {
    float dx = (want.x - cur.x) * alpha;
    float dy = (want.y - cur.y) * alpha;
    float l = sqrtf(dx*dx + dy*dy);
    if (maxStep > 0 && l > maxStep) {
        dx = dx / l * maxStep;
        dy = dy / l * maxStep;
    }
    DFVec2 r = {cur.x + dx, cur.y + dy};
    return r;
}

// ---------- 两点是否近似重合（用于"已对准"判定） ----------
static inline bool df_on_target(DFVec2 a, DFVec2 b, float px) {
    return df_screen_dist(a, b) <= px;
}

// ---------- 距离衰减（用于 ESP 显示的缩放） ----------
static inline float df_box_height(float distance, float basePx, float refM) {
    if (distance < 0.5f) distance = 0.5f;
    return basePx * (refM / distance);
}

#endif // DF_AIM_MATH_H
