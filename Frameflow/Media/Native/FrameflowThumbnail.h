#ifndef FRAMEFLOW_THUMBNAIL_H
#define FRAMEFLOW_THUMBNAIL_H

#include <stdbool.h>
#include <stdint.h>

typedef struct FFThumbnailCancel FFThumbnailCancel;
typedef struct FFThumbnailReader FFThumbnailReader;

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
FFThumbnailReader *ffthumbnail_reader_open(const char *path, int max_width, FFThumbnailCancel *cancel,
                                           int timeout_ms, double *duration);
int ffthumbnail_reader_read(FFThumbnailReader *reader, double seconds, int max_width, int max_height,
                            FFThumbnailCancel *cancel, int timeout_ms, FFThumbnail *output);
void ffthumbnail_reader_free(FFThumbnailReader *reader);

int ffthumbnail_read(const char *path, double seconds, int max_width, int max_height,
                     FFThumbnailCancel *cancel, FFThumbnail *output);
void ffthumbnail_free(FFThumbnail *output);

#endif
