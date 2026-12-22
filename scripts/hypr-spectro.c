// hypr-spectro: the spectrogram of the bar. A small Wayland client of its own: it listens to the
// default output (pw-record), runs a multi resolution FFT, keeps the history of the last seconds,
// and draws it into a layer-shell surface over the top strip of the screen, every frame of the
// monitor, scrolling continuously. The shell (Quickshell) does none of this work; it only starts
// the program and listens to the words it prints:
//   ready the surface is mapped (it exists from the start, empty; the shell creates the bar text only
//         after this, so the text is stacked above it)
//   on    sound started: the picture starts to show (the bar darkens and makes room for it)
//   off   it has been quiet and the picture has scrolled out of view: the surface is empty again
// The shell tells it on stdin when to listen to the audio: "listen 1" / "listen 0" (it listens
// only while a player plays, and until the picture is gone).
//
// The picture: one column per physical pixel, log frequency from 30 Hz (left) to 16 kHz (right);
// time runs down: the newest at the top, scrolling away and fading out towards the bottom edge;
// loudness is the colour (clear, blue, pink, orange, near white).
//
// The analysis: three FFTs with the window each range needs: 16384 points (2.9 Hz bins) for the
// bass, 4096 for the mids, 2048 for the highs; a row every 512 samples (94 per second); columns
// narrower than a bin are interpolated (cubic), wider ones take the loudest bin; a tilt of
// 4.5 dB per octave so the treble shows. Frames are drawn from the history with the time of the
// screen, so the motion is smooth at any refresh rate.
//
// Usage: hypr-spectro [--output NAME] [--scale F] [--height PX] [--seconds S]
//                     [--layer top|bottom] [--stdin]
// --height is in logical pixels, --scale the output's scale (the buffer is made in physical
// pixels), --seconds how long a row takes to scroll from top to bottom, --stdin reads mono
// float32 48 kHz audio from stdin instead of pw-record (for testing).
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <math.h>
#include <poll.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/prctl.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

#include <wayland-client.h>
#include "viewporter-client-protocol.h"
#include "wlr-layer-shell-unstable-v1-client-protocol.h"

#define RATE 48000
#define HOP 512
#define RING 16384
#define FMIN 30.0
#define FMAX 16000.0
#define RANGE_DB 58.0        // how many dB below the recent peak still show
#define REF_FLOOR_DB -50.0   // the reference never drops below this: silence stays clear
#define REF_DECAY_DB 10.0    // per second: quiet passages slowly get brighter
#define TILT_DB_OCT 4.5      // spectral tilt, dB per octave above 1 kHz (below: less)
#define SIGNAL_PEAK 0.0007f  // about -63 dBFS: anything above is sound
#define QUIET_SECS 1.2       // this long without sound, then the picture is left to scroll away
#define OPACITY 0.92

static const char *opt_output = NULL;
static double opt_scale = 1.0, opt_seconds = 2.0;
static int opt_height = 30, opt_stdin = 0;
static uint32_t opt_layer = ZWLR_LAYER_SHELL_V1_LAYER_TOP;

static double now_s(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return ts.tv_sec + ts.tv_nsec * 1e-9;
}
static const double hopdur = (double)HOP / RATE;

// ================================================================ FFT

typedef struct {
    int n;
    uint32_t *rev;
    float *tr, *ti, *win, *re, *im;
} Fft;

static void fft_init(Fft *f, int n) {
    int lg = 0;
    while ((1 << lg) < n) lg++;
    f->n = n;
    f->rev = malloc(n * sizeof *f->rev);
    f->tr = malloc(n / 2 * sizeof(float));
    f->ti = malloc(n / 2 * sizeof(float));
    f->win = malloc(n * sizeof(float));
    f->re = malloc(n * sizeof(float));
    f->im = malloc(n * sizeof(float));
    for (int i = 0; i < n; i++) {
        uint32_t r = 0;
        for (int b = 0; b < lg; b++) if (i & (1 << b)) r |= 1u << (lg - 1 - b);
        f->rev[i] = r;
        f->win[i] = 0.5f - 0.5f * cosf(2.0f * (float)M_PI * i / n);   // Hann
    }
    for (int k = 0; k < n / 2; k++) {
        f->tr[k] = cosf(2.0f * (float)M_PI * k / n);
        f->ti[k] = -sinf(2.0f * (float)M_PI * k / n);
    }
}

// x: n samples, oldest first; the spectrum is left in f->re / f->im
static void fft_run(Fft *f, const float *x) {
    int n = f->n;
    memset(f->im, 0, n * sizeof(float));
    for (int i = 0; i < n; i++) f->re[f->rev[i]] = x[i] * f->win[i];
    float *re = f->re, *im = f->im;
    for (int len = 2; len <= n; len <<= 1) {
        int half = len >> 1, step = n / len;
        for (int i = 0; i < n; i += len)
            for (int k = 0; k < half; k++) {
                float wr = f->tr[k * step], wi = f->ti[k * step];
                int a = i + k, b = a + half;
                float xr = re[b] * wr - im[b] * wi, xi = re[b] * wi + im[b] * wr;
                re[b] = re[a] - xr; im[b] = im[a] - xi;
                re[a] += xr; im[a] += xi;
            }
    }
}

// ================================================================ analysis

typedef struct {
    Fft f;
    int n, every, bmin, bmax;
    double flo, fhi;
    float *db;                       // dB per bin, from bmin to bmax
} Band;

// The ranges overlap: around each boundary (BOUNDARY below) two bands are blended, so there is
// no visible line where the analysis changes from one FFT size to the next.
static Band band[3] = {
    { .n = 16384, .flo = 30,   .fhi = 330,   .every = 2 },    // bass: fine in frequency
    { .n = 4096,  .flo = 130,  .fhi = 3200,  .every = 1 },
    { .n = 2048,  .flo = 1350, .fhi = 16600, .every = 1 },    // treble: fine in time
};
static const double BOUNDARY[2] = { 215.0, 2150.0 };
#define BLEND_OCT 0.45                                      // half the width of the blend, in octaves

// a column: its main band and edges in bins, and the neighbouring band blended in with weight w
typedef struct { uint8_t b, b2; float lo, hi, lo2, hi2, w, tilt; } Col;

static float ring[RING];
static size_t ring_pos;                // next write
static unsigned hopcount;
static uint8_t curve[1024];            // loudness 0..1 -> 0..255, a little contrast
static int W, H;                       // buffer size in pixels (= columns, = rows on screen)
static Col *cols;
static float *vals;
static int NROWS;                      // rows of history
static uint8_t *hist;                  // NROWS x W, loudness; `head` is the newest row
static int head;
static double last_row_ts;
static double ref_db = REF_FLOOR_DB;
static uint16_t *acc;
static uint32_t *rowlut;               // H x 256: loudness -> premultiplied ARGB, with the fade of the row
static uint16_t recip[64];

static void dsp_init(void) {
    for (int b = 0; b < 3; b++) {
        fft_init(&band[b].f, band[b].n);
        double bw = (double)RATE / band[b].n;
        band[b].bmin = (int)floor(band[b].flo / bw) - 3;
        band[b].bmax = (int)ceil(band[b].fhi / bw) + 3;
        if (band[b].bmin < 1) band[b].bmin = 1;
        if (band[b].bmax > band[b].n / 2 - 2) band[b].bmax = band[b].n / 2 - 2;
        band[b].db = calloc(band[b].bmax - band[b].bmin + 1, sizeof(float));
    }
    for (int i = 0; i < 1024; i++) curve[i] = (uint8_t)(pow(i / 1023.0, 1.25) * 255.0 + 0.5);
    for (int i = 1; i < 64; i++) recip[i] = 65536 / i;
}

// [loudness, r, g, b, alpha]
static const double heat[][5] = {
    {0.00, 94, 129, 172, 0.00}, {0.18, 94, 129, 172, 0.30}, {0.45, 129, 161, 193, 0.70},
    {0.62, 180, 142, 173, 0.88}, {0.82, 208, 135, 112, 0.96}, {1.00, 245, 230, 200, 1.00},
};
#define NHEAT ((int)(sizeof heat / sizeof heat[0]))

// everything that depends on the size of the picture
static void setup_geometry(int w, int h) {
    W = w; H = h;
    free(cols); free(vals); free(hist); free(acc); free(rowlut);
    cols = malloc(W * sizeof *cols);
    vals = malloc(W * sizeof *vals);
    acc = malloc(W * sizeof *acc);
    NROWS = (int)(opt_seconds / hopdur) + 16;
    hist = calloc((size_t)NROWS * W, 1);
    head = 0;
    double ratio = FMAX / FMIN;
    for (int x = 0; x < W; x++) {
        double f = FMIN * pow(ratio, (double)x / (W - 1));
        int b = f < BOUNDARY[0] ? 0 : f < BOUNDARY[1] ? 1 : 2;
        double flo = FMIN * pow(ratio, (x - 0.5) / (W - 1)), fhi = FMIN * pow(ratio, (x + 0.5) / (W - 1));
        cols[x].b = b;
        cols[x].lo = flo * band[b].n / RATE;
        cols[x].hi = fhi * band[b].n / RATE;
        // near a boundary: the band on the other side is blended in, up to half and half on the line
        cols[x].b2 = b;
        cols[x].w = 0;
        for (int i = 0; i < 2; i++) {
            double d = fabs(log2(f / BOUNDARY[i]));
            if (d >= BLEND_OCT) continue;
            double t = d / BLEND_OCT;
            cols[x].b2 = (f < BOUNDARY[i]) ? i + 1 : i;
            cols[x].w = (float)(0.5 * (1.0 - t * t * (3.0 - 2.0 * t)));     // smoothstep
            cols[x].lo2 = flo * band[cols[x].b2].n / RATE;
            cols[x].hi2 = fhi * band[cols[x].b2].n / RATE;
        }
        cols[x].tilt = (float)(TILT_DB_OCT * log2(f / 1000.0));
        if (f < 1000) cols[x].tilt *= 0.5f;
    }
    // colour of every loudness, at every row: the fade with age is in the table
    rowlut = malloc((size_t)H * 256 * sizeof *rowlut);
    for (int y = 0; y < H; y++) {
        double fade = 1.0 - (y + 0.5) / H;
        fade = fade * fade * OPACITY;
        for (int n = 0; n < 256; n++) {
            double v = n / 255.0;
            int i = 1;
            while (i < NHEAT - 1 && v > heat[i][0]) i++;
            double t = (v - heat[i - 1][0]) / (heat[i][0] - heat[i - 1][0]);
            t = t < 0 ? 0 : t > 1 ? 1 : t;
            double c[4];
            for (int k = 0; k < 4; k++) c[k] = heat[i - 1][k + 1] + (heat[i][k + 1] - heat[i - 1][k + 1]) * t;
            int a = (int)(c[3] * 255.0 * fade + 0.5);
            rowlut[y * 256 + n] = ((uint32_t)a << 24)
                | ((uint32_t)(c[0] * a / 255.0 + 0.5) << 16)
                | ((uint32_t)(c[1] * a / 255.0 + 0.5) << 8)
                | (uint32_t)(c[2] * a / 255.0 + 0.5);
        }
    }
}

static void extract(int n, float *out) {         // the last n samples, oldest first
    size_t start = (ring_pos + RING - n) % RING;
    size_t first = RING - start < (size_t)n ? RING - start : (size_t)n;
    memcpy(out, ring + start, first * sizeof(float));
    if (first < (size_t)n) memcpy(out + first, ring, (n - first) * sizeof(float));
}

static float band_db(const Band *b, float clo, float chi) {
    if (chi - clo < 1.0f) {                        // narrower than a bin: Catmull-Rom
        float m = 0.5f * (clo + chi);
        int i = (int)floorf(m);
        float t = m - i;
        const float *p = b->db + (i - b->bmin);
        return p[0] + 0.5f * t * (p[1] - p[-1] + t * (2 * p[-1] - 5 * p[0] + 4 * p[1] - p[2]
                                                       + t * (3 * (p[0] - p[1]) + p[2] - p[-1])));
    }
    float v = -200.0f;                             // wider: the loudest bin in it
    int lo = (int)ceilf(clo), hi = (int)floorf(chi);
    for (int k = lo; k <= hi; k++) { float d = b->db[k - b->bmin]; if (d > v) v = d; }
    return v;
}

static float col_db(const Col *c) {
    float v = band_db(&band[c->b], c->lo, c->hi);
    if (c->w > 0) v = (1.0f - c->w) * v + c->w * band_db(&band[c->b2], c->lo2, c->hi2);
    return v;
}

static float tmp[RING];

// the spectrum of the last samples into the newest row
static void analyse_row(uint8_t *row) {
    for (int bi = 0; bi < 3; bi++) {
        Band *b = &band[bi];
        if (hopcount % b->every) continue;
        extract(b->n, tmp);
        fft_run(&b->f, tmp);
        // Scaled by 1/sqrt(n), so broadband sound reads the same in every FFT size (scaled by 1/n, as
        // for a pure tone, the bass would read 6 to 9 dB lower than the treble: a step at the
        // boundary). The constant keeps the 2048 point FFT at the amplitude of a sine.
        float s = 4.0f / (sqrtf((float)b->n) * 45.2548f);
        for (int k = b->bmin; k <= b->bmax; k++) {
            float r = b->f.re[k], i = b->f.im[k];
            b->db[k - b->bmin] = 20.0f * log10f(sqrtf(r * r + i * i) * s + 1e-9f);
        }
    }
    hopcount++;
    float peak = -200.0f;
    for (int x = 0; x < W; x++) {
        float v = col_db(&cols[x]) + cols[x].tilt;
        vals[x] = v;
        if (v > peak) peak = v;
    }
    ref_db -= REF_DECAY_DB * hopdur;
    if (peak > ref_db) ref_db = peak;
    if (ref_db < REF_FLOOR_DB) ref_db = REF_FLOOR_DB;
    float lo = (float)(ref_db - RANGE_DB), inv = 1.0f / (float)RANGE_DB;
    for (int x = 0; x < W; x++) {
        float t = (vals[x] - lo) * inv;
        t = t < 0 ? 0 : t > 1 ? 1 : t;
        row[x] = curve[(int)(t * 1023.0f)];
    }
}

static void stamp_row(double t) {                 // when the newest row is from, on a steady clock
    double nx = last_row_ts + hopdur;
    if (t - nx > 4 * hopdur || nx - t > 6 * hopdur) nx = t;
    last_row_ts = nx;
}

static void push_row(int silent, double t) {
    head = (head + 1) % NROWS;
    uint8_t *row = hist + (size_t)head * W;
    if (silent) memset(row, 0, W); else analyse_row(row);
    stamp_row(t);
}

// ================================================================ drawing

static void render(uint32_t *px, double t) {
    double ar0 = (t - last_row_ts) / hopdur;
    if (ar0 < 0) ar0 = 0;
    double rows_per_px = opt_seconds / H / hopdur;     // history rows that scroll by per pixel
    for (int y = 0; y < H; y++) {
        // the history rows k (0 = newest) whose age falls in this pixel row
        int k0 = (int)ceil(y * rows_per_px - ar0), k1 = (int)ceil((y + 1) * rows_per_px - ar0) - 1;
        if (k0 < 0) k0 = 0;
        if (k1 < k0) k1 = k0;
        if (k1 > NROWS - 2) k1 = NROWS - 2;
        const uint32_t *lut = rowlut + (size_t)y * 256;
        uint32_t *out = px + (size_t)y * W;
        if (k0 > k1) { memset(out, 0, (size_t)W * 4); continue; }
        int n = k1 - k0 + 1;
        if (n == 1) {
            const uint8_t *r = hist + (size_t)((head - k0 + NROWS) % NROWS) * W;
            for (int x = 0; x < W; x++) out[x] = lut[r[x]];
        } else {
            memset(acc, 0, (size_t)W * sizeof *acc);
            for (int k = k0; k <= k1; k++) {
                const uint8_t *r = hist + (size_t)((head - k + NROWS) % NROWS) * W;
                for (int x = 0; x < W; x++) acc[x] += r[x];
            }
            uint32_t rc = recip[n];
            for (int x = 0; x < W; x++) out[x] = lut[(acc[x] * rc) >> 16];
        }
    }
}

// ================================================================ wayland

static struct wl_display *dpy;
static struct wl_compositor *comp;
static struct wl_shm *shm;
static struct zwlr_layer_shell_v1 *lshell;
static struct wp_viewporter *vporter;
static struct { struct wl_output *o; char name[64]; } outs[8];
static int nouts;

typedef struct { struct wl_buffer *b; uint32_t *data; int busy; } Buf;
static struct {
    struct wl_surface *surf;
    struct zwlr_layer_surface_v1 *ls;
    struct wp_viewport *vp;
    struct wl_callback *cb;
    Buf buf[2];
    void *map; size_t maplen;
    int lw, lh, configured;
} S;

static void out_geometry(void *d, struct wl_output *o, int32_t x, int32_t y, int32_t pw, int32_t ph, int32_t sp, const char *mk, const char *md, int32_t tr) {}
static void out_mode(void *d, struct wl_output *o, uint32_t f, int32_t w, int32_t h, int32_t r) {}
static void out_done(void *d, struct wl_output *o) {}
static void out_scale(void *d, struct wl_output *o, int32_t f) {}
static void out_name(void *d, struct wl_output *o, const char *name) {
    snprintf(outs[(intptr_t)d].name, sizeof outs[0].name, "%s", name);
}
static void out_desc(void *d, struct wl_output *o, const char *name) {}
static const struct wl_output_listener out_listener = { out_geometry, out_mode, out_done, out_scale, out_name, out_desc };

static void reg_global(void *d, struct wl_registry *r, uint32_t name, const char *iface, uint32_t ver) {
    if (!strcmp(iface, wl_compositor_interface.name)) comp = wl_registry_bind(r, name, &wl_compositor_interface, ver < 4 ? ver : 4);
    else if (!strcmp(iface, wl_shm_interface.name)) shm = wl_registry_bind(r, name, &wl_shm_interface, 1);
    else if (!strcmp(iface, zwlr_layer_shell_v1_interface.name)) lshell = wl_registry_bind(r, name, &zwlr_layer_shell_v1_interface, ver < 4 ? ver : 4);
    else if (!strcmp(iface, wp_viewporter_interface.name)) vporter = wl_registry_bind(r, name, &wp_viewporter_interface, 1);
    else if (!strcmp(iface, wl_output_interface.name) && nouts < 8) {
        outs[nouts].o = wl_registry_bind(r, name, &wl_output_interface, ver < 4 ? ver : 4);
        if (ver >= 4) wl_output_add_listener(outs[nouts].o, &out_listener, (void *)(intptr_t)nouts);
        nouts++;
    }
}
static void reg_remove(void *d, struct wl_registry *r, uint32_t name) {}
static const struct wl_registry_listener reg_listener = { reg_global, reg_remove };

static void buf_release(void *d, struct wl_buffer *b) { ((Buf *)d)->busy = 0; }
static const struct wl_buffer_listener buf_listener = { buf_release };

static void free_buffers(void) {
    for (int i = 0; i < 2; i++) if (S.buf[i].b) { wl_buffer_destroy(S.buf[i].b); S.buf[i].b = NULL; }
    if (S.map) { munmap(S.map, S.maplen); S.map = NULL; }
}

static int make_buffers(int w, int h) {
    free_buffers();
    size_t stride = (size_t)w * 4, size = stride * h;
    int fd = memfd_create("hypr-spectro", MFD_CLOEXEC);
    if (fd < 0 || ftruncate(fd, size * 2)) return -1;
    S.map = mmap(NULL, size * 2, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
    S.maplen = size * 2;
    if (S.map == MAP_FAILED) { S.map = NULL; close(fd); return -1; }
    struct wl_shm_pool *pool = wl_shm_create_pool(shm, fd, size * 2);
    for (int i = 0; i < 2; i++) {
        S.buf[i].b = wl_shm_pool_create_buffer(pool, i * size, w, h, stride, WL_SHM_FORMAT_ARGB8888);
        S.buf[i].data = (uint32_t *)((char *)S.map + i * size);
        S.buf[i].busy = 0;
        wl_buffer_add_listener(S.buf[i].b, &buf_listener, &S.buf[i]);
    }
    wl_shm_pool_destroy(pool);
    close(fd);
    return 0;
}

static int on;                                  // sound is (or was just) playing: the surface exists

static void try_draw(void);
static void frame_done(void *d, struct wl_callback *cb, uint32_t t) {
    wl_callback_destroy(cb);
    S.cb = NULL;
    try_draw();
}
static const struct wl_callback_listener frame_listener = { frame_done };

static void try_draw(void) {
    if (!on || !S.configured || S.cb || !S.surf) return;
    Buf *b = !S.buf[0].busy ? &S.buf[0] : !S.buf[1].busy ? &S.buf[1] : NULL;
    if (!b) return;                             // both still with the compositor: next callback
    render(b->data, now_s());
    b->busy = 1;
    wl_surface_attach(S.surf, b->b, 0, 0);
    wl_surface_damage_buffer(S.surf, 0, 0, W, H);
    S.cb = wl_surface_frame(S.surf);
    wl_callback_add_listener(S.cb, &frame_listener, NULL);
    wl_surface_commit(S.surf);
}

static int need_surface, ready_sent, clear_pending;

static void mark_ready(void) {                   // the surface is mapped: the shell may stack the bar text above it
    if (ready_sent) return;
    ready_sent = 1;
    puts("ready");
    fflush(stdout);
}

// A fully clear picture: what the surface shows while there is nothing to show. The surface stays
// mapped (so its place in the stacking order stays), it just has nothing on it.
static int draw_clear(void) {
    if (!S.configured || !S.surf) return 0;
    Buf *b = !S.buf[0].busy ? &S.buf[0] : !S.buf[1].busy ? &S.buf[1] : NULL;
    if (!b) return 0;
    memset(b->data, 0, (size_t)W * H * 4);
    b->busy = 1;
    wl_surface_attach(S.surf, b->b, 0, 0);
    wl_surface_damage_buffer(S.surf, 0, 0, W, H);
    wl_surface_commit(S.surf);
    mark_ready();
    return 1;
}

static void ls_configure(void *d, struct zwlr_layer_surface_v1 *l, uint32_t serial, uint32_t w, uint32_t h) {
    zwlr_layer_surface_v1_ack_configure(l, serial);
    int lw = w ? (int)w : 1280, lh = h ? (int)h : opt_height;
    int pw = vporter ? (int)lround(lw * opt_scale) : lw, ph = vporter ? (int)lround(lh * opt_scale) : lh;
    if (!S.configured || lw != S.lw || lh != S.lh) {
        S.lw = lw; S.lh = lh;
        if (make_buffers(pw, ph)) { fprintf(stderr, "hypr-spectro: no shm buffers\n"); exit(1); }
        setup_geometry(pw, ph);
        if (S.vp) wp_viewport_set_destination(S.vp, lw, lh);
    }
    S.configured = 1;
    if (on) { try_draw(); mark_ready(); } else clear_pending = 1;
}
static void ls_closed(void *d, struct zwlr_layer_surface_v1 *l) { S.configured = 0; need_surface = 1; }
static const struct zwlr_layer_surface_v1_listener ls_listener = { ls_configure, ls_closed };

static void surface_create(void) {
    struct wl_output *out = NULL;
    if (opt_output) for (int i = 0; i < nouts; i++) if (!strcmp(outs[i].name, opt_output)) out = outs[i].o;
    S.surf = wl_compositor_create_surface(comp);
    S.ls = zwlr_layer_shell_v1_get_layer_surface(lshell, S.surf, out, opt_layer, "hypr-spectro");
    zwlr_layer_surface_v1_add_listener(S.ls, &ls_listener, NULL);
    zwlr_layer_surface_v1_set_anchor(S.ls, ZWLR_LAYER_SURFACE_V1_ANCHOR_TOP | ZWLR_LAYER_SURFACE_V1_ANCHOR_LEFT | ZWLR_LAYER_SURFACE_V1_ANCHOR_RIGHT);
    zwlr_layer_surface_v1_set_size(S.ls, 0, opt_height);
    zwlr_layer_surface_v1_set_exclusive_zone(S.ls, -1);          // above nothing's reserved space
    zwlr_layer_surface_v1_set_keyboard_interactivity(S.ls, ZWLR_LAYER_SURFACE_V1_KEYBOARD_INTERACTIVITY_NONE);
    struct wl_region *empty = wl_compositor_create_region(comp);  // clicks go through
    wl_surface_set_input_region(S.surf, empty);
    wl_region_destroy(empty);
    if (vporter) S.vp = wp_viewporter_get_viewport(vporter, S.surf);
    S.configured = 0;
    wl_surface_commit(S.surf);
}

static void surface_destroy(void) {
    if (S.cb) { wl_callback_destroy(S.cb); S.cb = NULL; }
    if (S.vp) { wp_viewport_destroy(S.vp); S.vp = NULL; }
    if (S.ls) { zwlr_layer_surface_v1_destroy(S.ls); S.ls = NULL; }
    if (S.surf) { wl_surface_destroy(S.surf); S.surf = NULL; }
    free_buffers();
    S.configured = 0;
}

// ================================================================ audio and state

static int afd = -1, audio_eof, want_audio;
static pid_t apid;
static double last_signal, last_audio;
static float hopbuf[HOP];
static int hopn, quiet_hops;

static void audio_start(void) {
    hopn = 0;
    if (opt_stdin) afd = 0;
    else {
        int p[2];
        if (pipe(p)) { perror("pipe"); exit(1); }
        pid_t pid = fork();
        if (pid == 0) {
            prctl(PR_SET_PDEATHSIG, SIGKILL);        // gone when we are
            dup2(p[1], 1);
            close(p[0]); close(p[1]);
            execlp("pw-record", "pw-record", "--raw", "--rate", "48000", "--channels", "1", "--format", "f32",
                   "--latency", "20ms", "-P", "{ stream.capture.sink=true }", "-", (char *)NULL);
            _exit(127);
        }
        close(p[1]);
        apid = pid;
        afd = p[0];
    }
    fcntl(afd, F_SETFL, fcntl(afd, F_GETFL) | O_NONBLOCK);
}

// Listening to the output keeps it awake, so only while the shell wants us to (a player is playing)
// or while the picture is still there.
static void audio_stop(void) {
    if (afd < 0 || opt_stdin) return;
    close(afd);
    afd = -1;
    if (apid > 0) { kill(apid, SIGTERM); waitpid(apid, NULL, 0); apid = 0; }
    hopn = 0;
}

static void activate(double t) {
    on = 1;
    memset(ring, 0, sizeof ring);                    // (the sound that made us start is in the hops to come)
    ref_db = REF_FLOOR_DB;
    last_row_ts = t;
    quiet_hops = 0;
    puts("on");
    fflush(stdout);
    try_draw();
}

static void deactivate(void) {
    on = 0;
    if (hist) memset(hist, 0, (size_t)NROWS * W);
    clear_pending = 1;                               // the surface stays, with nothing on it
    puts("off");
    fflush(stdout);
}

// commands from the shell on stdin: "listen 1" / "listen 0"
static void read_commands(void) {
    static char line[64];
    static int n;
    char buf[64];
    ssize_t r = read(0, buf, sizeof buf);
    if (r == 0) exit(0);                             // the shell is gone
    for (ssize_t i = 0; i < r; i++) {
        if (buf[i] == '\n') {
            line[n] = 0;
            if (!strcmp(line, "listen 1")) want_audio = 1;
            else if (!strcmp(line, "listen 0")) want_audio = 0;
            n = 0;
        } else if (n < (int)sizeof line - 1) line[n++] = buf[i];
    }
}

static void on_hop(const float *s) {
    double t = now_s();
    float peak = 0;
    for (int i = 0; i < HOP; i++) {
        ring[ring_pos] = s[i];
        ring_pos = (ring_pos + 1) % RING;
        float a = fabsf(s[i]);
        if (a > peak) peak = a;
    }
    last_audio = t;
    int sig = peak > SIGNAL_PEAK;
    if (sig) { last_signal = t; quiet_hops = 0; } else quiet_hops++;
    if (!on) { if (sig) activate(t); else return; }
    if (!S.configured) return;                       // no picture yet: nothing to put the row in
    // once the whole ring is silent there is nothing left to analyse
    push_row(!sig && quiet_hops * HOP > RING, t);
}

static void audio_read(void) {
    static uint8_t rb[1 << 16];
    static size_t rn;
    ssize_t n = read(afd, rb + rn, sizeof rb - rn);
    if (n == 0) { audio_eof = 1; return; }
    if (n < 0) return;
    rn += n;
    size_t used = 0;
    while (rn - used >= sizeof(float)) {
        float v;
        memcpy(&v, rb + used, sizeof v);
        used += sizeof v;
        hopbuf[hopn++] = v;
        if (hopn == HOP) { on_hop(hopbuf); hopn = 0; }
    }
    memmove(rb, rb + used, rn - used);
    rn -= used;
}

static void parse(int argc, char **argv) {
    for (int i = 1; i < argc; i++) {
        if (!strcmp(argv[i], "--output") && i + 1 < argc) opt_output = argv[++i];
        else if (!strcmp(argv[i], "--scale") && i + 1 < argc) opt_scale = atof(argv[++i]);
        else if (!strcmp(argv[i], "--height") && i + 1 < argc) opt_height = atoi(argv[++i]);
        else if (!strcmp(argv[i], "--seconds") && i + 1 < argc) opt_seconds = atof(argv[++i]);
        else if (!strcmp(argv[i], "--layer") && i + 1 < argc) opt_layer = !strcmp(argv[++i], "bottom") ? ZWLR_LAYER_SHELL_V1_LAYER_BOTTOM : ZWLR_LAYER_SHELL_V1_LAYER_TOP;
        else if (!strcmp(argv[i], "--stdin")) opt_stdin = 1;
        else { fprintf(stderr, "usage: hypr-spectro [--output NAME] [--scale F] [--height PX] [--seconds S] [--layer top|bottom] [--stdin]\n"); exit(2); }
    }
    if (opt_scale < 0.5 || opt_scale > 4 || opt_height < 4 || opt_seconds < 0.3) exit(2);
}

int main(int argc, char **argv) {
    parse(argc, argv);
    prctl(PR_SET_PDEATHSIG, SIGTERM);                // gone with the shell that started us
    signal(SIGPIPE, SIG_IGN);
    setvbuf(stdout, NULL, _IOLBF, 0);
    dsp_init();

    dpy = wl_display_connect(NULL);
    if (!dpy) { fprintf(stderr, "hypr-spectro: no wayland display\n"); return 1; }
    struct wl_registry *reg = wl_display_get_registry(dpy);
    wl_registry_add_listener(reg, &reg_listener, NULL);
    wl_display_roundtrip(dpy);
    wl_display_roundtrip(dpy);                       // the names of the outputs
    if (!comp || !shm || !lshell) { fprintf(stderr, "hypr-spectro: the compositor lacks wl_shm or layer-shell\n"); return 1; }

    // The surface exists from the start and stays: its place in the stacking order (above the
    // bar's background, below the bar's text) is set by when it was mapped, so the shell waits for
    // our "ready" before it creates the bar.
    surface_create();
    last_signal = now_s();
    if (opt_stdin) { audio_start(); want_audio = 1; }
    for (;;) {
        double t = now_s();
        if (need_surface) { surface_destroy(); surface_create(); need_surface = 0; }
        if (!opt_stdin) {
            int need = want_audio || on;
            if (need && afd < 0) audio_start(); else if (!need && afd >= 0) audio_stop();
        }
        // the clock keeps the picture moving when no audio arrives (a suspended output sends nothing)
        if (on && S.configured && t - last_audio > 0.05)
            while (t - last_row_ts >= 1.5 * hopdur) { push_row(1, t); }
        if (on && t - last_signal > QUIET_SECS + opt_seconds + 0.3) deactivate();
        if (audio_eof && !on) break;                 // (only when testing with --stdin)
        if (!on && clear_pending && draw_clear()) clear_pending = 0;

        while (wl_display_prepare_read(dpy) != 0) wl_display_dispatch_pending(dpy);
        wl_display_flush(dpy);
        struct pollfd fds[3] = { { wl_display_get_fd(dpy), POLLIN, 0 },
                                 { afd >= 0 && !audio_eof ? afd : -1, POLLIN, 0 },
                                 { opt_stdin ? -1 : 0, POLLIN, 0 } };
        poll(fds, 3, on ? 8 : 250);
        if (fds[0].revents & POLLIN) wl_display_read_events(dpy); else wl_display_cancel_read(dpy);
        wl_display_dispatch_pending(dpy);
        if (fds[1].revents & (POLLIN | POLLHUP)) audio_read();
        if (fds[2].revents & (POLLIN | POLLHUP)) read_commands();
        try_draw();
    }
    return 0;
}
