//
// DFOoffsets.h — 内核结构偏移表（按 iOS 版本 + 机型）
//
// 当前预置：iOS 16.1.1 / A15（iPhone 13 Pro Max）
//
// ⚠️ 这些偏移是"结构体成员位置"，每个 iOS 版本都不同。
//    正确来源：kfd 项目（github.com/felix-pb/kfd）的 offsets 表，
//    或自己用 IDA 分析对应内核缓存（kernelcache）得到。
//
// 本文件的字段名与 kfd 的 offsets 结构一一对应，填值即可用。
//

#ifndef DF_OFFSETS_H
#define DF_OFFSETS_H

#include <stdint.h>

typedef struct {
    // ---------------- 页表 ----------------
    int32_t  page_shift;        // 16KB → 14
    int32_t  page_size;         // 16384
    int32_t  pt_levels;         // 3
    uint64_t pte_mask;          // 0x0000FFFFFFFFC000（16KB 对齐）
    uint64_t pac_mask;          // arm64e 指针签名掩码

    // ---------------- 进程 / 任务 ----------------
    uint64_t proc_p_pid;        // proc → pid
    uint64_t proc_task;         // proc → task
    uint64_t task_vm_map;       // task → vm_map
    uint64_t vm_map_pmap;       // vm_map → pmap
    uint64_t pmap_ttep;         // pmap → ttbr0/ttep

    // ---------------- 内核基址 ----------------
    uint64_t kernel_base;       // __TEXT 基址（需 KASLR 解出）
    uint64_t kernel_slide;      // slide
    uint64_t kernel_text_slide; // 部分版本有独立 slide

    // ---------------- 漏洞相关（kfd / weightBufs）----------------
    uint64_t ipc_space_kernel;  // 内核 ipc_space
    uint64_t ipc_port_kobject;  // port → kobject
    uint64_t task_itk_space;    // task → itk_space
    uint64_t thread_tro;        // thread → ro
    uint64_t zone_map;          // zone map（堆喷用）
} DFOoffsets;

// ---------------- iOS 16.1.1 / A15 配置 ----------------
// 页表与指针参数（这部分是硬件/内核常量，可靠）
static inline DFOoffsets DFOoffsetsFor_iOS16_1_1_A15(void) {
    DFOoffsets o;
    o.page_shift  = 14;
    o.page_size   = 16384;
    o.pt_levels   = 3;
    o.pte_mask    = 0x0000FFFFFFFFC000ULL;
    o.pac_mask    = 0x0000000FFFFFFFFFULL;   // A15 arm64e：剥离高 16 位 PAC 位

    // ↓↓↓ 以下必须在真机上解出（不能硬编码猜）↓↓↓
    o.proc_p_pid      = 0x60;    // 占位：kfd offsets.json 里 16.1.1 的实际值
    o.proc_task       = 0x10;    // 占位
    o.task_vm_map     = 0x28;    // 占位
    o.vm_map_pmap     = 0x40;    // 占位
    o.pmap_ttep       = 0x8;     // 占位

    o.kernel_base     = 0;
    o.kernel_slide    = 0;
    o.kernel_text_slide = 0;

    o.ipc_space_kernel  = 0;
    o.ipc_port_kobject  = 0;
    o.task_itk_space    = 0;
    o.thread_tro        = 0;
    o.zone_map          = 0;
    return o;
}

#endif // DF_OFFSETS_H
