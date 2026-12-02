#define MotorControl_IsEnabled() (sim_motor_on)
#define MotorControl_SetEnabled(x) (sim_motor_on = (x))
#define MotorControl_SetStartRampEnabled(x) ((void)0)
#define MotorControl_SetLeftRightTarget(l,r) (sim_left_command=(l), sim_right_command=(r))