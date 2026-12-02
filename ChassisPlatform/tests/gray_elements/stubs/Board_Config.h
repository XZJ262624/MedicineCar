#define BSP_LQ_GRAY_MUX_PORT 0
#define BSP_LQ_GRAY_S0_PIN 1U
#define BSP_LQ_GRAY_S1_PIN 2U
#define BSP_LQ_GRAY_S2_PIN 4U
#define BSP_LQ_GRAY_S3_PIN 8U
#define BSP_LQ_GRAY_ADC_INST 0
#define BSP_LQ_GRAY_ADC_MEM 0
#define BSP_LQ_GRAY_ADC_RESULT_INTERRUPT 1U
#define DL_GPIO_clearPins(port, mask) (sim_channel &= ~(mask))
#define DL_GPIO_setPins(port, mask) (sim_channel |= (mask))
#define DL_ADC12_clearInterruptStatus(inst, what) ((void)0)
#define DL_ADC12_enableConversions(inst) ((void)0)
#define DL_ADC12_startConversion(inst) ((void)0)
#define DL_ADC12_getRawInterruptStatus(inst, what) (what)
#define DL_ADC12_getMemResult(inst, mem) (sim_adc[sim_channel])