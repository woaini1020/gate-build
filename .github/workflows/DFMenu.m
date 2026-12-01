//
// DFMenu.m — 悬浮球 + 设置面板
//
// 关键修复：窗口同样需要挂 scene；拿不到 scene 时把控件直接加到
//           App 自己的根视图上（兜底，确保一定能看到）。
//
#import <UIKit/UIKit.h>
#include "DFConfig.h"
#include "DFCheatCore.h"
#include "DFLog.h"
#include "DFUIUtil.h"

extern void DFOverlayShow(void);

@interface DFMenuController : NSObject
+ (instancetype)shared;
@property (nonatomic, strong) UIWindow *win;
@property (nonatomic, strong) UIButton *orb;
@property (nonatomic, strong) UIView *panel;
@property (nonatomic, assign) BOOL panelOpen;
- (void)install;
@end

@implementation DFMenuController

+ (instancetype)shared {
    static DFMenuController *s;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ s = [[DFMenuController alloc] init]; });
    return s;
}

- (void)install {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (self.win) return;
        DFLog("菜单安装: %@", DFSceneInfo());

        CGRect b = [UIScreen mainScreen].bounds;
        CGFloat d = DF_MENU_ORB_SIZE;
        CGFloat pw = DF_MENU_PANEL_W;

        // ---- 悬浮球 ----
        UIButton *orb = [UIButton buttonWithType:UIButtonTypeCustom];
        orb.frame = CGRectMake(b.size.width - d - 14, b.size.height * 0.42, d, d);
        orb.backgroundColor = [UIColor colorWithRed:0.10 green:0.20 blue:0.38 alpha:0.92];
        orb.layer.cornerRadius = d / 2.0;
        orb.layer.borderWidth = 1.0;
        orb.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.25].CGColor;
        [orb setTitle:@"⚙" forState:UIControlStateNormal];
        [orb setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
        orb.titleLabel.font = [UIFont systemFontOfSize:22];
        [orb addTarget:self action:@selector(togglePanel) forControlEvents:UIControlEventTouchUpInside];
        UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self
                                                                             action:@selector(onPan:)];
        [orb addGestureRecognizer:pan];
        self.orb = orb;

        // ---- 面板 ----
        UIView *p = [[UIView alloc] initWithFrame:CGRectMake(b.size.width - pw - 12,
                                                            b.size.height * 0.16, pw, 392)];
        p.backgroundColor = [UIColor colorWithWhite:0.06 alpha:0.94];
        p.layer.cornerRadius = 14;
        p.layer.borderWidth = 0.8;
        p.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.14].CGColor;
        p.hidden = YES;

        UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(14, 10, pw - 28, 24)];
        title.text = @"设置";
        title.textColor = [UIColor whiteColor];
        title.font = [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold];
        [p addSubview:title];

        NSArray *items = @[
            @[@"透视", @"espOn"],
            @[@"方框", @"boxOn"],
            @[@"骨骼", @"skelOn"],
            @[@"血条", @"healthOn"],
            @[@"距离", @"distOn"],
            @[@"自瞄", @"aimOn"],
            @[@"忽略队友", @"teamCheck"],
        ];
        CGFloat y = 42;
        for (NSArray *it in items) {
            UILabel *l = [[UILabel alloc] initWithFrame:CGRectMake(14, y + 4, 150, 22)];
            l.text = it[0];
            l.textColor = [UIColor colorWithWhite:0.9 alpha:1];
            l.font = [UIFont systemFontOfSize:13];
            [p addSubview:l];

            UISwitch *sw = [[UISwitch alloc] initWithFrame:CGRectMake(pw - 66, y, 51, 31)];
            sw.transform = CGAffineTransformMakeScale(0.78, 0.78);
            sw.tag = (NSInteger)[items indexOfObject:it] + 200;
            sw.on = [self boolForKey:it[1]];
            [sw addTarget:self action:@selector(onSwitch:) forControlEvents:UIControlEventValueChanged];
            [p addSubview:sw];
            y += 34;
        }

        UILabel *status = [[UILabel alloc] initWithFrame:CGRectMake(14, y + 4, pw - 28, 40)];
        status.numberOfLines = 3;
        status.textColor = [UIColor colorWithRed:0.5 green:0.9 blue:0.6 alpha:1];
        status.font = [UIFont monospacedSystemFontOfSize:9 weight:UIFontWeightRegular];
        status.tag = 300;
        [p addSubview:status];
        y += 48;

        CGFloat bw = (pw - 28 - 16) / 3.0;
        UIButton *scan = [self makeButton:@"扫描" tag:401];
        scan.frame = CGRectMake(14, y, bw, 34);
        [p addSubview:scan];
        UIButton *logBtn = [self makeButton:@"日志" tag:402];
        logBtn.frame = CGRectMake(14 + bw + 8, y, bw, 34);
        [p addSubview:logBtn];
        UIButton *close = [self makeButton:@"收起" tag:403];
        close.frame = CGRectMake(14 + (bw + 8) * 2, y, bw, 34);
        [p addSubview:close];

        [scan addTarget:self action:@selector(onScan) forControlEvents:UIControlEventTouchUpInside];
        [logBtn addTarget:self action:@selector(onLog) forControlEvents:UIControlEventTouchUpInside];
        [close addTarget:self action:@selector(togglePanel) forControlEvents:UIControlEventTouchUpInside];

        self.panel = p;

        // ---- 组装窗口 ----
        UIWindow *w = [[UIWindow alloc] initWithFrame:b];
        w.windowLevel = UIWindowLevelAlert + 120;
        w.backgroundColor = [UIColor clearColor];
        w.rootViewController = [[UIViewController alloc] init];
        w.rootViewController.view.backgroundColor = [UIColor clearColor];
        [w.rootViewController.view addSubview:orb];
        [w.rootViewController.view addSubview:p];

        DFAttachWindow(w);
        w.hidden = NO;
        [w makeKeyAndVisible];
        self.win = w;

        // 兜底：无 scene 时直接挂到 App 根视图
        if (!w.windowScene) {
            UIView *host = DFHostView();
            if (host) {
                [orb removeFromSuperview];
                [p removeFromSuperview];
                [host addSubview:orb];
                [host addSubview:p];
                DFLog("菜单使用兜底容器（App 根视图）");
            }
        }

        DFLog("菜单已安装 (windowScene=%@)", w.windowScene ? @"有" : @"无");
        [self refreshStatus];
    });
}

- (UIButton *)makeButton:(NSString *)t tag:(NSInteger)tag {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
    b.backgroundColor = [UIColor colorWithWhite:1 alpha:0.10];
    b.layer.cornerRadius = 8;
    [b setTitle:t forState:UIControlStateNormal];
    [b setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    b.titleLabel.font = [UIFont systemFontOfSize:12];
    b.tag = tag;
    return b;
}

- (BOOL)boolForKey:(NSString *)k {
    DFCheatSettings s = [DFCheatCore shared].settings;
    if ([k isEqualToString:@"espOn"]) return s.espOn;
    if ([k isEqualToString:@"boxOn"]) return s.boxOn;
    if ([k isEqualToString:@"skelOn"]) return s.skelOn;
    if ([k isEqualToString:@"healthOn"]) return s.healthOn;
    if ([k isEqualToString:@"distOn"]) return s.distOn;
    if ([k isEqualToString:@"aimOn"]) return s.aimOn;
    if ([k isEqualToString:@"teamCheck"]) return s.teamCheck;
    return NO;
}

- (void)onSwitch:(UISwitch *)sw {
    NSArray *keys = @[@"espOn", @"boxOn", @"skelOn", @"healthOn",
                      @"distOn", @"aimOn", @"teamCheck"];
    NSInteger idx = sw.tag - 200;
    if (idx < 0 || idx >= (NSInteger)keys.count) return;
    NSString *k = keys[idx];
    DFCheatCore *core = [DFCheatCore shared];
    DFCheatSettings s = core.settings;
    BOOL v = sw.on;
    if ([k isEqualToString:@"espOn"]) s.espOn = v;
    else if ([k isEqualToString:@"boxOn"]) s.boxOn = v;
    else if ([k isEqualToString:@"skelOn"]) s.skelOn = v;
    else if ([k isEqualToString:@"healthOn"]) s.healthOn = v;
    else if ([k isEqualToString:@"distOn"]) s.distOn = v;
    else if ([k isEqualToString:@"aimOn"]) s.aimOn = v;
    else if ([k isEqualToString:@"teamCheck"]) s.teamCheck = v;
    core.settings = s;
    DFLog("设置 %@ = %d", k, (int)v);
    [self refreshStatus];
}

- (void)refreshStatus {
    UILabel *st = (UILabel *)[self.panel viewWithTag:300];
    if (!st) return;
    DFCheatCore *c = [DFCheatCore shared];
    st.text = [NSString stringWithFormat:@"内核:%@  游戏:%@  实体:%d  FPS:%d\n%@",
               c.kernelReady ? @"就绪" : @"无",
               c.gameAttached ? @"已连" : @"演示",
               c.entityCount, c.fps, c.statusText];
}

- (void)togglePanel {
    self.panelOpen = !self.panelOpen;
    self.panel.hidden = !self.panelOpen;
    if (self.panelOpen) [self refreshStatus];
}

- (void)onPan:(UIPanGestureRecognizer *)g {
    UIView *sv = self.orb.superview;
    if (!sv) return;
    CGPoint t = [g translationInView:sv];
    CGPoint c = self.orb.center;
    self.orb.center = CGPointMake(c.x + t.x, c.y + t.y);
    [g setTranslation:CGPointZero inView:sv];
}

- (void)onScan {
    DFLog("请求扫描…");
    dispatch_async(dispatch_get_global_queue(0, 0), ^{
        [[DFCheatCore shared] runAutoScan];
        dispatch_async(dispatch_get_main_queue(), ^{ [self refreshStatus]; });
    });
}

- (void)onLog {
    NSString *recent = DFLogRecent(30);
    dispatch_async(dispatch_get_main_queue(), ^{
        UIAlertController *a = [UIAlertController alertControllerWithTitle:@"日志"
                                                                   message:recent
                                                            preferredStyle:UIAlertControllerStyleAlert];
        [a addAction:[UIAlertAction actionWithTitle:@"关闭" style:UIAlertActionStyleCancel handler:nil]];
        UIViewController *vc = self.win.rootViewController;
        if (!vc) {
            for (UIWindow *w in UIApplication.sharedApplication.windows) {
                if (w.rootViewController) { vc = w.rootViewController; break; }
            }
        }
        if (vc && !vc.presentedViewController) [vc presentViewController:a animated:YES completion:nil];
    });
}

@end

void DFMenuInstall(void) { [[DFMenuController shared] install]; }
