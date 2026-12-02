#include "Board_Config.h"
#include "Timer.h"

void Timer_Init(void)
{
    DL_TimerG_startCounter(BSP_KEY_TIMER_INST);
    DL_TimerG_startCounter(BSP_SPEED_TIMER_INST);
}