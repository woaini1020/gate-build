//
// DFKernelBridge.h — 复刻原版 KernelBridge 的接口（按符号表还原）
//
// 原版符号 → 本文件对应
//   _exploit_kreadbuf        →  DFKReadBuf()
//   _exploit_kwritebuf       →  DFKWriteBuf()
//   _exploit_mach_kwritebuf  →  DFKMachKWriteBuf()
//   _physrw_pte_cleanup      →  DFPTECleanup()
//   _pte_fault_handler       →  内部（DFPhysRW 的回调）
//   _weightBufs_kreadbuf     →  DFFallbackKReadBuf()（备选原语）
//   _weightBufs_kwritebuf    →  DFFallbackKWriteBuf()
//   _wb_kread32/_wb_kwrite64 →  DFKRead32/DFKWrite64（备选后端）
//
// 设计：优先 physrw（速度快），失败回落 weightBufs（兼容性广）。
//

#ifndef DF_KERNEL_BRIDGE_H
#define DF_KERNEL_BRIDGE_H

#include <stdint.h>
#include <stdbool.h>
#include <stddef.h>
#include <sys/types.h>

// 后端类型
typedef enum {
    DFKB_None       = 0,
    DFKB_PhysRW     = 1,   // physrw（页表技巧）
    DFKB_WeightBufs = 2,   // weightBufs（CVE-2023-41974）
} DFKBBackendKind;

// 初始化结果
typedef struct {
    bool ok;
    DFKBBackendKind backend;
    uint64_t kernel_base;      // 内核 __TEXT 基址
    uint64_t kernel_slide;     // KASLR slide
    uint64_t ttbr1;            // 内核页表根
    int32_t  page_shift;       // vm_kernel_page_shift（通常 14）
    int32_t  page_size;        // vm_kernel_page_size（通常 16384）
    char     error[256];
} DFKBInfo;

// ---------- 生命周期 ----------
// 返回 true 表示已拿到内核读写能力
bool DFKBInit(void);
void DFKBDeinit(void);
const DFKBInfo *DFKBGetInfo(void);

// ---------- 读写（内核虚拟地址） ----------
bool DFKReadBuf(void *dst, uint64_t kaddr, size_t size);
bool DFKWriteBuf(uint64_t kaddr, const void *src, size_t size);

uint64_t DFKRead64(uint64_t kaddr);
uint32_t DFKRead32(uint64_t kaddr);
void     DFKWrite64(uint64_t kaddr, uint64_t val);
void     DFKWrite32(uint64_t kaddr, uint32_t val);

// ---------- physrw 专用 ----------
// 把任意物理页映射到可访问的虚拟地址，用于批量读写
bool DFPhysMapPage(uint64_t pa, void **outUserAddr);
bool DFPhysUnmapPage(void *userAddr);
// 页表项回滚（对应原版 _physrw_pte_cleanup）
void DFPTECleanup(void);

// ---------- 备选原语（weightBufs） ----------
bool DFFallbackKReadBuf(void *dst, uint64_t kaddr, size_t size);
bool DFFallbackKWriteBuf(uint64_t kaddr, const void *src, size_t size);

// ---------- 进程相关 ----------
// 取目标进程的页表根（TTBR0），用于跨进程读
uint64_t DFGetProcTTBR0(pid_t pid);

#endif // DF_KERNEL_BRIDGE_H
