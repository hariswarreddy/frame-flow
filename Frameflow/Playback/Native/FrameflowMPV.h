#ifndef FRAMEFLOW_MPV_H
#define FRAMEFLOW_MPV_H

#include <mpv/client.h>
#include <mpv/render.h>
#include <mpv/render_gl.h>

int frameflow_create_renderer(mpv_render_context **renderer, mpv_handle *player);
int frameflow_render(mpv_render_context *renderer, int width, int height, int skip);
void frameflow_clear_drawable(void);

#include "../../Media/Native/FrameflowThumbnail.h"

#endif
