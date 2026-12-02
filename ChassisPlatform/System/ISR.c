#include "Board_Config.h"
#include "ISR.h"
#include "Clock.h"
#include "Key.h"
#include "Motor.h"
#include "UART.h"
#include "Buzzer.h"

static volatile uint8_t s_pending_keys;

uint8_t ISR_TakeKeyEvents(void)
{
    uint32_t primask = __get_PRIMASK();
    uint8_t events;
    __disable_irq();
    events = s_pending_keys;
    s_pending_keys = 0U;
    if ((primask & 1U) == 0U) { __enable_irq(); }
    return events;
}

void BSP_UART1_HANDLER(void) { UART_IRQHandler(BSP_WIRELESS_UART_PORT); }
void BSP_UART7_HANDLER(void) { UART_IRQHandler(BSP_GYRO_UART_PORT); }
/* RX remains disabled until an upper layer registers/enables a callback. */
void BSP_UART4_HANDLER(void) { UART_IRQHandler(BSP_USER_UART_PORT); }

void ISR_Init(void)
{
    s_pending_keys = 0U;
    NVIC_ClearPendingIRQ(BSP_SPEED_TIMER_IRQN);
    NVIC_ClearPendingIRQ(BSP_KEY_TIMER_IRQN);
    NVIC_EnableIRQ(BSP_SPEED_TIMER_IRQN);
    NVIC_EnableIRQ(BSP_KEY_TIMER_IRQN);
}

void SysTick_Handler(void)
{
    Clock_Tick1ms();
    Buzzer_Update1ms();
}

void BSP_SPEED_TIMER_HANDLER(void)
{
    if (DL_TimerG_getPendingInterrupt(BSP_SPEED_TIMER_INST) == DL_TIMER_IIDX_ZERO) {
        MotorControl_Update10ms();
    }
}

void BSP_KEY_TIMER_HANDLER(void)
{
    KeyEvent_t event;
    if (DL_TimerG_getPendingInterrupt(BSP_KEY_TIMER_INST) != DL_TIMER_IIDX_ZERO) { return; }
    event = Key_Update20ms();
    if (event == KEY_EVENT_SW2_PRESS) { s_pending_keys ^= KEY_REQUEST_TOGGLE; }
    else if (event == KEY_EVENT_SW3_PRESS) { s_pending_keys |= KEY_REQUEST_STOP; }
    /* SW4/SW5 remain reserved, with no application action or sound. */
}