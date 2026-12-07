/* Exercise the shipping Shell entry point in a private, synthetic Mutter instance. */
#include <meta/meta-plugin.h>
#include <meta/compositor-mutter.h>
#include <meta/main.h>
#include <clutter/clutter.h>
#include <stdint.h>

gboolean plank_capture_start(MetaDisplay *);
void plank_capture_stop(void);
ClutterActor *plank_probe_pattern(ClutterActor *, int, int, int, int, float);
void plank_probe_set_phase(ClutterActor *, uint32_t);
typedef struct {
    MetaPlugin parent;
    ClutterActor *actor;
    unsigned phase;
} SessionFixture;
typedef MetaPluginClass SessionFixtureClass;
META_PLUGIN_DECLARE(SessionFixture, session_fixture)

static void advance(ClutterStage *stage, ClutterStageView *view, SessionFixture *s) {
    (void)stage; (void)view;
    plank_probe_set_phase(s->actor, ++s->phase);
}

static void start(MetaPlugin *plugin) {
    SessionFixture *s = (SessionFixture *)plugin;
    const char *display = g_getenv("PLANK_TEST_SOCKET_DISPLAY");
    if (!display || !g_getenv("PLANK_TEST_WIDTH") || !g_getenv("PLANK_TEST_HEIGHT")) {
        meta_quit(META_EXIT_ERROR);
        return;
    }
    g_setenv("DISPLAY", display, TRUE);
    MetaDisplay *d = meta_plugin_get_display(plugin);
    ClutterActor *stage = meta_get_stage_for_display(d);
    s->actor = plank_probe_pattern(stage, 0, 0, atoi(g_getenv("PLANK_TEST_WIDTH")),
                                  atoi(g_getenv("PLANK_TEST_HEIGHT")), 0);
    g_signal_connect(stage, "before-paint", G_CALLBACK(advance), s);
    if (!plank_capture_start(d)) meta_quit(META_EXIT_ERROR);
    clutter_actor_show(stage);
    clutter_actor_queue_redraw(stage);
}

static void dispose(GObject *obj) {
    plank_capture_stop();
    G_OBJECT_CLASS(session_fixture_parent_class)->dispose(obj);
}

static void session_fixture_class_init(SessionFixtureClass *klass) {
    META_PLUGIN_CLASS(klass)->start = start;
    G_OBJECT_CLASS(klass)->dispose = dispose;
}
static void session_fixture_init(SessionFixture *self) { (void)self; }
