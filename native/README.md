# Patched Flosprey host

`host.c`, `host.h` and `macos.m` are copies of Flosprey's native macOS host
(`vendor/flosprey/src/osprey/hosts/ferroui/native`, MIT, Nimblesite Pty Ltd) with three changes,
each marked `OSPREY-REPODECK`:

1. `host_run`: runs `/bin/sh -c <command>` and returns the exit code, stderr and stdout.
   Osprey's own process builtins are not available on the `macos` target.
2. Mouse wheel: a wheel event reaches the app as the key `wheel <x> <y> <pixels>`.
3. `macos.m`: the window opens 1280 x 800 instead of phone-sized.

`run.sh` builds with these instead of the vendored files. `ios.m` and `gradient.ospml` are not copied.
