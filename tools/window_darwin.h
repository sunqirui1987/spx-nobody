#ifndef SPX_WINDOW_DARWIN_H
#define SPX_WINDOW_DARWIN_H

#include <stdint.h>

typedef struct {
    double x, y, width, height, scale, wheel;
    double age, temperature;
    int ageChanged, temperatureChanged, tool, home, buttons, visible, raining;
    uint32_t keys;
} PortraitInput;

void *openPortraitWindow(double age, double temperature);
void runPortraitWindow(void);
void closePortraitWindow(void);
PortraitInput readPortraitInput(void);
void updatePortraitControls(double age, double temperature, int tool, int hidden);
void showPortraitError(const char *message);

#endif
