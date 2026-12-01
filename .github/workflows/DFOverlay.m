//
// DFOverlay.m — ESP 渲染层（透明覆盖窗口，触摸穿透）
//
// 关键修复：iOS 13+ scene 架构下，UIWindow 必须挂到 UIWindowScene 才显示。
//          若拿不到 scene，则直接把渲染视图塞进 App 自己的窗口（兜底）。
//
#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#include "DFAimMath.h"
#include "DFConfig.h"
#include "DFCheatCore.h"
#include "DFLog.h"
#include "DFUIUtil.h"

@interface DFESPView : UIView
@end

@implementation DFESPView

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.backgroundColor = [UIColor clearColor];
        self.opaque = NO;
        self.userInteractionEnabled = NO;
        self.clearsContextBeforeDrawing = YES;
        self.tag = 8801;
    }
    return self;
}

- (void)drawRect:(CGRect)rect {
    DFCheatCore *core = [DFCheatCore shared];
    DFCheatSettings st = core.settings;
    if (!st.espOn) return;

    CGContextRef ctx = UIGraphicsGetCurrentContext();
    if (!ctx) return;

    DFCamera cam = [core camera];
    DFEntity ents[64];
    int n = [core copyEntities:ents max:64];
    if (n <= 0) return;

    for (int i = 0; i < n; i++) {
        DFEntity e = ents[i];
        if (st.teamCheck && e.team == 1) continue;
        if (e.distance > DF_ESP_MAX_DIST_M) continue;

        DFVec2 headS, chestS, pelvisS, footS;
        if (!df_world_to_screen(&cam, e.head, &headS)) continue;
        if (!df_world_to_screen(&cam, e.chest, &chestS)) continue;
        if (!df_world_to_screen(&cam, e.pelvis, &pelvisS)) continue;
        if (!df_world_to_screen(&cam, e.origin, &footS)) continue;

        CGFloat h = footS.y - headS.y;
        if (h < 8 || h > 2000) continue;
        CGFloat w = h * 0.42f;
        CGRect box = CGRectMake(chestS.x - w / 2.0f, headS.y, w, h);

        UIColor *color = (e.team == 1) ? [UIColor greenColor] : [UIColor redColor];
        CGContextSetStrokeColorWithColor(ctx, color.CGColor);
        CGContextSetLineWidth(ctx, 1.6);

        if (st.boxOn) {
            CGContextStrokeRect(ctx, box);
            CGFloat c = h * 0.16f;
            CGContextBeginPath(ctx);
            CGContextMoveToPoint(ctx, CGRectGetMinX(box), CGRectGetMinY(box) + c);
            CGContextAddLineToPoint(ctx, CGRectGetMinX(box), CGRectGetMinY(box));
            CGContextAddLineToPoint(ctx, CGRectGetMinX(box) + c, CGRectGetMinY(box));
            CGContextMoveToPoint(ctx, CGRectGetMaxX(box) - c, CGRectGetMinY(box));
            CGContextAddLineToPoint(ctx, CGRectGetMaxX(box), CGRectGetMinY(box));
            CGContextAddLineToPoint(ctx, CGRectGetMaxX(box), CGRectGetMinY(box) + c);
            CGContextMoveToPoint(ctx, CGRectGetMinX(box), CGRectGetMaxY(box) - c);
            CGContextAddLineToPoint(ctx, CGRectGetMinX(box), CGRectGetMaxY(box));
            CGContextAddLineToPoint(ctx, CGRectGetMinX(box) + c, CGRectGetMaxY(box));
            CGContextMoveToPoint(ctx, CGRectGetMaxX(box) - c, CGRectGetMaxY(box));
            CGContextAddLineToPoint(ctx, CGRectGetMaxX(box), CGRectGetMaxY(box));
            CGContextAddLineToPoint(ctx, CGRectGetMaxX(box), CGRectGetMaxY(box) - c);
            CGContextStrokePath(ctx);
        }

        if (st.skelOn) {
            CGContextSetLineWidth(ctx, 1.0);
            CGContextMoveToPoint(ctx, headS.x, headS.y);
            CGContextAddLineToPoint(ctx, chestS.x, chestS.y);
            CGContextAddLineToPoint(ctx, pelvisS.x, pelvisS.y);
            CGContextStrokePath(ctx);
        }

        if (st.healthOn) {
            CGFloat bw = 3, bh = h * 0.62f;
            CGRect bg = CGRectMake(CGRectGetMinX(box) - 8, CGRectGetMinY(box), bw, bh);
            CGContextSetFillColorWithColor(ctx, [[UIColor colorWithWhite:0 alpha:0.45] CGColor]);
            CGContextFillRect(ctx, bg);
            CGRect fill = CGRectMake(CGRectGetMinX(bg),
                                     CGRectGetMinY(bg) + bh * (1 - e.health), bw, bh * e.health);
            CGContextSetFillColorWithColor(ctx, [[UIColor greenColor] CGColor]);
            CGContextFillRect(ctx, fill);
        }

        if (st.distOn) {
            NSString *s = [NSString stringWithFormat:@"%.0fm", e.distance];
            NSDictionary *attrs = @{ NSFontAttributeName: [UIFont boldSystemFontOfSize:11],
                                     NSForegroundColorAttributeName: color };
            [s drawAtPoint:CGPointMake(CGRectGetMinX(box), CGRectGetMaxY(box) + 2)
            withAttributes:attrs];
        }
    }

    if (st.aimOn && [core hasAimTarget]) {
        DFVec2 t = [core aimTargetScreen];
        CGSize sz = self.bounds.size;
        CGContextSetStrokeColorWithColor(ctx, [[UIColor yellowColor] CGColor]);
        CGContextSetLineWidth(ctx, 1.0);
        CGContextMoveToPoint(ctx, sz.width / 2, sz.height / 2);
        CGContextAddLineToPoint(ctx, t.x, t.y);
        CGContextStrokePath(ctx);
        CGContextStrokeEllipseInRect(ctx, CGRectMake(t.x - 6, t.y - 6, 12, 12));
    }
}

@end

// ==================== 覆盖窗口 ====================
@interface DFOverlayWindow : UIWindow
@end

@implementation DFOverlayWindow
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *v = [super hitTest:point withEvent:event];
    if ([v isKindOfClass:[UIControl class]]) return v;
    return nil;   // 其余穿透到下面的 App
}
@end

@interface DFOverlay : NSObject
@property (nonatomic, strong) DFOverlayWindow *win;
@property (nonatomic, strong) DFESPView *esp;
@property (nonatomic, strong) CADisplayLink *link;
+ (instancetype)shared;
- (void)show;
@end

@implementation DFOverlay

+ (instancetype)shared {
    static DFOverlay *s;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ s = [[DFOverlay alloc] init]; });
    return s;
}

- (void)show {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (self.win) return;
        DFLog("ESP 覆盖层: %@", DFSceneInfo());

        CGRect b = [UIScreen mainScreen].bounds;

        DFOverlayWindow *w = [[DFOverlayWindow alloc] initWithFrame:b];
        w.windowLevel = UIWindowLevelAlert + 100;
        w.backgroundColor = [UIColor clearColor];
        w.rootViewController = [[UIViewController alloc] init];
        w.rootViewController.view.backgroundColor = [UIColor clearColor];

        DFESPView *v = [[DFESPView alloc] initWithFrame:b];
        [w.rootViewController.view addSubview:v];

        // 关键：挂到 scene
        DFAttachWindow(w);
        w.hidden = NO;
        [w makeKeyAndVisible];

        self.win = w;
        self.esp = v;

        // 兜底：如果窗口没挂上 scene，直接塞进 App 自己的窗口
        if (!w.windowScene) {
            UIView *host = DFHostView();
            if (host) {
                v.frame = host.bounds;
                v.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
                [host addSubview:v];
                DFLog("ESP 使用兜底容器（App 根视图）");
            }
        }

        CADisplayLink *l = [CADisplayLink displayLinkWithTarget:self selector:@selector(tick)];
        [l addToRunLoop:[NSRunLoop mainRunLoop] forMode:NSRunLoopCommonModes];
        self.link = l;

        DFLog("ESP 覆盖层已创建 (windowScene=%@)", w.windowScene ? @"有" : @"无");
    });
}

- (void)tick {
    [self.esp setNeedsDisplay];
}

@end

void DFOverlayShow(void) { [[DFOverlay shared] show]; }
