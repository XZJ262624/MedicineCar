#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include "Gray_Track.h"
#include "Motor.h"
#include "Encoder.h"
#include "PWM.h"
#include "Buzzer.h"
#include "Board_Config.h"
#include "Clock.h"
#include "ISR.h"
#include "Timer.h"
#include "Gyro.h"
#include "Wireless_UART.h"
#include "UART.h"
#include "ips200.h"

#define DISPLAY_PERIOD_MS   (100U)
#define TELEMETRY_PERIOD_MS (50U)

#define DISPLAY_ROWS       (9U)
#define DISPLAY_COLUMNS    (26U)
#define DISPLAY_SCALE      (2U)

static uint32_t s_last_display_ms;
static uint32_t s_last_telemetry_ms;
static char s_display_cache[DISPLAY_ROWS][DISPLAY_COLUMNS];
static char s_display_pending[DISPLAY_ROWS][DISPLAY_COLUMNS];
static uint16_t s_display_cursor;
static char s_tx_buffer[24];
static uint32_t s_tx_length;
static uint32_t s_tx_index;

static void Display_Row(uint8_t row, const char *text)
{
    uint8_t column;
    size_t length = strlen(text);
    for (column = 0U; column < DISPLAY_COLUMNS; column++) {
        s_display_pending[row][column] = column < length ? text[column] : ' ';
    }
}

/* At most one changed character per loop, so a full refresh cannot hold up tracking. */
static void Display_FlushNext(void)
{
    uint16_t checked;
    for (checked = 0U; checked < DISPLAY_ROWS * DISPLAY_COLUMNS; checked++) {
        uint8_t row = (uint8_t)(s_display_cursor / DISPLAY_COLUMNS);
        uint8_t column = (uint8_t)(s_display_cursor % DISPLAY_COLUMNS);
        char value = s_display_pending[row][column];
        s_display_cursor = (uint16_t)((s_display_cursor + 1U) % (DISPLAY_ROWS * DISPLAY_COLUMNS));
        if (value != s_display_cache[row][column]) {
            IPS200_DrawChar((uint16_t)(column * 12U), (uint16_t)(28U + row * 24U),
                value, IPS200_COLOR_GREEN, IPS200_COLOR_BLACK, DISPLAY_SCALE);
            s_display_cache[row][column] = value;
            return;
        }
    }
}

static void Display_Status(uint32_t now)
{
    static const char *const element_names[] = {
        [GRAY_ELEMENT_NONE] = "NONE",
        [GRAY_ELEMENT_LEFT_CORNER] = "LEFT",
        [GRAY_ELEMENT_RIGHT_CORNER] = "RIGHT",
        [GRAY_ELEMENT_JUNCTION] = "JUNCTION"
    };
    EncoderSample_t sample;
    int32_t left_target, right_target;
    char text[DISPLAY_COLUMNS + 1U];
    int32_t yaw_hundredths;
    uint32_t yaw_magnitude;
    Encoder_GetLatestSample(&sample);
    MotorControl_GetTargets(&left_target, &right_target);
    (void)snprintf(text, sizeof(text), "TIME %02lu:%02lu:%02lu.%03lu",
        (unsigned long)((now / 3600000U) % 100U),
        (unsigned long)((now / 60000U) % 60U),
        (unsigned long)((now / 1000U) % 60U), (unsigned long)(now % 1000U));
    Display_Row(0U, text);
    Display_Row(1U, MotorControl_IsEnabled() ? "STATE RUNNING" : "STATE STOPPED");
    (void)snprintf(text, sizeof(text), "TARGET L%5ld R%5ld",
        (long)left_target, (long)right_target);
    Display_Row(2U, text);
    (void)snprintf(text, sizeof(text), "ACTUAL L%5ld R%5ld",
        (long)sample.left_count, (long)sample.right_count);
    Display_Row(3U, text);
    (void)snprintf(text, sizeof(text), "LINE POS %ld", (long)g_lq_gray_position);
    Display_Row(4U, text);
    yaw_hundredths = (int32_t)(Gyro_GetYaw() * 100.0f);
    yaw_magnitude = (uint32_t)(yaw_hundredths < 0 ? -yaw_hundredths : yaw_hundredths);
    (void)snprintf(text, sizeof(text), "YAW %s%lu.%02lu DEG",
        yaw_hundredths < 0 ? "-" : "", (unsigned long)(yaw_magnitude / 100U),
        (unsigned long)(yaw_magnitude % 100U));
    Display_Row(5U, text);
    (void)snprintf(text, sizeof(text), "LINE %u END %u  L%u R%u",
        (unsigned)g_lq_gray_line_detected, (unsigned)g_lq_gray_end_marker_detected,
        (unsigned)g_lq_gray_left_hits, (unsigned)g_lq_gray_right_hits);
    Display_Row(6U, text);
    (void)snprintf(text, sizeof(text), "CAL %s BASE %ld",
        g_lq_gray_calibration_valid ? "OK" : "INVALID", (long)Gray_Track_GetBaseSpeed());
    Display_Row(7U, text);
    (void)snprintf(text, sizeof(text), "LAST %s N%lu",
        element_names[g_lq_gray_last_element], (unsigned long)g_lq_gray_element_count);
    Display_Row(8U, text);
}

static void Telemetry_Update(uint32_t now)
{
    if (s_tx_index == s_tx_length &&
        (uint32_t)(now - s_last_telemetry_ms) >= TELEMETRY_PERIOD_MS) {
        int length;
        length = snprintf(s_tx_buffer, sizeof(s_tx_buffer), "%ld\r\n", (long)g_lq_gray_position);
        s_tx_index = 0U;
        s_tx_length = length > 0 && (uint32_t)length < sizeof(s_tx_buffer) ? (uint32_t)length : 0U;
        s_last_telemetry_ms = now;
    }
    if (s_tx_index < s_tx_length) {
        uint32_t remaining = wireless_uart_try_send_buffer(
            (const uint8_t *)&s_tx_buffer[s_tx_index], s_tx_length - s_tx_index);
        s_tx_index = s_tx_length - remaining;
    }
}

int main(void)
{
    bool ready;
    uint16_t character;

    __disable_irq();
    SYSCFG_DL_init();
    Buzzer_Init();
    Encoder_Init();
    MotorControl_Init();
    PWM_Init();
    MotorControl_SetEnabled(false);
    MotorControl_SetStartRampEnabled(true);
    Gray_Track_Init();
    SysTick_Init();

    ready = Gyro_Init();
    ready = (wireless_uart_init() == 0U) && ready;
    ready = UART_AttachConfigured(BSP_USER_UART_PORT) && ready;

    IPS200_Init();
    IPS200_Fill(IPS200_COLOR_BLACK);
    IPS200_DrawString(0U, 0U, "LINE TRACKING", IPS200_COLOR_CYAN,
        IPS200_COLOR_BLACK, DISPLAY_SCALE);

    memset(s_display_cache, 0, sizeof(s_display_cache));
    memset(s_display_pending, ' ', sizeof(s_display_pending));
    
    s_display_cursor = 0U;
    s_last_display_ms = 0U;
    s_last_telemetry_ms = 0U;
    s_tx_length = 0U;
    s_tx_index = 0U;

    ISR_Init();
    Timer_Init();
    __enable_irq();

    Display_Status(Clock_GetMs());
    if (!ready) {
        Gray_Track_SetEnabled(false);
        Display_Row(1U, "STATE INIT ERROR");
    }
    for (character = 0U; character < DISPLAY_ROWS * DISPLAY_COLUMNS; character++) {
        Display_FlushNext();
    }
    if (!ready) {
        while (1) { }
    }

    while (1) {
        uint8_t keys = ISR_TakeKeyEvents();
        uint32_t now;

        /* Stop wins if both events were captured in the same interval. */
        if ((keys & KEY_REQUEST_STOP) != 0U) {
            Gray_Track_SetEnabled(false);
        } else if ((keys & KEY_REQUEST_TOGGLE) != 0U) {
            Gray_Track_SetEnabled(!MotorControl_IsEnabled());
        }

        /* Sensing and end-marker detection continue even while stopped. */
        Gray_Track_Update();
        now = Clock_GetMs();
        Telemetry_Update(now);
        if ((uint32_t)(now - s_last_display_ms) >= DISPLAY_PERIOD_MS) {
            s_last_display_ms = now;
            Display_Status(now);
        }
        Display_FlushNext();
    }
}
