//
// DFAutoScan.h — 自动扫描对外接口
//
#ifndef DF_AUTOSCAN_H
#define DF_AUTOSCAN_H

#include <stdint.h>
#include <stdbool.h>
#include <stddef.h>

typedef bool (*DFScanReadFn)(uint64_t gva, void *out, size_t len, void *ctx);

typedef struct {
    bool     foundViewProj;
    uint64_t viewProjAddr;
    bool     foundEntities;
    uint64_t entityBase;
    uint32_t entityStride;
    int      entityCount;
    int      candidatesTried;
    char     note[256];
} DFAutoScanResult;

DFAutoScanResult DFAutoScanRun(DFScanReadFn readFn, void *ctx,
                               uint64_t base, uint64_t size);
bool DFAutoScanVerifyMatrix(DFScanReadFn readFn, void *ctx, uint64_t addr, int waitMs);

// 用 DFGameLink 做扫描（由 DFAutoScanLink.m 实现）
struct DFGameLink;
DFAutoScanResult DFAutoScanWithLink(struct DFGameLink *L);

#endif
