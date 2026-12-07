/* Deterministic Clutter content for the isolated test compositor. */
#include <clutter/clutter.h>
#include <cogl/cogl.h>
#include <stdint.h>

typedef struct {
    GObject parent;
    CoglPipeline *pipeline;
    int phase_location;
} Pattern;
typedef GObjectClass PatternClass;

static void paint_content(ClutterContent *content, ClutterActor *actor,
                          ClutterPaintNode *root, ClutterPaintContext *context) {
    (void)context;
    Pattern *pattern = (Pattern *)content;
    ClutterActorBox box;
    clutter_actor_get_content_box(actor, &box);
    ClutterPaintNode *node = clutter_pipeline_node_new(pattern->pipeline);
    clutter_paint_node_add_rectangle(node, &box);
    clutter_paint_node_add_child(root, node);
    clutter_paint_node_unref(node);
}

static void content_init(ClutterContentInterface *iface) {
    iface->paint_content = paint_content;
}

G_DEFINE_TYPE_WITH_CODE(Pattern, pattern, G_TYPE_OBJECT,
                        G_IMPLEMENT_INTERFACE(CLUTTER_TYPE_CONTENT, content_init))

static void pattern_dispose(GObject *object) {
    Pattern *pattern = (Pattern *)object;
    g_clear_pointer(&pattern->pipeline, cogl_object_unref);
    G_OBJECT_CLASS(pattern_parent_class)->dispose(object);
}

static void pattern_class_init(PatternClass *klass) {
    klass->dispose = pattern_dispose;
}

static void pattern_init(Pattern *pattern) {
    CoglContext *ctx = clutter_backend_get_cogl_context(clutter_get_default_backend());
    pattern->pipeline = cogl_pipeline_new(ctx);
    CoglSnippet *fragment = cogl_snippet_new(COGL_SNIPPET_HOOK_FRAGMENT,
        "uniform float phase; uniform float layer;", NULL);
    cogl_snippet_set_replace(fragment,
        "float x = floor(gl_FragCoord.x);"
        "float y = floor(gl_FragCoord.y);"
        "vec3 code = vec3(x + phase + layer,"
        "                 3.0*x + y + 5.0*phase + layer,"
        "                 7.0*x + 3.0*y + 11.0*phase + layer);"
        "cogl_color_out = vec4(mod(code,1024.0)/1023.0,1.0);");
    cogl_pipeline_add_snippet(pattern->pipeline, fragment);
    cogl_object_unref(fragment);
    pattern->phase_location = cogl_pipeline_get_uniform_location(pattern->pipeline, "phase");
    cogl_pipeline_set_blend(pattern->pipeline, "RGBA=ADD(SRC_COLOR,0)", NULL);
}

ClutterActor *plank_probe_pattern(ClutterActor *stage, int x, int y,
                                 int width, int height, float layer) {
    ClutterActor *actor = clutter_actor_new();
    Pattern *content = g_object_new(pattern_get_type(), NULL);
    int location = cogl_pipeline_get_uniform_location(content->pipeline, "layer");
    cogl_pipeline_set_uniform_1f(content->pipeline, location, layer);
    clutter_actor_set_content(actor, CLUTTER_CONTENT(content));
    g_object_unref(content);
    clutter_actor_set_position(actor, x, y);
    clutter_actor_set_size(actor, width, height);
    clutter_actor_add_child(stage, actor);
    clutter_actor_show(actor);
    return actor;
}

void plank_probe_set_phase(ClutterActor *actor, uint32_t phase) {
    Pattern *content = (Pattern *)clutter_actor_get_content(actor);
    cogl_pipeline_set_uniform_1f(content->pipeline, content->phase_location, phase % 1024);
    clutter_content_invalidate(CLUTTER_CONTENT(content));
}
