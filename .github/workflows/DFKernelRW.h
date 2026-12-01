//
// DFKernelRW.h — 内核读写抽象层（physrw 架构）
//
// 分层设计（与原版 _physrw_pte_cleanup 的结构对应）：
//
//   ┌──────────────────────────────────────┐
//   │  上层：kread64 / kwrite64 / kreadbuf  │  ← 内核虚拟地址读写
//   ├──────────────────────────────────────┤
//   │  中层：physread64 / physwrite64      │  ← 物理地址读写
//   ├──────────────────────────────────────┤
//   │  转换：virt_to_phys / phys_to_kva    │  ← 页表遍历（本文件实现数学）
//   ├──────────────────────────────────────┤
//   │  底层：vuln_*()  漏洞原语            │  ← 需接入可用漏洞（kfd 等）
//   └──────────────────────────────────────┘
//
// 说明：底层漏洞原语属于"研究级"工作，需要针对具体 iOS 版本的内核漏洞。
//       本文件把中层与上层完整实现，底层以函数指针形式留接口。
//

#ifndef DF_KERNEL_RW_H
#define DF_KERNEL_RW_H

#include <stdint.h>
#include <stdbool.h>
#include <stddef.h>

// ---------------- 页表参数（16KB granule，iOS 默认） ----------------
typedef struct {
    uint32_t granule_shift;   // 16KB → 14；4KB → 12
    uint32_t levels;          // iOS 16KB：通常 3 级（L1/L2/L3）
    uint32_t t0sz;            // TTBR0 地址空间位数（用户空间）
    uint32_t t1sz;            // TTBR1 地址空间位数（内核空间）
    uint64_t pac_mask;        // arm64e 指针签名掩码
    bool     use_pac;         // 是否需要剥离 PAC
} DFPageTableConfig;

// ---------------- 物理地址描述 ----------------
typedef struct {
    uint64_t pa;              // 物理地址
    uint32_t page_size;       // 该页大小（16KB 或 2MB/1GB 大页）
    bool     valid;
} DFPhysAddr;

// ---------------- 底层漏洞原语接口 ----------------
// 实现者需要提供：
//   vuln_init()          初始化漏洞，拿到内核基址、进程页表根
//   vuln_read_phys(pa)   读 8 字节物理内存
//   vuln_write_phys(pa, v) 写 8 字节物理内存
typedef struct {
    bool     (*init)(void);
    uint64_t (*read_phys64)(uint64_t pa);
    void     (*write_phys64)(uint64_t pa, uint64_t val);
    uint64_t kernel_base;     // 内核 __TEXT 基址（KASLR slide 后）
    uint64_t kttbr;           // 内核页表根（TTBR1）
    uint64_t uttbr;           // 目标进程页表根（TTBR0）
} DFVulnBackend;

// ---------------- 对外 API ----------------
typedef struct DFKernelRW DFKernelRW;

struct DFKernelRW {
    DFVulnBackend backend;
    DFPageTableConfig pt;

    bool     (*init)(DFKernelRW *self, DFVulnBackend backend, DFPageTableConfig cfg);
    uint64_t (*kread64)(DFKernelRW *self, uint64_t kva);
    void     (*kwrite64)(DFKernelRW *self, uint64_t kva, uint64_t val);
    bool     (*kreadbuf)(DFKernelRW *self, uint64_t kva, void *out, size_t len);
    bool     (*kwritebuf)(DFKernelRW *self, uint64_t kva, const void *in, size_t len);
    DFPhysAddr (*virt_to_phys)(DFKernelRW *self, uint64_t kva, bool kernel_space);
    void     (*cleanup)(DFKernelRW *self);
};

// 创建实例（需自带后端实现）
DFKernelRW *DFKernelRWCreate(DFVulnBackend backend, DFPageTableConfig cfg);

// 默认配置：iOS 16KB granule
DFPageTableConfig DFPageTableConfigDefault(void);

// 跨进程页表遍历（用目标进程的 TTBR）
// 返回 0 表示无法转换；pageSize 可为 NULL
uint64_t DFVirtToPhysWithTTBR(uint64_t ttbr, uint64_t va, uint64_t *pageSize);

#endif // DF_KERNEL_RW_H
