#import "SkydiveAudio.h"
#include <stdbool.h>
#include <stdint.h>

// Fixed app choices only, served by the current paired screenshot loop.
uint64_t skydive_launch_begin(uint32_t target);
int32_t skydive_launch_poll(uint64_t request, bool clear);
bool skydive_launch_available(void);
int32_t skydive_launch_ms(uint64_t request, bool service);
char *wg28Parse(const char *);
int wg28Start(const char *);
int wg28UDP(const char *, int, const char *);
void wg28Reset(void);
char *wg28Stats(void);
void wg28StopMedia(void);
