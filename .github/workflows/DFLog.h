//
// DFLog.h / DFLog.m — 轻量日志（内存环形 + 文件 + 屏幕取最近 N 条）
//
#import <Foundation/Foundation.h>

void DFLog(const char *fmt, ...);
NSString *DFLogRecent(int lines);
NSString *DFLogFilePath(void);
void DFLogClear(void);
