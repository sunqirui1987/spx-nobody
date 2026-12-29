#ifndef SPX_WINDOW_DARWIN_H
#define SPX_WINDOW_DARWIN_H
#include <stdint.h>
typedef struct {
    double x, y, width, height, scale, wheel;
    int buttons, visible;
    uint32_t keys;
} PortraitInput;
void *openPortraitWindow(void);
void runPortraitWindow(void);
void closePortraitWindow(void);
PortraitInput readPortraitInput(void);
void showPortraitError(const char *message);
void playEnvironment(const void *data, int size);
void exportProfile(const char *json);
void profileError(const char *message);
#endif
