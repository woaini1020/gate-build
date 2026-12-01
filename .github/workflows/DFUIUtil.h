//
// DFUIUtil.h — 界面挂载工具（解决 iOS 13+ windowScene 问题）
//
// 背景：iOS 13 起 App 采用 scene 架构后，UIWindow 必须挂到某个
//       UIWindowScene 上才会显示；单纯 makeKeyAndVisible 无效。
//
// 本工具提供：
//   DFActiveScene()   取当前活跃的 UIWindowScene
//   DFAttachWindow(w) 把窗口挂到 scene（可用时）
//   DFHostView()      兜底容器：App 自己 keyWindow 的根视图
//
#ifndef DF_UIUTIL_H
#define DF_UIUTIL_H

#import <UIKit/UIKit.h>

UIWindowScene *DFActiveScene(void);
void           DFAttachWindow(UIWindow *w);
UIView        *DFHostView(void);
NSString      *DFSceneInfo(void);

#endif
