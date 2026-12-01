//
// DFConfig.h — 全局配置（编译期开关 + 可调参数）
//
#ifndef DF_CONFIG_H
#define DF_CONFIG_H

// ---------------- 功能开关 ----------------
#define DF_ENABLE_ESP        1   // 透视绘制
#define DF_ENABLE_AIM        1   // 自瞄
#define DF_ENABLE_KERNEL     1   // 内核读写（kfd）
#define DF_ENABLE_AUTOSCAN   1   // 自动扫描相机/实体
#define DF_ENABLE_LOG        1   // 写日志文件

// ---------------- 目标游戏 ----------------
#define DF_GAME_NAME_MATCH   "dfm"                     // 进程名匹配
#define DF_GAME_BUNDLE       "com.tencent.tmgp.dfm"    // Bundle ID

// ---------------- ESP 参数 ----------------
#define DF_ESP_BOX_BASE_PX   140.0f   // 参考距离下的框高（像素）
#define DF_ESP_BOX_REF_M     20.0f    // 参考距离（米）
#define DF_ESP_MAX_DIST_M    400.0f   // 超过则不画
#define DF_ESP_SHOW_SKELETON 1
#define DF_ESP_SHOW_HEALTH   1
#define DF_ESP_SHOW_DIST     1

// ---------------- 自瞄参数 ----------------
#define DF_AIM_SMOOTH_ALPHA  0.14f    // 平滑系数（越大越快）
#define DF_AIM_MAX_STEP_PX   13.0f    // 单帧最大像素位移
#define DF_AIM_FOV_DEG       22.0f    // 触发自瞄的角度范围
#define DF_AIM_MAX_DIST_M    300.0f
#define DF_AIM_TEAM_CHECK    1        // 忽略队友

// ---------------- 扫描参数 ----------------
#define DF_SCAN_RANGE_MB     256      // 每轮扫描上限（MB）
#define DF_SCAN_RETRY_SEC    3.0      // 扫描失败重试间隔

// ---------------- 循环 ----------------
#define DF_FRAME_HZ          60       // 渲染循环频率
#define DF_DATA_HZ           20       // 数据刷新频率

// ---------------- 菜单 ----------------
#define DF_MENU_ORB_SIZE     52.0f
#define DF_MENU_PANEL_W      300.0f

#endif // DF_CONFIG_H
