#include <stdbool.h>
#include <stdint.h>

static unsigned sim_channel;
static unsigned sim_clock;
static uint16_t sim_adc[16];
static bool sim_motor_on;
static int sim_left_command;
static int sim_right_command;

/* MSVC expects this symbol for floating-point code in a DLL linked without the CRT. */
int _fltused;

/* Compile the real update path, including its static calibration and detector. */
#include "../../Hardware/PID.c"
#include "../../Application/Gray_Track.c"

#define EXPORT __declspec(dllexport)

EXPORT void sim_reset(void)
{
    sim_clock = 0;
    sim_motor_on = false;
    sim_left_command = sim_right_command = 0;
    for (unsigned channel = 0; channel < 16; channel++) {
        sim_adc[channel] = s_lq_gray_white_adc[channel];
    }
    Gray_Track_Init();
}

EXPORT void sim_tick(const uint16_t *strength, unsigned ms)
{
    for (unsigned channel = 0; channel < 16; channel++) {
        /* Round up so integer normalization reproduces the requested strength. */
        unsigned white = s_lq_gray_white_adc[channel];
        unsigned black = s_lq_gray_black_adc[channel];
        sim_adc[channel] = (uint16_t)(white + (strength[channel] * (black - white) + 999U) / 1000U);
    }
    sim_clock += ms;
    Gray_Track_Update();
}

EXPORT int sim_strength(int i) { return g_lq_gray_strength[i]; }
EXPORT void sim_enable(int on) { Gray_Track_SetEnabled(on != 0); }
EXPORT int sim_end(void) { return g_lq_gray_end_marker_detected; }
EXPORT int sim_line(void) { return g_lq_gray_line_detected; }
EXPORT int sim_running(void) { return sim_motor_on; }
EXPORT int sim_left_target(void) { return sim_left_command; }
EXPORT int sim_right_target(void) { return sim_right_command; }
EXPORT int sim_current(void) { return g_lq_gray_element; }
EXPORT int sim_last(void) { return g_lq_gray_last_element; }
EXPORT unsigned sim_count(void) { return g_lq_gray_element_count; }
EXPORT int sim_left(void) { return g_lq_gray_left_hits; }
EXPORT int sim_right(void) { return g_lq_gray_right_hits; }

EXPORT int sim_enum(int i)
{
    static const int elements[] = {
        GRAY_ELEMENT_NONE, GRAY_ELEMENT_LEFT_CORNER, GRAY_ELEMENT_RIGHT_CORNER, GRAY_ELEMENT_JUNCTION
    };
    return elements[i];
}

/* Normalization validates fixed calibration tables. Inject this failure after normalization. */
EXPORT void sim_invalid(void)
{
    g_lq_gray_calibration_valid = false;
    LQ_Gray_UpdateElement();
}
