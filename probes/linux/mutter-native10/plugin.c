/* Test compositor only. The runner supplies an inherited socket and a synthetic scene. */
#include <epoxy/gl.h>
#include <meta/meta-plugin.h>
#include <meta/compositor-mutter.h>
#include <meta/main.h>
#include <clutter/clutter.h>
#include <errno.h>
#include <stdlib.h>
#include <sys/mman.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <unistd.h>
#include "probe.h"

ClutterActor *plank_probe_pattern(ClutterActor *, int, int, int, int, float);
void plank_probe_set_phase(ClutterActor *, uint32_t);
#ifdef PLANK_PROBE_CUDA
typedef struct ProbeGpu ProbeGpu;
ProbeGpu *plank_probe_gpu_new(GLuint, size_t, int);
int plank_probe_gpu_publish(ProbeGpu *);
void plank_probe_gpu_free(ProbeGpu *);
#endif

typedef struct {
    MetaPlugin parent;
    ClutterActor *background, *overlay;
    GSubprocess *application;
    ClutterStage *stage;
    CoglTexture *image;
    CoglFramebuffer *snapshot;
    GLuint read_fbo, pbo;
    int width, height, peer;
    unsigned fixture_windows;
    uint32_t fixture_ready_after;
    uint32_t phase, outstanding, dropped, lease_skips;
    gboolean stopped;
#ifdef PLANK_PROBE_CUDA
    ProbeGpu *gpu;
#else
    void *pixels;
#endif
} PlankProbe;
typedef MetaPluginClass PlankProbeClass;
META_PLUGIN_DECLARE(PlankProbe, plank_probe)

static void stop_probe(PlankProbe *self, const char *error) {
    if (self->stopped) return;
    self->stopped = TRUE;
    if (error) g_printerr("native10 producer: %s\n", error);
    g_print("producer_paints=%u busy_skips=%u\n", self->phase, self->dropped);
    meta_quit(error ? META_EXIT_ERROR : META_EXIT_SUCCESS);
}

static gboolean make_snapshot(PlankProbe *self, CoglContext *ctx) {
    GError *error = NULL;
    self->image = COGL_TEXTURE(cogl_texture_2d_new_with_size(ctx, self->width, self->height));
    if (!cogl_texture_allocate(self->image, &error)) goto allocation_error;
    GLuint name;
    GLenum target;
    if (!cogl_texture_get_gl_texture(self->image, &name, &target) || target != GL_TEXTURE_2D) return FALSE;
    /* Cogl 8 allocates an unsized RGBA texture even for 10:10:10:2 input.
     * Choose a sized native format on our own texture before attaching it. */
    GLint old_texture, old_unpack, old_read;
    glGetIntegerv(GL_TEXTURE_BINDING_2D, &old_texture);
    glGetIntegerv(GL_PIXEL_UNPACK_BUFFER_BINDING, &old_unpack);
    glBindTexture(target, name);
    glBindBuffer(GL_PIXEL_UNPACK_BUFFER, 0);
    glTexImage2D(target, 0, GL_RGB10_A2, self->width, self->height, 0,
                 GL_RGBA, GL_UNSIGNED_INT_2_10_10_10_REV, NULL);
    glBindBuffer(GL_PIXEL_UNPACK_BUFFER, old_unpack);
    glBindTexture(target, old_texture);
    self->snapshot = COGL_FRAMEBUFFER(cogl_offscreen_new_with_texture(self->image));
    if (!cogl_framebuffer_allocate(self->snapshot, &error)) goto allocation_error;
    /* Query the actual storage. Cogl's bookkeeping alone cannot prove precision. */
    glGetIntegerv(GL_READ_FRAMEBUFFER_BINDING, &old_read);
    glGenFramebuffers(1, &self->read_fbo);
    glBindFramebuffer(GL_READ_FRAMEBUFFER, self->read_fbo);
    glFramebufferTexture2D(GL_READ_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, target, name, 0);
    GLint rgb[3] = {0};
    const GLenum sizes[] = {GL_FRAMEBUFFER_ATTACHMENT_RED_SIZE, GL_FRAMEBUFFER_ATTACHMENT_GREEN_SIZE,
                            GL_FRAMEBUFFER_ATTACHMENT_BLUE_SIZE};
    for (int i = 0; i < 3; ++i)
        glGetFramebufferAttachmentParameteriv(GL_READ_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, sizes[i], &rgb[i]);
    GLenum status = glCheckFramebufferStatus(GL_READ_FRAMEBUFFER);
    glBindFramebuffer(GL_READ_FRAMEBUFFER, old_read);
    g_print("renderer=%s owned_rgb=%d/%d/%d\n", glGetString(GL_RENDERER), rgb[0], rgb[1], rgb[2]);
    if (status != GL_FRAMEBUFFER_COMPLETE || rgb[0] != 10 || rgb[1] != 10 || rgb[2] != 10 ||
        glGetError() != GL_NO_ERROR) return FALSE;
#ifdef PLANK_PROBE_CUDA
    size_t bytes = (size_t)self->width * self->height * 4;
    GLint old_pack;
    glGetIntegerv(GL_PIXEL_PACK_BUFFER_BINDING, &old_pack);
    glGenBuffers(1, &self->pbo);
    glBindBuffer(GL_PIXEL_PACK_BUFFER, self->pbo);
    glBufferData(GL_PIXEL_PACK_BUFFER, bytes, NULL, GL_STREAM_COPY);
    glBindBuffer(GL_PIXEL_PACK_BUFFER, old_pack);
    self->gpu = plank_probe_gpu_new(self->pbo, bytes, self->peer);
    return self->gpu != NULL;
#else
    return TRUE;
#endif
allocation_error:
    g_printerr("snapshot allocation: %s\n", error ? error->message : "failed");
    g_clear_error(&error);
    return FALSE;
}

static gboolean slot_available(PlankProbe *self) {
    if (!self->outstanding) return TRUE;
    ProbeMessage ack;
    ssize_t n = recv(self->peer, &ack, sizeof(ack), MSG_DONTWAIT | MSG_TRUNC);
    if (n < 0 && (errno == EWOULDBLOCK || errno == EINTR)) {
        ++self->dropped;
        ++self->lease_skips;
        return FALSE;
    }
    if (n == 0) { stop_probe(self, NULL); return FALSE; }
    if (n != sizeof(ack) || (ack.type != PROBE_RELEASE && ack.type != PROBE_FINISH) ||
        ack.sequence != self->outstanding) {
        stop_probe(self, "invalid frame release"); return FALSE;
    }
    if (ack.type == PROBE_FINISH) { stop_probe(self, NULL); return FALSE; }
    self->outstanding = 0;
    return TRUE;
}

static void capture_view(ClutterStage *stage, ClutterStageView *view,
                         cairo_region_t *damage, PlankProbe *self) {
    (void)damage;
    if (self->stopped || self->fixture_windows || self->phase <= self->fixture_ready_after ||
        !slot_available(self)) return;
    cairo_rectangle_int_t rect;
    clutter_stage_view_get_layout(view, &rect);
    if (rect.width != self->width || rect.height != self->height ||
        clutter_stage_view_get_scale(view) != 1.0f) {
        stop_probe(self, "private stage size or scale differs from the fixture"); return;
    }
    if (!self->snapshot && !make_snapshot(self, cogl_framebuffer_get_context(clutter_stage_view_get_framebuffer(view)))) {
        stop_probe(self, "could not create exact RGB10 handoff"); return;
    }
    ProbeMessage frame = {.type = PROBE_FRAME, .sequence = self->phase, .capture_us = g_get_monotonic_time()};
    frame.previous_lease_skips = self->lease_skips;
    self->lease_skips = 0;
    /* Render the complete view independently of Mutter's damage and back-buffer age. */
    clutter_stage_paint_to_framebuffer(stage, self->snapshot, &rect, 1.0f,
                                       CLUTTER_PAINT_FLAG_CLEAR | CLUTTER_PAINT_FLAG_NO_CURSORS);
    cogl_framebuffer_flush(self->snapshot);

    GLint read, pack, row_length, skip_pixels, skip_rows, alignment;
    glGetIntegerv(GL_READ_FRAMEBUFFER_BINDING, &read);
    glGetIntegerv(GL_PIXEL_PACK_BUFFER_BINDING, &pack);
    glGetIntegerv(GL_PACK_ROW_LENGTH, &row_length);
    glGetIntegerv(GL_PACK_SKIP_PIXELS, &skip_pixels);
    glGetIntegerv(GL_PACK_SKIP_ROWS, &skip_rows);
    glGetIntegerv(GL_PACK_ALIGNMENT, &alignment);
    glBindFramebuffer(GL_READ_FRAMEBUFFER, self->read_fbo);
    glBindBuffer(GL_PIXEL_PACK_BUFFER, self->pbo);
    glPixelStorei(GL_PACK_ROW_LENGTH, 0);
    glPixelStorei(GL_PACK_SKIP_PIXELS, 0);
    glPixelStorei(GL_PACK_SKIP_ROWS, 0);
    glPixelStorei(GL_PACK_ALIGNMENT, 4);
    void *destination = NULL;
#ifndef PLANK_PROBE_CUDA
    destination = self->pixels;
#endif
    glReadPixels(0, 0, self->width, self->height, GL_RGBA, GL_UNSIGNED_INT_2_10_10_10_REV, destination);
    glPixelStorei(GL_PACK_ALIGNMENT, alignment);
    glPixelStorei(GL_PACK_SKIP_ROWS, skip_rows);
    glPixelStorei(GL_PACK_SKIP_PIXELS, skip_pixels);
    glPixelStorei(GL_PACK_ROW_LENGTH, row_length);
    glBindBuffer(GL_PIXEL_PACK_BUFFER, pack);
    glBindFramebuffer(GL_READ_FRAMEBUFFER, read);
    if (glGetError() != GL_NO_ERROR) { stop_probe(self, "GL pixel transfer failed"); return; }
#ifdef PLANK_PROBE_CUDA
    if (!plank_probe_gpu_publish(self->gpu)) { stop_probe(self, "CUDA frame transfer failed"); return; }
#endif
    frame.submitted_us = g_get_monotonic_time();
    if (send(self->peer, &frame, sizeof(frame), MSG_DONTWAIT | MSG_NOSIGNAL) != sizeof(frame)) {
        stop_probe(self, "consumer unavailable"); return;
    }
    self->outstanding = frame.sequence;
}

static void advance_scene(ClutterStage *stage, ClutterStageView *view, PlankProbe *self) {
    (void)stage; (void)view;
    ++self->phase;
    if (self->fixture_windows) {
        unsigned count = 0;
        for (GList *it = meta_get_window_actors(meta_plugin_get_display(META_PLUGIN(self))); it; it = it->next) {
            MetaWindow *window = meta_window_actor_get_meta_window(it->data);
            const char *title = meta_window_get_title(window);
            if (g_strcmp0(title, "RGB10 background") && g_strcmp0(title, "RGB10 foreground")) continue;
            if (g_object_class_find_property(G_OBJECT_GET_CLASS(it->data), "shadow-mode"))
                g_object_set(it->data, "shadow-mode", META_SHADOW_MODE_FORCED_OFF, NULL);
            ++count;
        }
        /* Window shadows intentionally alter the reference pixel values. */
        if (count >= self->fixture_windows) {
            self->fixture_ready_after = self->phase;
            self->fixture_windows = 0;
        }
    }
    if (self->background) plank_probe_set_phase(self->background, self->phase);
    if (self->overlay) plank_probe_set_phase(self->overlay, self->phase);
}

static void next_frame(ClutterStage *stage, ClutterStageView *view, PlankProbe *self) {
    (void)view;
    if (!self->stopped) clutter_actor_queue_redraw(CLUTTER_ACTOR(stage));
}

static int env_number(const char *name, int min, int max) {
    const char *s = g_getenv(name);
    char *end;
    if (!s || !*s) return -1;
    long n = strtol(s, &end, 10);
    return *end || n < min || n > max ? -1 : (int)n;
}

static void start(MetaPlugin *plugin) {
    PlankProbe *self = (PlankProbe *)plugin;
    self->width = env_number("PLANK_PROBE_WIDTH", 1024, 5120);
    self->height = env_number("PLANK_PROBE_HEIGHT", 64, 2160);
    self->peer = env_number("PLANK_PROBE_PEER", 3, G_MAXINT);
    if (self->width < 0 || self->height < 0 || self->peer < 0) {
        stop_probe(self, "use the private test runner"); return;
    }
#ifndef PLANK_PROBE_CUDA
    int fd = env_number("PLANK_PROBE_PIXELS", 3, G_MAXINT);
    size_t bytes = (size_t)self->width * self->height * 4;
    struct stat info;
    if (fd < 0 || fstat(fd, &info) || info.st_size != (off_t)bytes ||
        (self->pixels = mmap(NULL, bytes, PROT_WRITE, MAP_SHARED, fd, 0)) == MAP_FAILED) {
        stop_probe(self, "invalid fixture buffer"); return;
    }
#endif
    MetaDisplay *display = meta_plugin_get_display(plugin);
    self->stage = CLUTTER_STAGE(meta_get_stage_for_display(display));
    g_object_add_weak_pointer(G_OBJECT(self->stage), (gpointer *)&self->stage);
    const char *scene = g_getenv("PLANK_PROBE_SCENE");
    if (scene && g_str_has_prefix(scene, "x11-")) {
        self->fixture_windows = g_str_equal(scene, "x11-overlap") ? 2 : 1;
        meta_disable_unredirect_for_display(display);
        g_autofree char *pid = g_strdup_printf("%d", (int)getpid());
        const char *app = g_getenv("PLANK_PROBE_X11_APP");
        GError *error = NULL;
        if (!app || !g_path_is_absolute(app) ||
            !(self->application = g_subprocess_new(G_SUBPROCESS_FLAGS_NONE, &error, app,
                g_getenv("PLANK_PROBE_WIDTH"), g_getenv("PLANK_PROBE_HEIGHT"), scene, pid, NULL))) {
            stop_probe(self, error ? error->message : "invalid X11 fixture"); g_clear_error(&error); return;
        }
    } else {
        self->background = plank_probe_pattern(CLUTTER_ACTOR(self->stage), 0, 0, self->width, self->height, 0);
        if (g_strcmp0(scene, "overlap") == 0)
            self->overlay = plank_probe_pattern(CLUTTER_ACTOR(self->stage), self->width/4, self->height/4,
                                                self->width/2, self->height/2, 127);
    }
    g_signal_connect(self->stage, "before-paint", G_CALLBACK(advance_scene), self);
    g_signal_connect_after(self->stage, "paint-view", G_CALLBACK(capture_view), self);
    g_signal_connect(self->stage, "after-update", G_CALLBACK(next_frame), self);
    clutter_actor_show(CLUTTER_ACTOR(self->stage));
    clutter_actor_queue_redraw(CLUTTER_ACTOR(self->stage));
}

static void dispose(GObject *object) {
    PlankProbe *self = (PlankProbe *)object;
    if (self->application) {
        g_subprocess_force_exit(self->application);
        g_clear_object(&self->application);
    }
    if (self->stage) {
        g_signal_handlers_disconnect_by_data(self->stage, self);
        g_object_remove_weak_pointer(G_OBJECT(self->stage), (gpointer *)&self->stage);
        self->stage = NULL;
    }
#ifdef PLANK_PROBE_CUDA
    g_clear_pointer(&self->gpu, plank_probe_gpu_free);
#else
    if (self->pixels && self->pixels != MAP_FAILED) munmap(self->pixels, (size_t)self->width*self->height*4);
    self->pixels = NULL;
#endif
    if (self->pbo) glDeleteBuffers(1, &self->pbo);
    if (self->read_fbo) glDeleteFramebuffers(1, &self->read_fbo);
    self->pbo = self->read_fbo = 0;
    g_clear_object(&self->snapshot);
    g_clear_pointer(&self->image, cogl_object_unref);
    G_OBJECT_CLASS(plank_probe_parent_class)->dispose(object);
}

static void plank_probe_class_init(PlankProbeClass *klass) {
    META_PLUGIN_CLASS(klass)->start = start;
    G_OBJECT_CLASS(klass)->dispose = dispose;
}
static void plank_probe_init(PlankProbe *self) { (void)self; }
