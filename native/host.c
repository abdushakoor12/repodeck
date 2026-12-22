// [FLUTTER-RENDERER-HOST] Irreducible Apple GCD + C callback bridge for macos.m and ios.m (osprey#797).
// All FerroUI setup, viewport state, rendering, safe-area chrome, smoke logic and benchmarking run in Osprey.
#include "host.h"
#include <TargetConditionals.h>
#include <dispatch/dispatch.h>
#include <mach/mach_time.h>
#include <sys/resource.h>
#include <unistd.h>
#include <errno.h>
#include <fcntl.h>
#include <math.h>
#include <poll.h>
#include <spawn.h>
#include <sys/wait.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

// libproc.h ships only in the macOS SDK; libSystem exports this on iOS too.
int proc_pid_rusage(int pid, int flavor, rusage_info_t *buffer);

static bool runtime_ready;
static void (*finish)(int status);

static bool ensure_osprey(void) {
    if (!runtime_ready) runtime_ready = (osprey_main() == 0);
    return runtime_ready;
}

static void after(double seconds, dispatch_block_t block) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(seconds * NSEC_PER_SEC)), dispatch_get_main_queue(), block);
}

static FerroStatus render(__unused void *data, __unused FerroHandle object, int64_t context) {
    int64_t action = osprey_flosprey_ferroui_render(context);
    if (action > 0) after(action / 1000.0, ^{ osprey_flosprey_ferroui_benchMeasure(); });
    else if (action == -1) dispatch_async(dispatch_get_main_queue(), ^{ osprey_flosprey_ferroui_benchNext(); });
    else if (action == -2 && finish) finish(0);
    return FERRO_OK;
}

static void sync_text_focus(FerroHandle object) {
    static bool focused;
    bool requested = osprey_flosprey_ferroui_textFocus() != 0;
    if (focused == requested) return;
    const int64_t property = ferro_property_id("Focusable", -1);
    if (ferro_set_bool(object, property, requested) < 0) return;
    focused = requested && ferro_focus(object) >= 0;
}

static FerroStatus queue_keyboard(FerroHandle object, const char *value, bool text) {
    if (!value || !*value || osprey_flosprey_ferroui_textFocus() == 0) return FERRO_OK;
    char *copy = strdup(value);
    if (!copy) return FERRO_OK;
    dispatch_async(dispatch_get_main_queue(), ^{
        osprey_flosprey_ferroui_keyboard(text ? copy : "", text ? "" : copy);
        sync_text_focus(object);
        free(copy);
    });
    return 1;
}

static double hover_x, hover_y;

// OSPREY-REPODECK: the mouse wheel reaches the app as the key "wheel <x> <y> <pixels>", at the last pointer position.
static FerroStatus wheel(void) {
    double dy = ferro_event_value(FERRO_EVENT_WHEEL_PIXELS_Y);
    // A device without pixel deltas answers FERRO_NOT_SUPPORTED: use its lines instead.
    if (isnan(dy) || dy == 0 || dy == (double)FERRO_NOT_SUPPORTED) dy = ferro_event_value(FERRO_EVENT_WHEEL_Y) * 40.0;
    if (isnan(dy) || dy == 0 || dy == (double)FERRO_NOT_SUPPORTED) return FERRO_OK;
    char *copy = NULL;
    if (asprintf(&copy, "wheel %d %d %d", (int)hover_x, (int)hover_y, (int)dy) < 0) return FERRO_OK;
    dispatch_async(dispatch_get_main_queue(), ^{
        osprey_flosprey_ferroui_keyboard("", copy);
        free(copy);
    });
    return 1;
}

static FerroStatus text_input(__unused void *data, FerroHandle object, int32_t kind) {
    if (kind == FERRO_INPUT_WHEEL) return wheel();
    if (kind == FERRO_INPUT_TEXT) return queue_keyboard(object, ferro_event_text(), true);
    if (kind == FERRO_INPUT_LOST_FOCUS) return queue_keyboard(object, "Blur", false);
    return FERRO_OK;
}

static FerroStatus key_down(__unused void *data, FerroHandle object, int32_t kind,
                            __unused int64_t key, __unused int64_t modifiers) {
    if (kind != FERRO_KEY_DOWN) return FERRO_OK;
    const char *name = ferro_event_key();
    if (!name) return FERRO_OK;
    if (strcmp(name, "Return") && strcmp(name, "Enter") && strcmp(name, "Escape") &&
        strcmp(name, "Back") && strcmp(name, "Backspace") && strcmp(name, "BackSpace")) return FERRO_OK;
    return queue_keyboard(object, name, false);
}

static FerroStatus pointer(__unused void *data, FerroHandle object, int32_t kind, double x, double y,
                           __unused int64_t modifiers) {
    static double start_x, start_y;
    static bool down, dragged;
    hover_x = x;
    hover_y = y;
    if (kind == FERRO_POINTER_PRESSED) {
        start_x = x;
        start_y = y;
        down = true;
        dragged = false;
        return 1;
    }
    if (!down) return FERRO_OK;
    double dx = x - start_x, dy = y - start_y;
    bool moving = kind == FERRO_POINTER_MOVED;
    down = moving;
    dragged |= dx * dx + dy * dy >= 18 * 18;
    if (dragged) {
        double origin_x = start_x, origin_y = start_y;
        dispatch_async(dispatch_get_main_queue(), ^{ osprey_flosprey_ferroui_drag(origin_x, origin_y, dx, dy, moving); });
    }
    else if (!moving) dispatch_async(dispatch_get_main_queue(), ^{
        osprey_flosprey_ferroui_tap(x, y);
        sync_text_focus(object);
    });
    return 1;
}

bool host_start(const char *folder, double ratio, const char *home, const char *language) {
    (void)setenv("FLOSPREY_HOST_HOME", home, 0);
    if (language) (void)setenv("FLOSPREY_HOST_LANGUAGE", language, 0);
#if TARGET_OS_IOS
    (void)setenv("FLOSPREY_HOST_HAN_FONT", "PingFang SC", 0);
#endif
    return ensure_osprey() && osprey_flosprey_ferroui_start(folder, ratio) == 0;
}

void host_show(FerroHandle view) {
    int64_t cls = ferro_class_register("FlospreyView", -1, FERRO_BASE_CONTROL);
    ferro_class_on_render(cls, render);
    ferro_class_on_pointer(cls, pointer);
    ferro_class_on_input(cls, text_input);
    ferro_class_on_key(cls, key_down);
    ferro_class_set_text_input(cls, true);
    osprey_flosprey_ferroui_attach(view, cls);
}

void host_resize(double w, double h, double t) { osprey_flosprey_ferroui_resize(w, h, t); }

static void smoke(int64_t step, int64_t taps) {
    after(step == 0 ? 1.5 : 0.7, ^{
        int64_t more = osprey_flosprey_ferroui_smoke(step, taps);
        fflush(stdout);
        if (more > 0) smoke(step + 1, taps);
        else if (finish) finish(0);
    });
}

bool host_benchmarking(void) { return ensure_osprey() && osprey_flosprey_ferroui_benchmarking() != 0; }

void host_drive(const char *name, void (*done)(int status)) {
    finish = done;
    int64_t taps = osprey_flosprey_ferroui_smokeTaps(name);
    if (taps >= 0) smoke(0, taps);
    if (host_benchmarking()) osprey_flosprey_ferroui_benchStart();
}

// The Apple app ABI cannot pass FerroGradientStop or FerroBuffer by value.
void *host_stops(int64_t count) {
    return count >= 2 && count <= INT32_MAX ? calloc((size_t)count, sizeof(FerroGradientStop)) : NULL;
}

bool host_set_stop(void *stops, int64_t count, int64_t index, double offset, int64_t argb) {
    if (!stops || index < 0 || index >= count) return false;
    ((FerroGradientStop *)stops)[index] = (FerroGradientStop){ offset, argb };
    return true;
}

int64_t host_tint_bitmap(int64_t bitmap, int64_t argb, int32_t blend_mode) {
    FerroBuffer buf = { .layout = FERRO_BUFFER_LAYOUT };
    int64_t lock = ferro_buffer_lock((FerroHandle)bitmap, FERRO_BUFFER_READ_WRITE, &buf);
    if (lock <= 0) return bitmap;
    uint32_t ta = (uint32_t)((argb >> 24) & 0xFF), tr = (uint32_t)((argb >> 16) & 0xFF);
    uint32_t tg = (uint32_t)((argb >> 8) & 0xFF), tb = (uint32_t)(argb & 0xFF);
    bool bgra = buf.format == FERRO_PIXEL_BGRA8888, premul = buf.alpha == FERRO_ALPHA_PREMUL;
    for (int32_t y = 0; y < buf.height; y++) {
        uint8_t *row = (uint8_t *)buf.data + (size_t)y * (size_t)buf.stride;
        for (int32_t x = 0; x < buf.width; x++) {
            uint8_t *p = row + (size_t)x * 4;
            uint32_t a = p[3], out_a = (ta * a + 127) / 255;
            uint32_t r = bgra ? p[2] : p[0], g = p[1], b = bgra ? p[0] : p[2];
            uint32_t out_r = blend_mode == 1 ? (((r * tr + 127) / 255) * ta + 127) / 255 : (premul ? (tr * out_a + 127) / 255 : tr);
            uint32_t out_g = blend_mode == 1 ? (((g * tg + 127) / 255) * ta + 127) / 255 : (premul ? (tg * out_a + 127) / 255 : tg);
            uint32_t out_b = blend_mode == 1 ? (((b * tb + 127) / 255) * ta + 127) / 255 : (premul ? (tb * out_a + 127) / 255 : tb);
            p[0] = (uint8_t)(bgra ? out_b : out_r); p[1] = (uint8_t)out_g;
            p[2] = (uint8_t)(bgra ? out_r : out_b); p[3] = (uint8_t)out_a;
        }
    }
    ferro_buffer_release(lock);
    return bitmap;
}

// [FLUTTER-BENCH] The kernel's own record of this process, read the same way on macOS and iOS.
static bool usage(struct rusage_info_v4 *info) {
    return proc_pid_rusage(getpid(), RUSAGE_INFO_V4, (rusage_info_t *)info) == 0;
}

int64_t host_peak_footprint(void) {
    struct rusage_info_v4 info;
    return usage(&info) ? (int64_t)info.ri_lifetime_max_phys_footprint : -1;
}

int64_t host_since_launch_ns(void) {
    struct rusage_info_v4 info;
    mach_timebase_info_data_t base;
    if (!usage(&info) || mach_timebase_info(&base) != KERN_SUCCESS) return -1;
    return (int64_t)((mach_absolute_time() - info.ri_proc_start_abstime) * base.numer / base.denom);
}

// OSPREY-REPODECK: runs `/bin/sh -c command` with no stdin and returns "<exit code>\n<stderr bytes>\n<stderr><stdout>".
// Several results stay valid at once: the oldest of a ring of buffers is freed first.
static char *run_ring[16];
static unsigned run_next;

static void read_all(int fd, char **data, size_t *size, size_t *cap) {
    char chunk[65536];
    ssize_t n = read(fd, chunk, sizeof chunk);
    if (n <= 0) return;
    if (*size + (size_t)n + 1 > *cap) {
        *cap = (*size + (size_t)n + 1) * 2;
        *data = realloc(*data, *cap);
    }
    memcpy(*data + *size, chunk, (size_t)n);
    *size += (size_t)n;
}

const char *host_run(const char *command) {
    extern char **environ;
    int out[2], err[2];
    if (pipe(out) != 0) return "-1\n0\n";
    if (pipe(err) != 0) { close(out[0]); close(out[1]); return "-1\n0\n"; }
    posix_spawn_file_actions_t actions;
    posix_spawn_file_actions_init(&actions);
    posix_spawn_file_actions_addopen(&actions, 0, "/dev/null", O_RDONLY, 0);
    posix_spawn_file_actions_adddup2(&actions, out[1], 1);
    posix_spawn_file_actions_adddup2(&actions, err[1], 2);
    posix_spawn_file_actions_addclose(&actions, out[0]);
    posix_spawn_file_actions_addclose(&actions, err[0]);
    char *argv[] = { "/bin/sh", "-c", (char *)command, NULL };
    pid_t pid;
    int started = posix_spawn(&pid, "/bin/sh", &actions, NULL, argv, environ);
    posix_spawn_file_actions_destroy(&actions);
    close(out[1]);
    close(err[1]);
    char *outData = malloc(1), *errData = malloc(1);
    size_t outSize = 0, outCap = 1, errSize = 0, errCap = 1;
    int status = -1;
    if (started == 0) {
        struct pollfd fds[2] = { { out[0], POLLIN, 0 }, { err[0], POLLIN, 0 } };
        int open_fds = 2;
        while (open_fds > 0) {
            if (poll(fds, 2, -1) < 0 && errno != EINTR) break;
            for (int i = 0; i < 2; i++) {
                if (fds[i].fd < 0 || !(fds[i].revents & (POLLIN | POLLHUP | POLLERR))) continue;
                size_t before = i == 0 ? outSize : errSize;
                if (i == 0) read_all(fds[i].fd, &outData, &outSize, &outCap);
                else read_all(fds[i].fd, &errData, &errSize, &errCap);
                if ((i == 0 ? outSize : errSize) == before) { fds[i].fd = -1; open_fds--; }
            }
        }
        int wait_status = 0;
        while (waitpid(pid, &wait_status, 0) < 0 && errno == EINTR) {}
        status = WIFEXITED(wait_status) ? WEXITSTATUS(wait_status) : -WTERMSIG(wait_status);
    }
    close(out[0]);
    close(err[0]);
    char head[64];
    int headLen = snprintf(head, sizeof head, "%d\n%zu\n", status, errSize);
    char *reply = malloc((size_t)headLen + errSize + outSize + 1);
    memcpy(reply, head, (size_t)headLen);
    memcpy(reply + headLen, errData, errSize);
    memcpy(reply + headLen + errSize, outData, outSize);
    reply[(size_t)headLen + errSize + outSize] = 0;
    free(outData);
    free(errData);
    free(run_ring[run_next % 16]);
    run_ring[run_next % 16] = reply;
    run_next++;
    return reply;
}
