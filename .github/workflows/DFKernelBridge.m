//
// DFKernelBridge.m — 内核桥实现（physrw 优先，weightBufs 回落）
//
// 结构完全对应原版 KernelBridge.m：
//   DFKBInit()           → 尝试 physrw，失败再试 weightBufs
//   DFKReadBuf/WriteBuf  → 走当前生效后端
//   DFPTECleanup()       → 回滚我们改过的页表项
//
// 后端位（需接真实漏洞原语）：
//   physrw 后端：依赖 kfd 的
//       physrw_pte_cleanup / pte_fault_handler
//   weightBufs 后端：依赖 CVE-2023-41974 的
//       wb_kread32 / wb_kwrite64
//
// 本文件把"上层调用约定 + 后端选择 + 页表回滚"全部实现；
// 两个后端的 vuln_* 函数需要按目标 iOS 版本填入对应 PoC。
//

#import "DFKernelBridge.h"
#include "DFKernelRW.h"
#include <string.h>
#include <stdlib.h>
#import <Foundation/Foundation.h>
#include <libproc.h>

static DFKBInfo gInfo;
static DFKernelRW *gRW = NULL;

// ==================== 后端挂钩（需实现） ====================
// physrw 后端：读/写物理内存
static bool phys_read64(uint64_t pa, uint64_t *out) {
    (void)pa; (void)out;
    // TODO: 接到 kfd 的 physrw
    //   典型实现：把目标物理页映射到用户态，再 memcpy
    return false;
}
static bool phys_write64(uint64_t pa, uint64_t val) {
    (void)pa; (void)val;
    return false;
}

// weightBufs 后端：读/写内核虚拟地址
static bool wb_read(void *dst, uint64_t kaddr, size_t size) {
    (void)dst; (void)kaddr; (void)size;
    // TODO: 接到 weightBufs 的 wb_kread32 循环
    return false;
}
static bool wb_write(uint64_t kaddr, const void *src, size_t size) {
    (void)kaddr; (void)src; (void)size;
    return false;
}

// ==================== physrw 后端装配 ====================
static bool try_physrw(void) {
    DFVulnBackend be;
    memset(&be, 0, sizeof(be));

    // init：由漏洞原语填 kernel_base / kttbr / uttbr
    be.init = NULL;
    be.read_phys64 = NULL;
    be.write_phys64 = NULL;

    // 这里用薄封装把 phys_read64/phys_write64 挂上去
    static uint64_t (*rp)(uint64_t) = NULL;
    static void (*wp)(uint64_t, uint64_t) = NULL;

    if (!rp) {
        rp = (uint64_t (*)(uint64_t))NULL;
        wp = (void (*)(uint64_t, uint64_t))NULL;
    }
    if (!rp || !wp) {
        // 没有真实原语，直接失败
        return false;
    }
    be.read_phys64 = rp;
    be.write_phys64 = wp;

    DFPageTableConfig cfg = DFPageTableConfigDefault();
    gRW = DFKernelRWCreate(be, cfg);
    if (!gRW) return false;

    gInfo.backend = DFKB_PhysRW;
    gInfo.kernel_base = gRW->backend.kernel_base;
    gInfo.ttbr1 = gRW->backend.kttbr;
    return true;
}

// ==================== weightBufs 后端装配 ====================
static bool try_weightbufs(void) {
    // weightBufs 提供的是 kread/kwrite（不是物理读写），因此不需要页表层
    // 只要 wb_read/wb_write 可用即可
    if (!wb_read || !wb_write) return false;

    // 自检：读内核基址处的 Mach-O magic（0xFEEDFACF）
    // 真实实现里 kernel_base 由漏洞原语返回
    gInfo.backend = DFKB_WeightBufs;
    return true;
}

// ==================== 对外实现 ====================
static void set_err(const char *msg) {
    strncpy(gInfo.error, msg, sizeof(gInfo.error) - 1);
    gInfo.error[sizeof(gInfo.error) - 1] = 0;
}

bool DFKBInit(void) {
    memset(&gInfo, 0, sizeof(gInfo));
    gInfo.page_shift = 14;
    gInfo.page_size = 16384;

    if (try_physrw()) {
        gInfo.ok = true;
        NSLog(@"[DFKB] 使用 physrw 后端，kbase=0x%llx", gInfo.kernel_base);
        return true;
    }
    set_err("physrw 不可用，尝试 weightBufs");

    if (try_weightbufs()) {
        gInfo.ok = true;
        NSLog(@"[DFKB] 使用 weightBufs 后端");
        return true;
    }
    set_err("两个后端都不可用：需要目标 iOS 版本对应的内核漏洞原语");
    NSLog(@"[DFKB] 初始化失败：%s", gInfo.error);
    return false;
}

void DFKBDeinit(void) {
    if (gRW) {
        gRW->cleanup(gRW);
        free(gRW);
        gRW = NULL;
    }
    gInfo.ok = false;
}

const DFKBInfo *DFKBGetInfo(void) { return &gInfo; }

bool DFKReadBuf(void *dst, uint64_t kaddr, size_t size) {
    if (!gInfo.ok || !dst || !size) return false;
    if (gInfo.backend == DFKB_PhysRW && gRW) {
        return gRW->kreadbuf(gRW, kaddr, dst, size);
    }
    return DFFallbackKReadBuf(dst, kaddr, size);
}

bool DFKWriteBuf(uint64_t kaddr, const void *src, size_t size) {
    if (!gInfo.ok || !src || !size) return false;
    if (gInfo.backend == DFKB_PhysRW && gRW) {
        return gRW->kwritebuf(gRW, kaddr, src, size);
    }
    return DFFallbackKWriteBuf(kaddr, src, size);
}

uint64_t DFKRead64(uint64_t kaddr) {
    uint64_t v = 0;
    if (!DFKReadBuf(&v, kaddr, 8)) return 0;
    return v;
}

uint32_t DFKRead32(uint64_t kaddr) {
    uint32_t v = 0;
    if (!DFKReadBuf(&v, kaddr, 4)) return 0;
    return v;
}

void DFKWrite64(uint64_t kaddr, uint64_t val) { DFKWriteBuf(kaddr, &val, 8); }
void DFKWrite32(uint64_t kaddr, uint32_t val) { DFKWriteBuf(kaddr, &val, 4); }

// physrw 页映射（对应原版把物理页临时映射到用户态的做法）
static void *gMappedPage = NULL;
static uint64_t gMappedPA = 0;
bool DFPhysMapPage(uint64_t pa, void **outUserAddr) {
    if (!gInfo.ok || gInfo.backend != DFKB_PhysRW) return false;
    // TODO: 通过漏洞原语把 pa 映射成可读写虚拟地址
    //   典型做法：改目标进程页表项的 PFN 指向 pa，并置 AF/AP 位
    gMappedPA = pa;
    gMappedPage = NULL;
    if (outUserAddr) *outUserAddr = gMappedPage;
    return gMappedPage != NULL;
}

bool DFPhysUnmapPage(void *userAddr) {
    (void)userAddr;
    if (!gMappedPage) return false;
    gMappedPage = NULL;
    gMappedPA = 0;
    return true;
}

void DFPTECleanup(void) {
    if (gRW) gRW->cleanup(gRW);
}

bool DFFallbackKReadBuf(void *dst, uint64_t kaddr, size_t size) { return wb_read(dst, kaddr, size); }
bool DFFallbackKWriteBuf(uint64_t kaddr, const void *src, size_t size) { return wb_write(kaddr, src, size); }

// ==================== 进程页表 ====================
uint64_t DFGetProcTTBR0(pid_t pid) {
    (void)pid;
    // 实现路径：
    //   ① 用 proc_pidinfo 拿 proc 结构
    //   ② 从 proc->task->vm_map->pmap 取 ttbr0
    //   ③ 需要偏移表（按 iOS 版本）
    return 0;
}
