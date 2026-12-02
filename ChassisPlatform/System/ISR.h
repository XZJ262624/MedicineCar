#ifndef ISR_H
#define ISR_H

#include <stdint.h>

#define KEY_REQUEST_TOGGLE    (1U << 0)
#define KEY_REQUEST_STOP      (1U << 1)

void ISR_Init(void);
uint8_t ISR_TakeKeyEvents(void);

#endif
