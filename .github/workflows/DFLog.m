#import "DFLog.h"
#include "DFConfig.h"
#include <stdarg.h>
#include <stdio.h>

static NSMutableArray<NSString *> *gLines = nil;
static NSString *gPath = nil;
static NSLock *gLock = nil;

static void df_log_init(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        gLines = [NSMutableArray array];
        gLock = [[NSLock alloc] init];
    });
}

void DFLog(const char *fmt, ...) {
    df_log_init();
    char buf[1024];
    va_list ap;
    va_start(ap, fmt);
    vsnprintf(buf, sizeof(buf), fmt, ap);
    va_end(ap);

    if (!gPath) {
        NSString *docs = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory,
                                                            NSUserDomainMask, YES).firstObject;
        gPath = [docs stringByAppendingPathComponent:@"dfcheat.log"];
    }

    NSDateFormatter *f = [[NSDateFormatter alloc] init];
    f.dateFormat = @"HH:mm:ss.SSS";
    NSString *line = [NSString stringWithFormat:@"%@ %s",
                      [f stringFromDate:[NSDate date]], buf];

    NSLog(@"[DFCheat] %@", line);

    [gLock lock];
    [gLines addObject:line];
    while (gLines.count > 500) [gLines removeObjectAtIndex:0];
    [gLock unlock];

#if DF_ENABLE_LOG
    NSData *d = [[line stringByAppendingString:@"\n"] dataUsingEncoding:NSUTF8StringEncoding];
    if (d) {
        NSFileHandle *fh = [NSFileHandle fileHandleForWritingAtPath:gPath];
        if (!fh) {
            [d writeToFile:gPath atomically:YES];
        } else {
            @try {
                [fh seekToEndOfFile];
                [fh writeData:d];
                [fh closeFile];
            } @catch (NSException *e) { (void)e; }
        }
    }
#endif
}

NSString *DFLogRecent(int n) {
    df_log_init();
    [gLock lock];
    NSInteger cnt = MIN((NSInteger)gLines.count, (NSInteger)n);
    NSArray *tail = [gLines subarrayWithRange:NSMakeRange(gLines.count - cnt, cnt)];
    [gLock unlock];
    return [tail componentsJoinedByString:@"\n"];
}

NSString *DFLogFilePath(void) {
    df_log_init();
    if (!gPath) {
        NSString *docs = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory,
                                                            NSUserDomainMask, YES).firstObject;
        gPath = [docs stringByAppendingPathComponent:@"dfcheat.log"];
    }
    return gPath;
}

void DFLogClear(void) {
    df_log_init();
    [gLock lock];
    [gLines removeAllObjects];
    [gLock unlock];
    [[NSFileManager defaultManager] removeItemAtPath:DFLogFilePath() error:nil];
}
