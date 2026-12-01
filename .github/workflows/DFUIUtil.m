//
// DFUIUtil.m — 见 DFUIUtil.h
//
#import "DFUIUtil.h"
#include "DFLog.h"

UIWindowScene *DFActiveScene(void) {
    UIWindowScene *fallback = nil;
    NSSet<UIScene *> *scenes = UIApplication.sharedApplication.connectedScenes;
    for (UIScene *s in scenes) {
        if (![s isKindOfClass:[UIWindowScene class]]) continue;
        UIWindowScene *ws = (UIWindowScene *)s;
        if (ws.activationState == UISceneActivationStateForegroundActive) return ws;
        if (!fallback) fallback = ws;
    }
    if (fallback) return fallback;

    // 极早期（scene 还没连上）时，尝试从已有窗口反推
    for (UIWindow *w in UIApplication.sharedApplication.windows) {
        if (w.windowScene) return w.windowScene;
    }
    return nil;
}

void DFAttachWindow(UIWindow *w) {
    if (!w) return;
    UIWindowScene *sc = DFActiveScene();
    if (sc) {
        w.windowScene = sc;
        DFLog("窗口已挂到 scene: %@", NSStringFromClass([sc class]));
    } else {
        DFLog("⚠️ 没有可用的 windowScene");
    }
}

UIView *DFHostView(void) {
    // 优先 keyWindow 的根视图
    for (UIWindow *w in UIApplication.sharedApplication.windows) {
        if (w.isKeyWindow && w.rootViewController && w.rootViewController.view) {
            return w.rootViewController.view;
        }
    }
    for (UIWindow *w in UIApplication.sharedApplication.windows) {
        if (w.rootViewController && w.rootViewController.view) {
            return w.rootViewController.view;
        }
    }
    return nil;
}

NSString *DFSceneInfo(void) {
    NSMutableString *s = [NSMutableString string];
    [s appendFormat:@"scenes=%lu windows=%lu",
     (unsigned long)UIApplication.sharedApplication.connectedScenes.count,
     (unsigned long)UIApplication.sharedApplication.windows.count];
    for (UIScene *sc in UIApplication.sharedApplication.connectedScenes) {
        [s appendFormat:@" [%@ state=%ld]", NSStringFromClass([sc class]),
         (long)sc.activationState];
    }
    return s;
}
