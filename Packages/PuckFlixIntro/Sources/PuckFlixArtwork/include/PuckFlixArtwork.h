#ifndef PUCKFLIX_ARTWORK_H
#define PUCKFLIX_ARTWORK_H
#include <CoreGraphics/CoreGraphics.h>

/// Draw in a canvas with its origin at the upper left. Elapsed time is in seconds.
void PFDrawIntro(CGContextRef _Nonnull context, double width, double height, double seconds, int background);
double PFIntroDuration(void);
#endif
