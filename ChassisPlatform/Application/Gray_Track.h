#ifndef __GRAY_TRACK_H__
#define __GRAY_TRACK_H__

#include <stdbool.h>
#include <stdint.h>

#include "ti_msp_dl_config.h"

#define LQ_GRAY_CHANNEL_COUNT       (16U)
#define LQ_GRAY_TRACK_PERIOD_MS     (10U)

/* 灰度板看到的线形，左右以车头为准。 */
typedef enum {
    GRAY_ELEMENT_NONE = 0,
    GRAY_ELEMENT_LEFT_CORNER,
    GRAY_ELEMENT_RIGHT_CORNER,
    GRAY_ELEMENT_JUNCTION
} Gray_TrackElement_t;

/* 本帧 D1～D8、D9～D16 命中路数，以及按该帧判出的线形。 */
extern volatile uint8_t g_lq_gray_left_hits;
extern volatile uint8_t g_lq_gray_right_hits;
extern volatile Gray_TrackElement_t g_lq_gray_element;
/* 主循环在 Gray_Track_Update() 后比较累计数；变化时读取最近确认的元素。 */
extern volatile uint32_t g_lq_gray_element_count;
extern volatile Gray_TrackElement_t g_lq_gray_last_element;

/* ADC原始值，范围0～4095 */
extern volatile uint16_t
    g_lq_gray_adc[LQ_GRAY_CHANNEL_COUNT];

/*
 * 归一化黑线强度：
 * 白底 = 0
 * 黑线 = 1000
 */
extern volatile uint16_t
    g_lq_gray_strength[LQ_GRAY_CHANNEL_COUNT];

/*
 * 加权计算后的黑线位置：
 * 负数 = 黑线在左侧
 * 0    = 黑线在中央
 * 正数 = 黑线在右侧
 */
extern volatile int32_t
    g_lq_gray_position;

/*
 * 巡线PID转向输出：
 * 正数 = 左转
 * 负数 = 右转
 */
extern volatile int32_t
    g_lq_gray_steering;

/* 16路归一化强度总和 */
extern volatile uint32_t
    g_lq_gray_strength_sum;

/* 黑白标定数据是否有效 */
extern volatile bool
    g_lq_gray_calibration_valid;

/* 当前是否检测到黑线 */
extern volatile bool
    g_lq_gray_line_detected;

/* 终点状态：D6～D11至少4路强度>=700；不自动停车 */
extern volatile bool
    g_lq_gray_end_marker_detected;

void Gray_Track_Init(void);

/* 启停时复位巡线控制 */
void Gray_Track_ResetControl(void);

/*
 * main中可以连续调用。
 * 内部每10ms才进行一次ADC扫描和巡线PID计算。
 */
void Gray_Track_Update(void);
/* 主循环启停接口：同步巡线和电机，状态变化时短响；无效标定拒绝启动。 */
void Gray_Track_SetEnabled(bool enabled);
bool Gray_Track_IsReady(void);
bool Gray_Track_SetBaseSpeed(int32_t count_per_10ms);
int32_t Gray_Track_GetBaseSpeed(void);

#endif
