// [FLUTTER-RENDERER-HOST] Thin native bridge shared by ios.m and macos.m: all FerroUI init, viewport state,
// OSPREY-REPODECK: patched copy of the Flosprey host (see PATCHES in native/README.md).
// status-bar chrome, smoke logic and benchmarking run in Osprey (src/osprey/hosts/ferroui/{app,entry}.ospml).
// This header exposes only the Apple GCD timer/queue bridge and C callback thunks (osprey#797).
#pragma once
#include <stdbool.h>
#include <stdint.h>
#include "ferroui.h"

int32_t osprey_main(void);
int64_t osprey_flosprey_ferroui_start(const char *folder, double ratio);
int64_t osprey_flosprey_ferroui_attach(int64_t view, int64_t cls);
int64_t osprey_flosprey_ferroui_resize(double w, double h, double top);
int64_t osprey_flosprey_ferroui_tap(double x, double y);
int64_t osprey_flosprey_ferroui_drag(double x, double y, double dx, double dy, int64_t moving);
int64_t osprey_flosprey_ferroui_keyboard(const char *text, const char *key);
int64_t osprey_flosprey_ferroui_textFocus(void);
int64_t osprey_flosprey_ferroui_render(int64_t context);
int64_t osprey_flosprey_ferroui_smoke(int64_t step, int64_t taps);
int64_t osprey_flosprey_ferroui_smokeTaps(const char *name);
int64_t osprey_flosprey_ferroui_benchmarking(void);
int64_t osprey_flosprey_ferroui_benchStart(void);
int64_t osprey_flosprey_ferroui_benchMeasure(void);
int64_t osprey_flosprey_ferroui_benchNext(void);

bool host_start(const char *folder, double ratio, const char *home, const char *language);
void host_show(FerroHandle view);
void host_resize(double width, double height, double top);
void host_drive(const char *name, void (*finish)(int status));
bool host_benchmarking(void);
int64_t host_peak_footprint(void);
int64_t host_since_launch_ns(void);

// OSPREY-REPODECK: runs `/bin/sh -c command`; see host_run in host.c for the reply layout.
const char *host_run(const char *command);
