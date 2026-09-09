#include <stdint.h>
volatile uint32_t* const RPT = (volatile uint32_t*)0x00000200u;

int main(void)
{
    RPT[8] = 0xB0B0B0B0u;                 /* 程序开跑标记 */
    RPT[0] = 0xA0;
    RPT[1] = *(volatile uint32_t*)0x40600008u;   /* uartlite STATUS，期望 0x04 */
    RPT[0] = 0xA1;
    RPT[2] = *(volatile uint32_t*)0x44A00010u;   /* CFG default，期望 DEAD0004 */
    RPT[0] = 0xA2;
    *(volatile uint32_t*)0x44A0003Cu = 0x5A5u;   /* CFG rom_addr 写 */
    RPT[0] = 0xA3;
    RPT[3] = *(volatile uint32_t*)0x44A0003Cu;   /* 读回，期望 0x5A5 */
    RPT[0] = 0xA4;
    *(volatile uint32_t*)0x40600004u = 0x55u;    /* TX FIFO 'U' x3 */
    *(volatile uint32_t*)0x40600004u = 0x55u;
    *(volatile uint32_t*)0x40600004u = 0x55u;
    RPT[0] = 0xA5;
    RPT[8] = 0xD0D0D0D0u;                 /* 全完成标记 */
    for (;;) {}
    return 0;
}
