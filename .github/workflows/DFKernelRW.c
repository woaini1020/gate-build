//
// DFKernelRW.c — 页表遍历与内核读写实现（数学部分完整）
//
// 这里实现的是「给定漏洞原语之后」的部分：
//   virt_to_phys  虚拟地址 → 物理地址（按 ARM64 页表格式逐级遍历）
//   kread64/kwrite64  内核虚拟地址读写
//   kreadbuf/kwritebuf 批量读写（跨页安全）
//
// 依赖底层提供 read_phys64 / write_phys64（由漏洞原语实现）。
//

#include "DFKernelRW.h"
#include <string.h>
#include <stdlib.h>

// 当前生效的实例（供跨进程页表遍历使用）
static DFKernelRW *gActiveRW = NULL;

// ---------------- ARM64 页表项格式 ----------------
#define PTE_VALID        (1ULL << 0)
#define PTE_TYPE_MASK    (3ULL << 0)
#define PTE_TYPE_BLOCK   (1ULL << 0)        // 块描述符（大页）
#define PTE_TYPE_TABLE   (3ULL << 0)        // 表描述符（下一级页表）
#define PTE_TYPE_PAGE    (3ULL << 0)        // 页描述符
#define PTE_ADDR_MASK    0x0000FFFFFFFFFFC0ULL   // 输出地址掩码（4KB 对齐）
#define PTE_ADDR_MASK16K 0x0000FFFFFFFFC000ULL   // 16KB 对齐
#define PTE_AF           (1ULL << 10)       // Access Flag
#define PTE_AP_MASK      (3ULL << 6)

// 索引抽取（通用，按 granule_shift 参数化）
static inline uint64_t pt_index(uint64_t va, int level, uint32_t granule_shift, uint32_t levels) {
    // 例：16KB granule（shift=14）3 级：
    //   L1: bits[38:36]  L2: bits[35:25]  L3: bits[24:14]  offset: bits[13:0]
    int shift = granule_shift + (levels - level) * 11;
    return (va >> shift) & 0x7FF;
}

static inline uint64_t strip_pac(uint64_t p, uint64_t mask, bool use) {
    return use ? (p & ~mask) : p;
}

// ---------------- 虚拟地址 → 物理地址 ----------------
static DFPhysAddr impl_virt_to_phys(DFKernelRW *self, uint64_t va, bool kernel_space) {
    DFPhysAddr res = {0, 0, false};
    DFVulnBackend *b = &self->backend;
    if (!b->read_phys64) return res;

    uint64_t table = kernel_space ? b->kttbr : b->uttbr;
    if (!table) return res;

    uint32_t gshift = self->pt.granule_shift;
    uint32_t levels = self->pt.levels;

    for (uint32_t lvl = 1; lvl <= levels; lvl++) {
        uint64_t idx = pt_index(va, lvl, gshift, levels);
        uint64_t entry_pa = table + idx * 8;
        uint64_t entry = b->read_phys64(entry_pa);
        if (!(entry & PTE_VALID)) return res;

        uint64_t type = entry & PTE_TYPE_MASK;
        bool last = (lvl == levels);

        if (type == PTE_TYPE_TABLE) {
            // 指向下一级页表
            uint64_t next = entry & (gshift == 14 ? PTE_ADDR_MASK16K : PTE_ADDR_MASK);
            table = strip_pac(next, self->pt.pac_mask, self->pt.use_pac);
            continue;
        }

        if (type == PTE_TYPE_BLOCK || (last && type == PTE_TYPE_PAGE)) {
            // 叶子：块（大页）或页
            uint64_t base = entry & (gshift == 14 ? PTE_ADDR_MASK16K : PTE_ADDR_MASK);
            base = strip_pac(base, self->pt.pac_mask, self->pt.use_pac);
            uint32_t block_shift = gshift + (levels - lvl) * 11;
            uint64_t offset = va & ((1ULL << block_shift) - 1);
            res.pa = base + offset;
            res.page_size = 1u << block_shift;
            res.valid = true;
            return res;
        }
        // 无效描述符
        return res;
    }
    return res;
}

// ---------------- 内核虚拟地址读写 ----------------
static uint64_t impl_kread64(DFKernelRW *self, uint64_t kva) {
    DFPhysAddr pa = impl_virt_to_phys(self, kva, true);
    if (!pa.valid) {
        // 尝试按用户空间页表再查一次（部分对象映射在用户表）
        pa = impl_virt_to_phys(self, kva, false);
        if (!pa.valid) return 0;
    }
    return self->backend.read_phys64(pa.pa);
}

static void impl_kwrite64(DFKernelRW *self, uint64_t kva, uint64_t val) {
    DFPhysAddr pa = impl_virt_to_phys(self, kva, true);
    if (!pa.valid) pa = impl_virt_to_phys(self, kva, false);
    if (!pa.valid) return;
    self->backend.write_phys64(pa.pa, val);
}

// ---------------- 批量读写（逐 8 字节，跨页安全） ----------------
static bool impl_kreadbuf(DFKernelRW *self, uint64_t kva, void *out, size_t len) {
    uint8_t *p = (uint8_t *)out;
    for (size_t i = 0; i < len; ) {
        // 计算当前页剩余
        DFPhysAddr pa = impl_virt_to_phys(self, kva + i, true);
        if (!pa.valid) pa = impl_virt_to_phys(self, kva + i, false);
        if (!pa.valid) return false;

        uint64_t page_left = pa.page_size - (pa.pa & (pa.page_size - 1));
        size_t chunk = (size_t)((page_left < (len - i)) ? page_left : (len - i));

        // 按 8 字节对齐读取
        size_t off = 0;
        while (off + 8 <= chunk) {
            uint64_t v = self->backend.read_phys64(pa.pa + off);
            memcpy(p + i + off, &v, 8);
            off += 8;
        }
        if (off < chunk) {
            uint64_t v = self->backend.read_phys64(pa.pa + off);
            memcpy(p + i + off, &v, chunk - off);
        }
        i += chunk;
    }
    return true;
}

static bool impl_kwritebuf(DFKernelRW *self, uint64_t kva, const void *in, size_t len) {
    const uint8_t *p = (const uint8_t *)in;
    for (size_t i = 0; i < len; ) {
        DFPhysAddr pa = impl_virt_to_phys(self, kva + i, true);
        if (!pa.valid) pa = impl_virt_to_phys(self, kva + i, false);
        if (!pa.valid) return false;

        uint64_t page_left = pa.page_size - (pa.pa & (pa.page_size - 1));
        size_t chunk = (size_t)((page_left < (len - i)) ? page_left : (len - i));

        size_t off = 0;
        while (off + 8 <= chunk) {
            uint64_t v = 0;
            memcpy(&v, p + i + off, 8);
            self->backend.write_phys64(pa.pa + off, v);
            off += 8;
        }
        if (off < chunk) {
            uint64_t v = self->backend.read_phys64(pa.pa + off);
            memcpy(&v, p + i + off, chunk - off);
            self->backend.write_phys64(pa.pa + off, v);
        }
        i += chunk;
    }
    return true;
}

// ---------------- 初始化 / 清理 ----------------
static bool impl_init(DFKernelRW *self, DFVulnBackend backend, DFPageTableConfig cfg) {
    self->backend = backend;
    self->pt = cfg;
    if (!backend.init) return false;
    if (!backend.init()) return false;
    if (!backend.read_phys64 || !backend.write_phys64) return false;
    if (!backend.kttbr) return false;
    return true;
}

// 「PTE 清理」：把遍历过程中被我们临时改动的页表项恢复
// 真实实现里通常记录 (pa, 原值) 列表，退出时回写
typedef struct { uint64_t pa, old; } DFPTEBackup;
static DFPTEBackup *g_backup = NULL;
static size_t g_backup_n = 0, g_backup_cap = 0;

void DFPTEBackupRecord(DFKernelRW *self, uint64_t pa) {
    if (g_backup_n == g_backup_cap) {
        g_backup_cap = g_backup_cap ? g_backup_cap * 2 : 32;
        g_backup = realloc(g_backup, g_backup_cap * sizeof(DFPTEBackup));
    }
    g_backup[g_backup_n].pa = pa;
    g_backup[g_backup_n].old = self->backend.read_phys64(pa);
    g_backup_n++;
}

static void impl_cleanup(DFKernelRW *self) {
    for (size_t i = g_backup_n; i > 0; i--) {
        self->backend.write_phys64(g_backup[i-1].pa, g_backup[i-1].old);
    }
    free(g_backup);
    g_backup = NULL;
    g_backup_n = g_backup_cap = 0;
}

DFPageTableConfig DFPageTableConfigDefault(void) {
    DFPageTableConfig c;
    c.granule_shift = 14;     // 16KB
    c.levels = 3;
    c.t0sz = 25;
    c.t1sz = 25;
    c.pac_mask = 0x0000000FFFFFFFFFULL;   // 按设备实际调整
    c.use_pac = true;
    return c;
}

DFKernelRW *DFKernelRWCreate(DFVulnBackend backend, DFPageTableConfig cfg) {
    DFKernelRW *rw = calloc(1, sizeof(DFKernelRW));
    rw->init = impl_init;
    rw->kread64 = impl_kread64;
    rw->kwrite64 = impl_kwrite64;
    rw->kreadbuf = impl_kreadbuf;
    rw->kwritebuf = impl_kwritebuf;
    rw->virt_to_phys = impl_virt_to_phys;
    rw->cleanup = impl_cleanup;
    if (!rw->init(rw, backend, cfg)) {
        free(rw);
        return NULL;
    }
    gActiveRW = rw;
    return rw;
}

// ============================================================
// 跨进程页表遍历：用指定的 TTBR（目标进程页表根）把虚拟地址转物理地址
// 供 DFGameLinkPhys.m 读取游戏内存时使用
// ============================================================
uint64_t DFVirtToPhysWithTTBR(uint64_t ttbr, uint64_t va, uint64_t *pageSize) {
    if (!gActiveRW || !ttbr) return 0;

    // 临时把两个 TTBR 都指向目标进程的页表根
    DFVulnBackend saved = gActiveRW->backend;
    gActiveRW->backend.kttbr = ttbr;
    gActiveRW->backend.uttbr = ttbr;

    DFPhysAddr pa = impl_virt_to_phys(gActiveRW, va, true);
    if (!pa.valid) pa = impl_virt_to_phys(gActiveRW, va, false);

    gActiveRW->backend = saved;

    if (!pa.valid) return 0;
    if (pageSize) *pageSize = pa.page_size;
    return pa.pa;
}
