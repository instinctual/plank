/* An independent X11 application with depth-30 window pixmaps. */
#include <X11/Xlib.h>
#include <X11/Xutil.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/prctl.h>
#include <time.h>
#include <unistd.h>

typedef struct { Window window; Pixmap pixmap[2]; } TestWindow;

static int check_empty_display(void) {
    Display *display = XOpenDisplay(NULL);
    if (!display) return 1;
    int screen = DefaultScreen(display);
    char name[64];
    for (unsigned i = 0; i < 2; ++i) {
        snprintf(name, sizeof(name), i ? "_NET_WM_CM_S%d" : "WM_S%d", screen);
        if (XGetSelectionOwner(display, XInternAtom(display, name, False)) != None) {
            fprintf(stderr, "refusing occupied Xorg display (%s is owned)\n", name);
            XCloseDisplay(display); return 1;
        }
    }
    Window root, parent, *children = NULL;
    unsigned count = 0;
    int ok = DefaultDepth(display, screen) == 30 &&
             XQueryTree(display, RootWindow(display, screen), &root, &parent, &children, &count);
    for (unsigned i = 0; ok && i < count; ++i) {
        XWindowAttributes attr;
        ok = XGetWindowAttributes(display, children[i], &attr) &&
             !(attr.class == InputOutput && attr.map_state == IsViewable);
    }
    if (children) XFree(children);
    XCloseDisplay(display);
    if (!ok) fputs("qualification requires an unused depth-30 X screen\n", stderr);
    return ok ? 0 : 1;
}

static TestWindow make_window(Display *display, XVisualInfo visual, Colormap map,
                              int left, int top, int width, int height, int layer) {
    TestWindow result = {0};
    XSetWindowAttributes attributes = {.override_redirect = True, .colormap = map,
                                       .background_pixel = 0, .border_pixel = 0};
    result.window = XCreateWindow(display, RootWindow(display, visual.screen), left, top,
        width, height, 0, 30, InputOutput, visual.visual,
        CWOverrideRedirect | CWColormap | CWBackPixel | CWBorderPixel, &attributes);
    XStoreName(display, result.window, layer ? "RGB10 foreground" : "RGB10 background");
    XImage *image = XCreateImage(display, visual.visual, 30, ZPixmap, 0, NULL, width, height, 32, 0);
    if (!image || image->bits_per_pixel != 32 || image->byte_order != LSBFirst ||
        !(image->data = calloc(height, image->bytes_per_line))) exit(2);
    const int rs = __builtin_ctzl(visual.red_mask);
    const int gs = __builtin_ctzl(visual.green_mask);
    const int bs = __builtin_ctzl(visual.blue_mask);
    if ((visual.red_mask >> rs) != 1023 || (visual.green_mask >> gs) != 1023 ||
        (visual.blue_mask >> bs) != 1023) exit(2);
    GC gc = XCreateGC(display, result.window, 0, NULL);
    for (int index = 0; index < 2; ++index) {
        unsigned phase = index ? 641 : 17;
        for (int y = 0; y < height; ++y) {
            uint32_t *row = (uint32_t *)(image->data + (size_t)y * image->bytes_per_line);
            for (int x = 0; x < width; ++x) {
                unsigned r = (left+x+phase+layer) & 1023;
                unsigned g = (3*(left+x)+top+y+5*phase+layer) & 1023;
                unsigned b = (7*(left+x)+3*(top+y)+11*phase+layer) & 1023;
                row[x] = (r << rs) | (g << gs) | (b << bs);
            }
        }
        result.pixmap[index] = XCreatePixmap(display, result.window, width, height, 30);
        XPutImage(display, result.pixmap[index], gc, image, 0, 0, 0, 0, width, height);
        XImage *row = XGetImage(display, result.pixmap[index], 0, 0, width, 1, AllPlanes, ZPixmap);
        if (!row) exit(2);
        unsigned long mask = visual.red_mask | visual.green_mask | visual.blue_mask;
        for (int x = 0; x < width; ++x)
            if ((XGetPixel(row,x,0) & mask) != (XGetPixel(image,x,0) & mask)) exit(2);
        XDestroyImage(row);
    }
    XDestroyImage(image);
    XFreeGC(display, gc);
    XSetWindowBackgroundPixmap(display, result.window, result.pixmap[0]);
    XMapRaised(display, result.window);
    return result;
}

int main(int argc, char **argv) {
    if (argc == 2 && !strcmp(argv[1], "--check-empty")) return check_empty_display();
    if (argc != 5) return 2;
    int width = atoi(argv[1]), height = atoi(argv[2]);
    if (width < 1024 || width > 5120 || height < 64 || height > 2160) return 2;
    /* This helper belongs to the private compositor that started it. */
    pid_t owner = (pid_t)strtol(argv[4], NULL, 10);
    if (prctl(PR_SET_PDEATHSIG, SIGTERM) || getppid() != owner) return 2;
    Display *display = XOpenDisplay(NULL);
    if (!display) { fputs("private X display unavailable\n", stderr); return 1; }
    XVisualInfo visual;
    if (!XMatchVisualInfo(display, DefaultScreen(display), 30, TrueColor, &visual)) {
        fputs("private X server has no depth-30 TrueColor visual\n", stderr); return 1;
    }
    Colormap map = XCreateColormap(display, RootWindow(display, visual.screen), visual.visual, AllocNone);
    TestWindow windows[2];
    int count = !strcmp(argv[3], "x11-overlap") ? 2 : 1;
    windows[0] = make_window(display, visual, map, 0, 0, width, height, 0);
    if (count == 2) windows[1] = make_window(display, visual, map, width/4, height/4, width/2, height/2, 127);
    XSync(display, False);
    printf("external_x11_windows=%d source_pixmap_ramps=exact\n", count);
    fflush(stdout);
    /* Prebuilt immutable pixmaps make the application swap independent of its drawing time. */
    struct timespec deadline;
    clock_gettime(CLOCK_MONOTONIC, &deadline);
    for (unsigned n = 0;; ++n) {
        for (int w = 0; w < count; ++w) {
            XSetWindowBackgroundPixmap(display, windows[w].window, windows[w].pixmap[n & 1]);
            XClearWindow(display, windows[w].window);
        }
        XFlush(display);
        deadline.tv_nsec += 16666667;
        if (deadline.tv_nsec >= 1000000000) { deadline.tv_nsec -= 1000000000; ++deadline.tv_sec; }
        clock_nanosleep(CLOCK_MONOTONIC, TIMER_ABSTIME, &deadline, NULL);
    }
}
