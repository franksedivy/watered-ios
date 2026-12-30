#ifndef WAVE_BRIDGE_H
#define WAVE_BRIDGE_H
#include <stdbool.h>
typedef struct { float x, y; } WavePoint;
#ifdef __cplusplus
extern "C" {
#endif
typedef struct WaveWorld WaveWorld;
WaveWorld *WaveCreate(void);
WaveWorld *ScreenCreate(float aspect, float radiusFraction, float pressure, float particleRadius);
WaveWorld *ScreenCreateFilled(float aspect, float radiusFraction, float fill);
typedef struct { float x, y, width, height, radius; } ScreenObstacle;
void ScreenSetObstacles(WaveWorld *world, ScreenObstacle card, ScreenObstacle button);
void ScreenSetGravityScale(WaveWorld *world, float scale);
WaveWorld *GlassCreate(void);
void ScreenSetGravity(WaveWorld *world, float x, float y);
void ScreenSetMaterial(WaveWorld *world, float damping, bool tensile, bool viscous);
void ScreenSetDensity(WaveWorld *world, float density);
void GlassSetParticleIterations(WaveWorld *world, int count);
void GlassSetTilt(WaveWorld *world, float degrees);
int GlassRunChecks(void);
void WaveDestroy(WaveWorld *world);
void WaveStep(WaveWorld *world);
// Row zero is the bottom of the display. Returns the particle radius in clip units.
float ScreenDensityField(WaveWorld *world, float *field, unsigned char *pixels, int width, int height);
int WaveCopyLines(WaveWorld *world, WavePoint *vertices, int capacity);
int WaveRunChecks(void);
#ifdef __cplusplus
}
#endif
#endif
