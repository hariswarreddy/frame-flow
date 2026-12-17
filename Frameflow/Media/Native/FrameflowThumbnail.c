#include "FrameflowThumbnail.h"
#include <libavformat/avformat.h>
#include <libavcodec/avcodec.h>
#include <libavutil/display.h>
#include <libavutil/mem.h>
#include <libavutil/time.h>
#include <libswscale/swscale.h>
#include <math.h>
#include <stdatomic.h>
#include <stdlib.h>
#include <string.h>

struct FFThumbnailCancel {
    atomic_bool cancelled;
    int64_t deadline;
};

FFThumbnailCancel *ffthumbnail_cancel_create(void)
{
    FFThumbnailCancel *cancel = malloc(sizeof(*cancel));
    if (cancel) {
        atomic_init(&cancel->cancelled, false);
        cancel->deadline = 0;
    }
    return cancel;
}

bool ffthumbnail_cancelled(FFThumbnailCancel *cancel)
{
    return atomic_load_explicit(&cancel->cancelled, memory_order_relaxed);
}

void ffthumbnail_cancel_request(FFThumbnailCancel *cancel)
{
    atomic_store_explicit(&cancel->cancelled, true, memory_order_relaxed);
}

void ffthumbnail_cancel_free(FFThumbnailCancel *cancel) { free(cancel); }

struct FFThumbnailReader {
    AVFormatContext *format;
    AVCodecContext *decode;
    AVPacket *packet;
    AVFrame *frame;
    AVFrame *fallback;
    FFThumbnailCancel *cancel;
    int index;
    double duration;
    bool used;
};

static int interrupted(void *opaque)
{
    FFThumbnailReader *reader = opaque;
    FFThumbnailCancel *cancel = reader->cancel;
    return cancel && (ffthumbnail_cancelled(cancel) || av_gettime_relative() >= cancel->deadline);
}

static int convert_frame(AVFrame *frame, AVStream *stream, int max_width, int max_height,
                         FFThumbnail *output)
{
    AVRational sar = frame->sample_aspect_ratio.num > 0 ? frame->sample_aspect_ratio
        : stream->sample_aspect_ratio;
    double aspect = (double)frame->width / frame->height;
    if (sar.num > 0 && sar.den > 0)
        aspect *= av_q2d(sar);
    if (!isfinite(aspect) || aspect <= 0)
        return AVERROR_INVALIDDATA;

    const AVPacketSideData *rotation = av_packet_side_data_get(stream->codecpar->coded_side_data,
        stream->codecpar->nb_coded_side_data, AV_PKT_DATA_DISPLAYMATRIX);
    double angle = rotation && rotation->size >= 9 * sizeof(int32_t)
        ? av_display_rotation_get((const int32_t *)rotation->data) : 0;
    int quarter_turns = isfinite(angle) ? ((int)lround(angle / 90.0) % 4 + 4) % 4 : 0;
    if (quarter_turns % 2) {
        int limit = max_width;
        max_width = max_height;
        max_height = limit;
    }

    int height = (int)fmax(1, floor(fmin(fmin(max_height, frame->height), max_width / aspect)));
    int width = (int)fmax(1, fmin(max_width, round(height * aspect)));
    int stride = (width * 4 + 31) & ~31;
    uint8_t *pixels = av_malloc((size_t)stride * height + AV_INPUT_BUFFER_PADDING_SIZE);
    if (!pixels)
        return AVERROR(ENOMEM);

    struct SwsContext *scale = sws_getContext(frame->width, frame->height, frame->format,
        width, height, AV_PIX_FMT_RGBA, SWS_BICUBIC, NULL, NULL, NULL);
    if (!scale) {
        av_free(pixels);
        return AVERROR_INVALIDDATA;
    }
    uint8_t *planes[] = { pixels, NULL, NULL, NULL };
    int strides[] = { stride, 0, 0, 0 };
    int result = sws_scale(scale, (const uint8_t *const *)frame->data, frame->linesize,
        0, frame->height, planes, strides);
    sws_freeContext(scale);
    if (result <= 0) {
        av_free(pixels);
        return AVERROR_INVALIDDATA;
    }

    if (quarter_turns) {
        int rotated_width = quarter_turns % 2 ? height : width;
        int rotated_height = quarter_turns % 2 ? width : height;
        int rotated_stride = rotated_width * 4;
        uint8_t *rotated = av_malloc((size_t)rotated_stride * rotated_height);
        if (!rotated) {
            av_free(pixels);
            return AVERROR(ENOMEM);
        }
        for (int y = 0; y < height; y++) {
            for (int x = 0; x < width; x++) {
                int dx = quarter_turns == 1 ? y : quarter_turns == 2 ? width - 1 - x : height - 1 - y;
                int dy = quarter_turns == 1 ? width - 1 - x : quarter_turns == 2 ? height - 1 - y : x;
                memcpy(rotated + dy * rotated_stride + dx * 4, pixels + y * stride + x * 4, 4);
            }
        }
        av_free(pixels);
        pixels = rotated;
        width = rotated_width;
        height = rotated_height;
        stride = rotated_stride;
    }

    output->pixels = pixels;
    output->width = width;
    output->height = height;
    output->stride = stride;
    return 0;
}

void ffthumbnail_reader_free(FFThumbnailReader *reader)
{
    if (!reader) return;
    av_frame_free(&reader->fallback);
    av_frame_free(&reader->frame);
    av_packet_free(&reader->packet);
    avcodec_free_context(&reader->decode);
    avformat_close_input(&reader->format);
    free(reader);
}

FFThumbnailReader *ffthumbnail_reader_open(const char *path, int max_width, FFThumbnailCancel *cancel,
                                          int timeout_ms, double *duration)
{
    FFThumbnailReader *reader = calloc(1, sizeof(*reader));
    if (!reader) return NULL;
    reader->format = avformat_alloc_context();
    if (!reader->format) goto fail;

    cancel->deadline = av_gettime_relative() + (int64_t)timeout_ms * 1000;
    reader->cancel = cancel;
    reader->format->interrupt_callback = (AVIOInterruptCB){ interrupted, reader };
    AVDictionary *options = NULL;
    av_dict_set(&options, "protocol_whitelist", "file", 0);
    av_dict_set(&options, "probesize", "1048576", 0);
    av_dict_set(&options, "analyzeduration", "1000000", 0);
    int status = avformat_open_input(&reader->format, path, NULL, &options);
    av_dict_free(&options);
    if (status < 0 || avformat_find_stream_info(reader->format, NULL) < 0)
        goto fail;
    if (reader->format->duration > 0)
        reader->duration = *duration = (double)reader->format->duration / AV_TIME_BASE;

    reader->index = av_find_best_stream(reader->format, AVMEDIA_TYPE_VIDEO, -1, -1, NULL, 0);
    if (!max_width || reader->index < 0 ||
        (reader->format->streams[reader->index]->disposition & AV_DISPOSITION_ATTACHED_PIC)) {
        reader->cancel = NULL;
        return reader;
    }

    AVStream *stream = reader->format->streams[reader->index];
    const AVCodec *codec = avcodec_find_decoder(stream->codecpar->codec_id);
    if (!codec) goto fail;
    AVCodecContext *decode = reader->decode = avcodec_alloc_context3(codec);
    reader->packet = av_packet_alloc();
    reader->frame = av_frame_alloc();
    reader->fallback = av_frame_alloc();
    if (!decode || !reader->packet || !reader->frame || !reader->fallback ||
        avcodec_parameters_to_context(decode, stream->codecpar) < 0)
        goto fail;
    decode->thread_count = 1;
    decode->max_pixels = 64000000;
    if (codec->max_lowres && decode->width >= max_width * 4 && decode->height >= max_width * 4)
        decode->lowres = 1;
    if (avcodec_open2(decode, codec, NULL) < 0 || interrupted(reader))
        goto fail;
    reader->cancel = NULL;
    return reader;

fail:
    ffthumbnail_reader_free(reader);
    return NULL;
}

int ffthumbnail_reader_read(FFThumbnailReader *reader, double seconds, int max_width, int max_height,
                            FFThumbnailCancel *cancel, int timeout_ms, FFThumbnail *output)
{
    *output = (FFThumbnail){ .duration = reader->duration };
    if (!reader->decode) return 0;
    reader->cancel = cancel;
    cancel->deadline = av_gettime_relative() + (int64_t)timeout_ms * 1000;
    AVFormatContext *format = reader->format;
    AVCodecContext *decode = reader->decode;
    AVPacket *packet = reader->packet;
    AVFrame *frame = reader->frame;
    AVFrame *fallback = reader->fallback;
    AVStream *stream = format->streams[reader->index];

    if (reader->duration > 0)
        seconds = fmin(seconds, fmax(0, reader->duration - 0.04));
    int64_t start = stream->start_time == AV_NOPTS_VALUE ? 0 : stream->start_time;
    int64_t target = start + av_rescale_q((int64_t)(seconds * AV_TIME_BASE), AV_TIME_BASE_Q, stream->time_base);
    int result = AVERROR_INVALIDDATA;
    if (seconds > 0 || reader->used) {
        reader->used = true;
        if (av_seek_frame(format, reader->index, target, AVSEEK_FLAG_BACKWARD) < 0)
            goto done;
        avcodec_flush_buffers(decode);
    }
    reader->used = true;

    for (int read = 0; read < 6000 && !interrupted(reader); read++) {
        int input = av_read_frame(format, packet);
        if (input < 0) {
            avcodec_send_packet(decode, NULL);
        } else if (packet->stream_index == reader->index) {
            avcodec_send_packet(decode, packet);
        }
        av_packet_unref(packet);

        while (!interrupted(reader) && avcodec_receive_frame(decode, frame) == 0) {
            int64_t timestamp = frame->best_effort_timestamp;
            if (timestamp == AV_NOPTS_VALUE || timestamp >= target) {
                AVFrame *closest = frame;
                if (timestamp != AV_NOPTS_VALUE && fallback->data[0] &&
                    target - fallback->best_effort_timestamp <= timestamp - target)
                    closest = fallback;
                result = convert_frame(closest, stream, max_width, max_height, output);
                goto done;
            }
            av_frame_unref(fallback);
            av_frame_move_ref(fallback, frame);
        }
        if (input < 0) break;
    }

    if (!interrupted(reader) && fallback->data[0])
        result = convert_frame(fallback, stream, max_width, max_height, output);

done:
    if (interrupted(reader)) result = AVERROR_EXIT;
    av_frame_unref(frame);
    av_frame_unref(fallback);
    reader->cancel = NULL;
    return result;
}

int ffthumbnail_read(const char *path, double seconds, int max_width, int max_height,
                     FFThumbnailCancel *cancel, FFThumbnail *output)
{
    *output = (FFThumbnail){0};
    int64_t deadline = av_gettime_relative() + 2500000;
    FFThumbnailReader *reader = ffthumbnail_reader_open(path, max_width, cancel, 2500, &output->duration);
    if (!reader) return AVERROR_INVALIDDATA;
    int remaining_ms = (int)((deadline - av_gettime_relative()) / 1000);
    int result = remaining_ms > 0
        ? ffthumbnail_reader_read(reader, seconds, max_width, max_height, cancel, remaining_ms, output)
        : AVERROR_EXIT;
    ffthumbnail_reader_free(reader);
    return result;
}

void ffthumbnail_free(FFThumbnail *output) { av_freep(&output->pixels); }
