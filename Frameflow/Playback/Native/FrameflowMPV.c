#define GL_SILENCE_DEPRECATION
#include "FrameflowMPV.h"
#include <OpenGL/gl3.h>
#include <dlfcn.h>

static void *resolve_gl(void *context, const char *name)
{
    return dlsym(RTLD_DEFAULT, name);
}

int frameflow_create_renderer(mpv_render_context **renderer, mpv_handle *player)
{
    mpv_opengl_init_params gl = { .get_proc_address = resolve_gl };
    mpv_render_param params[] = {
        { MPV_RENDER_PARAM_API_TYPE, MPV_RENDER_API_TYPE_OPENGL },
        { MPV_RENDER_PARAM_OPENGL_INIT_PARAMS, &gl },
        { 0 }
    };
    return mpv_render_context_create(renderer, player, params);
}

int frameflow_render(mpv_render_context *renderer, int width, int height, int skip)
{
    mpv_opengl_fbo fbo = { .w = width, .h = height };
    int flip = 1;
    mpv_render_param params[] = {
        { MPV_RENDER_PARAM_OPENGL_FBO, &fbo },
        { MPV_RENDER_PARAM_FLIP_Y, &flip },
        { MPV_RENDER_PARAM_SKIP_RENDERING, &skip },
        { 0 }
    };
    return mpv_render_context_render(renderer, params);
}

void frameflow_clear_drawable(void)
{
    glClearColor(0, 0, 0, 1);
    glClear(GL_COLOR_BUFFER_BIT);
}
