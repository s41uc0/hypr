// hypr-wincap ID W H FPS: one window as raw bgr0 video on stdout, for casting a window that stays on the desktop
// (cast.py; wf-recorder only records screens). ID is hyprland's stableId (ext-foreign-toplevel identifier). The
// window is scaled into a fixed W x H picture with black bars, so it can be resized while it is cast. Ends when the
// window closes. cast.sh builds it on first use.
#define _GNU_SOURCE
#include <errno.h>
#include <poll.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <time.h>
#include <unistd.h>
#include <wayland-client.h>
#include "ext-foreign-toplevel-list-v1-client-protocol.h"
#include "ext-image-capture-source-v1-client-protocol.h"
#include "ext-image-copy-capture-v1-client-protocol.h"

static struct wl_shm *shm;
static struct ext_foreign_toplevel_list_v1 *list;
static struct ext_foreign_toplevel_image_capture_source_manager_v1 *sources;
static struct ext_image_copy_capture_manager_v1 *copier;
static struct ext_foreign_toplevel_handle_v1 *target;
static const char *want;
static struct ext_image_copy_capture_session_v1 *session;
static struct ext_image_copy_capture_frame_v1 *frame;   // the capture in flight
static struct wl_buffer *buffer;
static uint32_t *pixels, *canvas, width, height, new_w, new_h, format = ~0u;
static size_t size;
static int W, H, have, stale = 1;

// ---- the window
static void tl_closed(void *d, struct ext_foreign_toplevel_handle_v1 *h) {}
static void tl_done(void *d, struct ext_foreign_toplevel_handle_v1 *h) {}
static void tl_str(void *d, struct ext_foreign_toplevel_handle_v1 *h, const char *s) {}
static void tl_id(void *d, struct ext_foreign_toplevel_handle_v1 *h, const char *s) { if (!strcmp(s, want)) target = h; }
static const struct ext_foreign_toplevel_handle_v1_listener tl_listener = { tl_closed, tl_done, tl_str, tl_str, tl_id };
static void list_toplevel(void *d, struct ext_foreign_toplevel_list_v1 *l, struct ext_foreign_toplevel_handle_v1 *h) {
    ext_foreign_toplevel_handle_v1_add_listener(h, &tl_listener, NULL);
}
static void list_finished(void *d, struct ext_foreign_toplevel_list_v1 *l) {}
static const struct ext_foreign_toplevel_list_v1_listener list_listener = { list_toplevel, list_finished };

static void global(void *d, struct wl_registry *r, uint32_t name, const char *i, uint32_t v) {
    if (!strcmp(i, wl_shm_interface.name)) shm = wl_registry_bind(r, name, &wl_shm_interface, 1);
    else if (!strcmp(i, ext_foreign_toplevel_list_v1_interface.name)) {
        list = wl_registry_bind(r, name, &ext_foreign_toplevel_list_v1_interface, 1);
        ext_foreign_toplevel_list_v1_add_listener(list, &list_listener, NULL);
    } else if (!strcmp(i, ext_foreign_toplevel_image_capture_source_manager_v1_interface.name))
        sources = wl_registry_bind(r, name, &ext_foreign_toplevel_image_capture_source_manager_v1_interface, 1);
    else if (!strcmp(i, ext_image_copy_capture_manager_v1_interface.name))
        copier = wl_registry_bind(r, name, &ext_image_copy_capture_manager_v1_interface, 1);
}
static void global_remove(void *d, struct wl_registry *r, uint32_t name) {}
static const struct wl_registry_listener registry_listener = { global, global_remove };

// ---- the session: what buffer it wants
static void s_size(void *d, struct ext_image_copy_capture_session_v1 *s, uint32_t w, uint32_t h) { new_w = w; new_h = h; }
static void s_format(void *d, struct ext_image_copy_capture_session_v1 *s, uint32_t f) {
    int rgb = f == WL_SHM_FORMAT_XRGB8888 || f == WL_SHM_FORMAT_ARGB8888;
    int bgr = f == WL_SHM_FORMAT_XBGR8888 || f == WL_SHM_FORMAT_ABGR8888;
    if (rgb || (bgr && format == ~0u)) format = f;
}
static void s_device(void *d, struct ext_image_copy_capture_session_v1 *s, struct wl_array *a) {}
static void s_dmabuf(void *d, struct ext_image_copy_capture_session_v1 *s, uint32_t f, struct wl_array *a) {}
static void s_done(void *d, struct ext_image_copy_capture_session_v1 *s) { stale = 1; }
static void s_stopped(void *d, struct ext_image_copy_capture_session_v1 *s) { exit(0); }
static const struct ext_image_copy_capture_session_v1_listener session_listener = { s_size, s_format, s_device, s_dmabuf, s_done, s_stopped };

static void allocate(void) {
    if (format == ~0u) { fprintf(stderr, "error: no usable pixel format\n"); exit(1); }
    if (buffer) { wl_buffer_destroy(buffer); munmap(pixels, size); }
    width = new_w; height = new_h; size = (size_t)width * height * 4;
    int fd = memfd_create("wincap", MFD_CLOEXEC);
    if (fd < 0 || ftruncate(fd, size) < 0) { perror("error: shm"); exit(1); }
    pixels = mmap(NULL, size, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
    if (pixels == MAP_FAILED) { perror("error: mmap"); exit(1); }
    struct wl_shm_pool *pool = wl_shm_create_pool(shm, fd, size);
    buffer = wl_shm_pool_create_buffer(pool, 0, width, height, width * 4, format);
    wl_shm_pool_destroy(pool);
    close(fd);
    stale = 0;
}

// the captured picture into the canvas: bilinear, centred, black around it
static void scale(void) {
    double k = (double)W / width < (double)H / height ? (double)W / width : (double)H / height;
    int w = width * k + 0.5, h = height * k + 0.5;
    if (w > W) w = W;
    if (h > H) h = H;
    int swap = format == WL_SHM_FORMAT_XBGR8888 || format == WL_SHM_FORMAT_ABGR8888;
    uint32_t sx = ((uint64_t)width << 16) / w, sy = ((uint64_t)height << 16) / h;
    memset(canvas, 0, (size_t)W * H * 4);
    for (int y = 0; y < h; y++) {
        uint32_t fy = y * sy, y0 = fy >> 16, y1 = y0 + 1 < height ? y0 + 1 : y0, wy = (fy >> 8) & 255;
        const uint32_t *a = pixels + (size_t)y0 * width, *b = pixels + (size_t)y1 * width;
        uint32_t *out = canvas + (size_t)((H - h) / 2 + y) * W + (W - w) / 2;
        for (int x = 0; x < w; x++) {
            uint32_t fx = x * sx, x0 = fx >> 16, x1 = x0 + 1 < width ? x0 + 1 : x0, wx = (fx >> 8) & 255;
#define MIX(p, q, t) ((((((p) & 0xff00ff) * (256 - (t)) + ((q) & 0xff00ff) * (t)) >> 8) & 0xff00ff) | \
                      (((((p) & 0x00ff00) * (256 - (t)) + ((q) & 0x00ff00) * (t)) >> 8) & 0x00ff00))
            uint32_t top = MIX(a[x0], a[x1], wx), bottom = MIX(b[x0], b[x1], wx), p = MIX(top, bottom, wy);
            out[x] = swap ? ((p & 0xff) << 16) | (p & 0xff00) | (p >> 16) : p;
        }
    }
}

static void f_transform(void *d, struct ext_image_copy_capture_frame_v1 *f, uint32_t t) {}
static void f_damage(void *d, struct ext_image_copy_capture_frame_v1 *f, int32_t x, int32_t y, int32_t w, int32_t h) {}
static void f_time(void *d, struct ext_image_copy_capture_frame_v1 *f, uint32_t a, uint32_t b, uint32_t c) {}
static void f_ready(void *d, struct ext_image_copy_capture_frame_v1 *f) {
    scale(); have = 1;
    ext_image_copy_capture_frame_v1_destroy(f); frame = NULL;
}
static void f_failed(void *d, struct ext_image_copy_capture_frame_v1 *f, uint32_t reason) {
    if (reason == EXT_IMAGE_COPY_CAPTURE_FRAME_V1_FAILURE_REASON_STOPPED) exit(0);
    ext_image_copy_capture_frame_v1_destroy(f); frame = NULL;   // the next tick tries again
}
static const struct ext_image_copy_capture_frame_v1_listener frame_listener = { f_transform, f_damage, f_time, f_ready, f_failed };

static void capture(void) {
    if (frame || !new_w || !new_h) return;
    if (stale) allocate();
    frame = ext_image_copy_capture_session_v1_create_frame(session);
    ext_image_copy_capture_frame_v1_add_listener(frame, &frame_listener, NULL);
    ext_image_copy_capture_frame_v1_attach_buffer(frame, buffer);
    ext_image_copy_capture_frame_v1_damage_buffer(frame, 0, 0, width, height);
    ext_image_copy_capture_frame_v1_capture(frame);
}

static int64_t now(void) {
    struct timespec t;
    clock_gettime(CLOCK_MONOTONIC, &t);
    return t.tv_sec * 1000000000LL + t.tv_nsec;
}

int main(int argc, char **argv) {
    if (argc != 5) { fprintf(stderr, "usage: hypr-wincap ID W H FPS\n"); return 2; }
    want = argv[1]; W = atoi(argv[2]); H = atoi(argv[3]);
    int64_t step = 1000000000LL / atoi(argv[4]);
    struct wl_display *display = wl_display_connect(NULL);
    if (!display) { fprintf(stderr, "error: no wayland display\n"); return 1; }
    wl_registry_add_listener(wl_display_get_registry(display), &registry_listener, NULL);
    for (int i = 0; i < 3; i++) wl_display_roundtrip(display);
    if (!shm || !list || !sources || !copier) { fprintf(stderr, "error: the compositor cannot capture windows\n"); return 1; }
    if (!target) { fprintf(stderr, "error: no window %s\n", want); return 1; }
    struct ext_image_capture_source_v1 *source = ext_foreign_toplevel_image_capture_source_manager_v1_create_source(sources, target);
    session = ext_image_copy_capture_manager_v1_create_session(copier, source, 0);
    ext_image_copy_capture_session_v1_add_listener(session, &session_listener, NULL);
    canvas = calloc((size_t)W * H, 4);
    wl_display_roundtrip(display);

    int64_t next = now();
    for (;;) {
        while (wl_display_prepare_read(display) != 0) wl_display_dispatch_pending(display);
        wl_display_flush(display);
        int64_t left = (next - now()) / 1000000;
        struct pollfd p = { wl_display_get_fd(display), POLLIN, 0 };
        if (poll(&p, 1, left > 0 ? left : 0) > 0) wl_display_read_events(display);
        else wl_display_cancel_read(display);
        if (wl_display_dispatch_pending(display) < 0 || wl_display_get_error(display)) return 1;
        if (now() < next) continue;
        // a frame every tick, also while the window stands still (else the TV keeps loading)
        next += step;
        if (next < now()) next = now() + step;
        capture();
        if (!have) continue;
        const char *out = (const char *)canvas;
        for (size_t done = 0, total = (size_t)W * H * 4; done < total;) {
            ssize_t n = write(1, out + done, total - done);
            if (n < 0 && errno == EINTR) continue;
            if (n <= 0) return 0;
            done += n;
        }
    }
}
