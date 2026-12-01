//
// DFProc.h — 进程枚举（不依赖 <libproc.h>）
//
// 原因：theos 的精简 iOS SDK 里没有 usr/include/libproc.h，
//       但 libSystem 里这些符号是存在的，直接自己声明即可。
//
#ifndef DF_PROC_H
#define DF_PROC_H

#include <stdint.h>
#include <sys/types.h>
#include <mach/mach.h>

// proc_listpids 的 type 常量（与 libproc.h 中的 PROC_ALL_PIDS 一致）
#define DF_PROC_ALL_PIDS 1

// libSystem 导出的符号（自行声明，避免依赖头文件）
extern int proc_listpids(uint32_t type, uint32_t typeinfo,
                         void *buffer, int buffersize);
extern int proc_name(int pid, void *buffer, uint32_t buffersize);
extern int proc_pidpath(int pid, void *buffer, uint32_t buffersize);

// 部分精简 SDK 不声明这个，自己补上（签名与 mach/task.h 一致）
extern kern_return_t task_for_pid(mach_port_t target_tport, int pid, mach_port_t *t);

#endif // DF_PROC_H
