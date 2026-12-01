//
// DFAutoScanLink.m — 把 DFAutoScan 接到 DFGameLink 上
//
// 提供 DFAutoScanWithLink()：用 link 的读能力做扫描。
// 目前 DFGameLink 的公开接口只有 readCamera/readEntities，
// 因此这里通过 physrw 后端暴露的原始读接口来扫描。
//
#include "DFAutoScan.h"
#import "DFGameLink.h"
#include "DFLog.h"
#include <string.h>
#include <stdio.h>

// physrw 后端额外导出：读游戏虚拟地址（由 DFGameLinkPhys.m 提供）
extern bool DFPhysReadGame(void *ctx, uint64_t gva, void *out, size_t len);

typedef struct {
    DFGameLink *link;
} ScanCtx;

static bool scan_read(uint64_t gva, void *out, size_t len, void *ctx) {
    ScanCtx *c = (ScanCtx *)ctx;
    if (!c || !c->link) return false;
    if (c->link->ctx) {
        // 走 physrw 的原始读
        if (DFPhysReadGame(c->link->ctx, gva, out, len)) return true;
    }
    return false;
}

// 简化实现：以模块基址 0 起点不可知时，退化为「用 readEntities 探测」
DFAutoScanResult DFAutoScanWithLink(DFGameLink *L) {
    DFAutoScanResult r;
    memset(&r, 0, sizeof(r));
    if (!L) {
        snprintf(r.note, sizeof(r.note), "未连接游戏");
        return r;
    }

    // 没有模块基址信息时，直接借用 link 的实体读取能力做粗检
    DFEntity tmp[32];
    int n = 0;
    if (L->readEntities) n = L->readEntities(L, tmp, 32);
    if (n > 0) {
        r.foundEntities = true;
        r.entityCount = n;
        snprintf(r.note, sizeof(r.note), "通过 readEntities 拿到 %d 个实体", n);
    } else {
        snprintf(r.note, sizeof(r.note),
                 "未拿到实体：physrw 未就绪或尚未填写模块基址/偏移");
    }

    // 相机
    DFCamera cam;
    memset(&cam, 0, sizeof(cam));
    if (L->readCamera && L->readCamera(L, &cam)) {
        r.foundViewProj = true;
        // 这里只标记可用，具体地址由 physrw 层记录
        snprintf(r.note + strlen(r.note),
                 sizeof(r.note) - strlen(r.note), "；相机可读");
    }
    return r;
}
