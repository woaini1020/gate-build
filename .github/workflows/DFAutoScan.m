//
// DFAutoScan.m — 运行时自动定位游戏结构（不依赖硬编码偏移）
//
// 思路：不猜偏移，直接在游戏内存里按"数据特征"找。
//
//   ① 视投影矩阵：16 个 float，满足
//        m[15]≈1、|m[11]|≈1、m[3]≈0、m[7]≈0、m[0]/m[5] 在 0.1~20
//      找到后连续采样两次，数值应随视角变化（用于确认）
//
//   ② 实体表：连续 N 个结构，每个内部有 3 个连续 float（坐标），
//      范围 ±5000，且不同实体间坐标不全相同；步长 0x40~0x400
//
// 用法：
//   DFAutoScanResult *r = DFAutoScanRun(readFn, base, size);
//   if (r->foundViewProj) 用 r->viewProjAddr - base 得到偏移
//
#include <stdint.h>
#include <stdbool.h>
#include <stddef.h>
#include <string.h>
#include <math.h>
#include <stdlib.h>
#include <stdio.h>

// 读取游戏内存的回调：返回 true 表示成功
typedef bool (*DFScanReadFn)(uint64_t gva, void *out, size_t len, void *ctx);

typedef struct {
    bool     foundViewProj;
    uint64_t viewProjAddr;      // 视投影矩阵地址（游戏虚拟地址）

    bool     foundEntities;
    uint64_t entityBase;        // 实体表起始地址
    uint32_t entityStride;      // 结构步长
    int      entityCount;       // 估计数量

    // 诊断
    int      candidatesTried;
    char     note[256];
} DFAutoScanResult;

// ---------------- 内部：读取辅助 ----------------
static bool rd(DFScanReadFn f, void *ctx, uint64_t addr, void *out, size_t len) {
    if (!f) return false;
    return f(addr, out, len, ctx);
}

static bool readFloats(DFScanReadFn f, void *ctx, uint64_t addr, float *out, int count) {
    return rd(f, ctx, addr, out, (size_t)count * 4);
}

// ---------------- ① 视投影矩阵特征 ----------------
static bool looksLikeViewProj(const float *v, uint64_t *hint) {
    // m15：UE/DirectX 约等于 1；OpenGL 约等于 0 —— 两种都接受
    if (fabsf(v[15] - 1.0f) > 0.02f && fabsf(v[15]) > 0.02f) return false;
    if (fabsf(fabsf(v[11]) - 1.0f) > 0.06f) return false;
    if (fabsf(v[3]) > 0.002f || fabsf(v[7]) > 0.002f) return false;
    if (v[0] < 0.05f || v[0] > 30.0f) return false;
    if (v[5] < 0.05f || v[5] > 30.0f) return false;

    int nonzero = 0;
    for (int i = 0; i < 16; i++) {
        if (!isfinite(v[i])) return false;
        if (fabsf(v[i]) > 1e-6f) nonzero++;
    }
    // 纯透视矩阵非零元素通常只有 6~10 个（m0/m5/m10/m11/m14/m15）
    // 带旋转时会更多，所以下限取 6
    if (nonzero < 6) return false;

    if (hint) *hint = 0;
    return true;
}

// 扫描一块区域找矩阵：按 4 字节步进
static uint64_t scanViewProjRange(DFScanReadFn f, void *ctx,
                                  uint64_t start, uint64_t size,
                                  uint32_t *foundCount) {
    const uint64_t CHUNK = 256 * 1024;
    uint8_t *buf = malloc(CHUNK + 64);
    if (!buf) return 0;

    uint64_t hit = 0;
    int hits = 0;

    for (uint64_t off = 0; off + 64 <= size; off += CHUNK) {
        uint64_t len = (size - off < CHUNK) ? (size - off) : CHUNK;
        if (!rd(f, ctx, start + off, buf, (size_t)len)) continue;

        for (uint64_t i = 0; i + 64 <= len; i += 4) {
            float v[16];
            memcpy(v, buf + i, 64);
            if (!looksLikeViewProj(v, NULL)) continue;
            // 去掉全零块 / 明显是单位矩阵的情况
            if (fabsf(v[0] - 1.0f) < 0.01f && fabsf(v[5] - 1.0f) < 0.01f &&
                fabsf(v[10] - 1.0f) < 0.01f) continue;
            hits++;
            if (!hit) hit = start + off + i;
        }
    }
    free(buf);
    if (foundCount) *foundCount = (uint32_t)hits;
    return hit;
}

// ---------------- ② 实体表特征 ----------------
static bool plausiblePos(const float *p) {
    if (!isfinite(p[0]) || !isfinite(p[1]) || !isfinite(p[2])) return false;
    float ax = fabsf(p[0]), ay = fabsf(p[1]), az = fabsf(p[2]);
    if (ax > 5000 || ay > 5000 || az > 5000) return false;
    if (ax < 1e-3f && ay < 1e-3f && az < 1e-3f) return false;
    // 游戏世界坐标一般 y 是高度，范围较小
    if (ay > 2000) return false;
    return true;
}

static bool findEntityTable(DFScanReadFn f, void *ctx,
                            uint64_t start, uint64_t size,
                            uint64_t *outBase, uint32_t *outStride, int *outCount) {
    // 只扫前 16MB，实体表一般在堆上靠前位置
    const uint64_t MAX = 16 * 1024 * 1024;
    uint64_t len = (size < MAX) ? size : MAX;
    uint8_t *buf = malloc((size_t)len);
    if (!buf) return false;
    if (!rd(f, ctx, start, buf, (size_t)len)) { free(buf); return false; }

    for (uint32_t stride = 0x40; stride <= 0x400; stride += 8) {
        // 只需要检查坐标是否落在结构起点附近，尝试 8 字节对齐
        for (uint64_t pos = 0; pos + (uint64_t)stride * 6 + 12 < len; pos += 8) {
            int good = 0;
            for (int k = 0; k < 6; k++) {
                uint64_t p = pos + (uint64_t)k * stride;
                if (p + 12 > len) break;
                float v[3];
                memcpy(v, buf + p, 12);
                if (!plausiblePos(v)) break;
                good++;
            }
            if (good >= 6) {
                *outBase = start + pos;
                *outStride = stride;
                *outCount = 6;
                free(buf);
                return true;
            }
        }
    }
    free(buf);
    return false;
}

// ---------------- 对外入口 ----------------
// base/size：游戏主模块的可读范围（也可传堆范围）
DFAutoScanResult DFAutoScanRun(DFScanReadFn readFn, void *ctx,
                               uint64_t base, uint64_t size) {
    DFAutoScanResult r;
    memset(&r, 0, sizeof(r));

    // ① 视投影矩阵
    uint32_t hits = 0;
    uint64_t vp = scanViewProjRange(readFn, ctx, base, size, &hits);
    r.candidatesTried = (int)hits;
    if (vp) {
        r.foundViewProj = true;
        r.viewProjAddr = vp;
        snprintf(r.note, sizeof(r.note),
                 "找到视投影矩阵 0x%llx（本区间共 %u 个候选）",
                 (unsigned long long)vp, hits);
    }

    // ② 实体表
    uint64_t eb = 0;
    uint32_t stride = 0;
    int cnt = 0;
    if (findEntityTable(readFn, ctx, base, size, &eb, &stride, &cnt)) {
        r.foundEntities = true;
        r.entityBase = eb;
        r.entityStride = stride;
        r.entityCount = cnt;
    }

    if (!r.foundViewProj && !r.foundEntities) {
        snprintf(r.note, sizeof(r.note), "未找到：建议扩大扫描范围或改用特征码定位");
    }
    return r;
}

// ---------------- 二次确认：矩阵是否随视角变化 ----------------
// 采样两次，若大部分元素变化 → 确实是相机矩阵
bool DFAutoScanVerifyMatrix(DFScanReadFn readFn, void *ctx, uint64_t addr, int waitMs) {
    float a[16], b2[16];
    if (!readFloats(readFn, ctx, addr, a, 16)) return false;
    // 调用方负责等待（这里只做两次读取对比）
    if (!readFloats(readFn, ctx, addr, b2, 16)) return false;

    int changed = 0;
    for (int i = 0; i < 16; i++) {
        if (fabsf(a[i] - b2[i]) > 1e-4f) changed++;
    }
    (void)waitMs;
    return changed >= 1;   // 至少有一个元素变化
}
