/** @file GNOME Shell 40 renderer for the opt-in Linux Host compositor path. */
#define _GNU_SOURCE
#include "wire.h"
#include "gpu.h"
#include <epoxy/gl.h>
#include <meta/compositor-mutter.h>
#include <meta/meta-plugin.h>
#include <glib-unix.h>
#include <errno.h>
#include <unistd.h>

typedef struct {
    MetaDisplay *display;
    ClutterStage *stage;
    int listener, peer, slot_fd;
    guint accept_watch, peer_watch, completion_watch;
    gulong paint_handler;
    struct plank_capture_record request;
    gboolean requested, unredirect_disabled;
    gint64 captured;
    CoglTexture *image;
    CoglFramebuffer *snapshot;
    GLuint read_fbo, pbo;
    struct plank_capture_gpu *gpu;
} Capture;

static Capture capture = {.listener = -1, .peer = -1, .slot_fd = -1};

static void detach(Capture *s) {
    g_clear_handle_id(&s->peer_watch, g_source_remove);
    g_clear_handle_id(&s->completion_watch, g_source_remove);
    if (s->paint_handler) {
        g_signal_handler_disconnect(s->stage, s->paint_handler);
        s->paint_handler = 0;
    }
    if (s->unredirect_disabled) {
        meta_enable_unredirect_for_display(s->display);
        s->unredirect_disabled = FALSE;
    }
    g_clear_pointer(&s->gpu, plank_capture_gpu_free);
    if (s->pbo) glDeleteBuffers(1, &s->pbo);
    if (s->read_fbo) glDeleteFramebuffers(1, &s->read_fbo);
    s->pbo = s->read_fbo = 0;
    g_clear_object(&s->snapshot);
    g_clear_pointer(&s->image, cogl_object_unref);
    if (s->slot_fd >= 0) close(s->slot_fd);
    if (s->peer >= 0) close(s->peer);
    s->slot_fd = s->peer = -1;
    s->requested = FALSE;
    s->request = (struct plank_capture_record){0};
}

/** Allocate a complete, exact-format snapshot and a GL pixel buffer on the same GPU. */
static gboolean prepare(Capture *s, CoglContext *context) {
    GError *error = NULL;
    int w = s->request.width, h = s->request.height;
    s->image = COGL_TEXTURE(cogl_texture_2d_new_with_size(context, w, h));
    if (!cogl_texture_allocate(s->image, &error)) goto fail;
    GLuint name;
    GLenum target;
    if (!cogl_texture_get_gl_texture(s->image, &name, &target) || target != GL_TEXTURE_2D) return FALSE;
    GLint texture, unpack, read, pack;
    glGetIntegerv(GL_TEXTURE_BINDING_2D, &texture);
    glGetIntegerv(GL_PIXEL_UNPACK_BUFFER_BINDING, &unpack);
    glBindTexture(target, name);
    glBindBuffer(GL_PIXEL_UNPACK_BUFFER, 0);
    glTexImage2D(target, 0, GL_RGB10_A2, w, h, 0, GL_RGBA, GL_UNSIGNED_INT_2_10_10_10_REV, NULL);
    glBindBuffer(GL_PIXEL_UNPACK_BUFFER, unpack);
    glBindTexture(target, texture);
    s->snapshot = COGL_FRAMEBUFFER(cogl_offscreen_new_with_texture(s->image));
    if (!cogl_framebuffer_allocate(s->snapshot, &error)) goto fail;
    glGetIntegerv(GL_READ_FRAMEBUFFER_BINDING, &read);
    glGenFramebuffers(1, &s->read_fbo);
    glBindFramebuffer(GL_READ_FRAMEBUFFER, s->read_fbo);
    glFramebufferTexture2D(GL_READ_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, target, name, 0);
    const GLenum components[] = {GL_FRAMEBUFFER_ATTACHMENT_RED_SIZE, GL_FRAMEBUFFER_ATTACHMENT_GREEN_SIZE,
                                 GL_FRAMEBUFFER_ATTACHMENT_BLUE_SIZE};
    gboolean exact = glCheckFramebufferStatus(GL_READ_FRAMEBUFFER) == GL_FRAMEBUFFER_COMPLETE;
    for (unsigned i = 0; i < G_N_ELEMENTS(components); ++i) {
        GLint bits = 0;
        glGetFramebufferAttachmentParameteriv(GL_READ_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, components[i], &bits);
        exact &= bits == 10;
    }
    glBindFramebuffer(GL_READ_FRAMEBUFFER, read);
    if (!exact) return FALSE;
    size_t bytes = (size_t)w * h * 4;
    glGetIntegerv(GL_PIXEL_PACK_BUFFER_BINDING, &pack);
    glGenBuffers(1, &s->pbo);
    glBindBuffer(GL_PIXEL_PACK_BUFFER, s->pbo);
    glBufferData(GL_PIXEL_PACK_BUFFER, bytes, NULL, GL_STREAM_COPY);
    glBindBuffer(GL_PIXEL_PACK_BUFFER, pack);
    s->gpu = plank_capture_gpu_import(bytes, s->slot_fd, s->pbo);
    close(s->slot_fd);
    s->slot_fd = -1;
    return s->gpu != NULL;
fail:
    g_warning("PLANK Native10 framebuffer: %s", error ? error->message : "allocation failed");
    g_clear_error(&error);
    return FALSE;
}

/** Publish only after the GL/CUDA work completed; never wait on the Shell main loop. */
static gboolean complete(gpointer data) {
    Capture *s = data;
    int state = plank_capture_gpu_ready(s->gpu);
    if (!state) return G_SOURCE_CONTINUE;
    s->completion_watch = 0;
    struct plank_capture_record reply = {.magic = PLANK_CAPTURE_MAGIC, .kind = PLANK_CAPTURE_FRAME,
        .sequence = s->request.sequence, .monotonic_us = s->captured};
    if (state < 0 || !plank_capture_send(s->peer, &reply, -1)) detach(s);
    return G_SOURCE_REMOVE;
}

static void paint(ClutterStage *stage, ClutterStageView *view, cairo_region_t *damage, Capture *s) {
    (void)damage;
    if (!s->requested) return;
    cairo_rectangle_int_t layout;
    clutter_stage_view_get_layout(view, &layout);
    const struct plank_capture_record *r = &s->request;
    if (clutter_actor_get_width(CLUTTER_ACTOR(stage)) != r->desktop_width ||
        clutter_actor_get_height(CLUTTER_ACTOR(stage)) != r->desktop_height) {
        detach(s);
        return;
    }
    if (clutter_stage_view_get_scale(view) != 1.0f || r->x < layout.x || r->y < layout.y ||
        r->x + r->width > layout.x + layout.width || r->y + r->height > layout.y + layout.height) return;
    s->requested = FALSE;
    if (!s->gpu && !prepare(s, cogl_framebuffer_get_context(clutter_stage_view_get_framebuffer(view)))) {
        g_warning("PLANK Native10 could not prepare the RGB10 GPU handoff");
        detach(s);
        return;
    }
    const cairo_rectangle_int_t rect = {r->x, r->y, r->width, r->height};
    s->captured = g_get_monotonic_time();
    clutter_stage_paint_to_framebuffer(stage, s->snapshot, &rect, 1.0f,
                                       CLUTTER_PAINT_FLAG_CLEAR | CLUTTER_PAINT_FLAG_NO_CURSORS);
    cogl_framebuffer_flush(s->snapshot);
    GLint read, pack, row, skip_x, skip_y, align, swap;
    glGetIntegerv(GL_READ_FRAMEBUFFER_BINDING, &read);
    glGetIntegerv(GL_PIXEL_PACK_BUFFER_BINDING, &pack);
    glGetIntegerv(GL_PACK_ROW_LENGTH, &row);
    glGetIntegerv(GL_PACK_SKIP_PIXELS, &skip_x);
    glGetIntegerv(GL_PACK_SKIP_ROWS, &skip_y);
    glGetIntegerv(GL_PACK_ALIGNMENT, &align);
    glGetIntegerv(GL_PACK_SWAP_BYTES, &swap);
    glBindFramebuffer(GL_READ_FRAMEBUFFER, s->read_fbo);
    glBindBuffer(GL_PIXEL_PACK_BUFFER, s->pbo);
    glPixelStorei(GL_PACK_ROW_LENGTH, 0);
    glPixelStorei(GL_PACK_SKIP_PIXELS, 0);
    glPixelStorei(GL_PACK_SKIP_ROWS, 0);
    glPixelStorei(GL_PACK_ALIGNMENT, 4);
    glPixelStorei(GL_PACK_SWAP_BYTES, GL_FALSE);
    glReadPixels(0, 0, r->width, r->height, GL_RGBA, GL_UNSIGNED_INT_2_10_10_10_REV, NULL);
    glPixelStorei(GL_PACK_SWAP_BYTES, swap);
    glPixelStorei(GL_PACK_ALIGNMENT, align);
    glPixelStorei(GL_PACK_SKIP_ROWS, skip_y);
    glPixelStorei(GL_PACK_SKIP_PIXELS, skip_x);
    glPixelStorei(GL_PACK_ROW_LENGTH, row);
    glBindBuffer(GL_PIXEL_PACK_BUFFER, pack);
    glBindFramebuffer(GL_READ_FRAMEBUFFER, read);
    if (glGetError() != GL_NO_ERROR || !plank_capture_gpu_publish(s->gpu)) {
        detach(s);
        return;
    }
    if (complete(s) == G_SOURCE_CONTINUE)
        s->completion_watch = g_timeout_add(1, complete, s);
}

static gboolean receive_record(int fd, GIOCondition flags, gpointer data) {
    Capture *s = data;
    int slot = -1;
    struct plank_capture_record r;
    if ((flags & (G_IO_ERR | G_IO_HUP)) || !plank_capture_recv(fd, &r, &slot)) goto fail;
    if (!s->paint_handler) {
        if (r.kind != PLANK_CAPTURE_OPEN || r.sequence || slot < 0 || !plank_capture_geometry(&r)) goto fail;
        s->slot_fd = slot;
        slot = -1;
        s->request = r;
        meta_disable_unredirect_for_display(s->display);
        s->unredirect_disabled = TRUE;
        s->paint_handler = g_signal_connect_after(s->stage, "paint-view", G_CALLBACK(paint), s);
    } else {
        if (r.kind != PLANK_CAPTURE_NEXT || slot >= 0 || s->requested || s->completion_watch ||
            r.sequence != s->request.sequence + 1U) goto fail;
        s->request.sequence = r.sequence;
    }
    s->requested = TRUE;
    clutter_actor_queue_redraw(CLUTTER_ACTOR(s->stage));
    return G_SOURCE_CONTINUE;
fail:
    if (slot >= 0) close(slot);
    s->peer_watch = 0;
    detach(s);
    return G_SOURCE_REMOVE;
}

static gboolean accept_host(int socket, GIOCondition flags, gpointer data) {
    (void)flags;
    Capture *s = data;
    int peer = accept4(socket, NULL, NULL, SOCK_NONBLOCK | SOCK_CLOEXEC);
    if (peer >= 0) {
        if (s->peer >= 0 || !plank_capture_peer(peer, 0)) close(peer);
        else {
            s->peer = peer;
            s->peer_watch = g_unix_fd_add(peer, G_IO_IN | G_IO_HUP | G_IO_ERR, receive_record, s);
        }
    }
    return G_SOURCE_CONTINUE;
}

/** @brief Start listening in the desktop that explicitly enabled the extension. */
gboolean plank_capture_start(MetaDisplay *display) {
    Capture *s = &capture;
    if (s->listener >= 0) return TRUE;
    struct sockaddr_un address;
    socklen_t n = plank_capture_address(&address, getuid(), g_getenv("DISPLAY"));
    if (!n || !display) return FALSE;
    s->listener = socket(AF_UNIX, SOCK_SEQPACKET | SOCK_NONBLOCK | SOCK_CLOEXEC, 0);
    if (s->listener < 0) return FALSE;
    if (bind(s->listener, (struct sockaddr *)&address, n) || listen(s->listener, 2)) {
        close(s->listener); s->listener = -1; return FALSE;
    }
    s->display = display;
    s->stage = CLUTTER_STAGE(meta_get_stage_for_display(display));
    s->accept_watch = g_unix_fd_add(s->listener, G_IO_IN, accept_host, s);
    return TRUE;
}

/** @brief Drop the peer, GPU resources and redraw hook on lock, disable or shell shutdown. */
void plank_capture_stop(void) {
    Capture *s = &capture;
    g_clear_handle_id(&s->accept_watch, g_source_remove);
    if (s->listener >= 0) close(s->listener);
    s->listener = -1;
    detach(s);
    s->display = NULL;
    s->stage = NULL;
}
