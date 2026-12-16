#ifndef FRAMEFLOW_THUMBNAIL_H
#define FRAMEFLOW_THUMBNAIL_H

#include <stdbool.h>
#include <stdint.h>

typedef struct FFThumbnailCancel FFThumbnailCancel;

typedef struct {
    int width;
    int height;
    int stride;
    uint8_t *pixels;
    double duration;
} FFThumbnail;

FFThumbnailCancel *ffthumbnail_cancel_create(void);
bool ffthumbnail_cancelled(FFThumbnailCancel *cancel);
void ffthumbnail_cancel_request(FFThumbnailCancel *cancel);
void ffthumbnail_cancel_free(FFThumbnailCancel *cancel);
int ffthumbnail_read(const char *path, double seconds, int max_width, int max_height,
                     FFThumbnailCancel *cancel, FFThumbnail *output);
void ffthumbnail_free(FFThumbnail *output);

#endif
