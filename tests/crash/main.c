// An app that ends badly on demand, for tests/smoke.sh: CROSS writes to address 0, CIRCLE calls it,
// SQUARE exits with code 3.
#include <orbis/Pad.h>
#include <orbis/UserService.h>
#include <orbis/libkernel.h>
#include <stdio.h>
#include <stdlib.h>

int main(void) {
    volatile uintptr_t address = 0;
    int user = -1;
    sceUserServiceInitialize(NULL);
    sceUserServiceGetInitialUser(&user);
    scePadInit();
    int pad = scePadOpen(user, ORBIS_PAD_PORT_TYPE_STANDARD, 0, NULL);
    while (1) {
        OrbisPadData data;
        scePadReadState(pad, &data);
        if (data.buttons & (ORBIS_PAD_BUTTON_CROSS | ORBIS_PAD_BUTTON_CIRCLE | ORBIS_PAD_BUTTON_SQUARE)) {
            printf("last words of the app\n");
        }
        if (data.buttons & ORBIS_PAD_BUTTON_CROSS) *(volatile int*)address = 1;
        if (data.buttons & ORBIS_PAD_BUTTON_CIRCLE) ((void (*)(void))address)();
        if (data.buttons & ORBIS_PAD_BUTTON_SQUARE) exit(3);
        sceKernelUsleep(16 * 1000);
    }
}
