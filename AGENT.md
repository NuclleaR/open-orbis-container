# AGENT.md

Instructions for coding agents, both in this repo and in PS4 projects that use it.
`CLAUDE.md` is a link to this file.

## What this repo is

A container image for PS4 homebrew, for podman and docker. It holds the whole toolchain and an
emulator, so building and checking a PS4 app needs nothing installed on the machine apart from the
container engine, and needs no monitor and no GPU.

- `container/Containerfile`: the image. The OpenOrbis toolchain and shadPS4 are downloaded with pinned
  versions and SHA-256 sums. OpenSSL 1.1 is there only for `PkgTool.Core`, an old .NET program that cannot
  build a package without it.
- `container/ps4-shot`: runs an app in shadPS4 on a virtual display (Xvfb) with a CPU-only Vulkan driver
  (lavapipe), presses keys, moves the sticks, touches the touchpad and takes screenshots.
- `container/ps4-sheet`: puts a folder of screenshots on one labelled contact sheet.
- `container/magick-pixel`: prints the colour of one pixel of a PNG, for tests.
- `bin/ps4`: runs a command in the container with the current folder mounted at `/work`.
- `examples/hello-ps4`: a small app, and what the smoke test runs.
- `tests/wrapper.sh`: checks `bin/ps4` against fake engines; `tests/smoke.sh`: builds the example,
  runs it in shadPS4 and checks pixels, every input, the burst, the sheet and `/data`, and that a crash
  (`tests/crash`) is reported.

## Build

Run everything through `bin/ps4` from the project's folder. The container sees only that folder, so
every input and output must be under it. `/tmp` on the host is not visible inside.

```sh
~/dev/open-orbis-container/bin/ps4 make
```

`$OO_PS4_TOOLCHAIN` is `/opt/openorbis`, and its tools, `clang`, `clang++` and `ld.lld` are on `PATH`.
The toolchain has no CMake file. The way to start is the `Makefile` of `examples/hello-ps4`: it builds an
ELF, turns it into `eboot.bin` (`create-fself`), and packs it with `param.sfo`, an icon, the two modules of
`sce_module` and the app's own files (`create-gp4`, `PkgTool.Core pkg_build`). The Makefiles of the
toolchain's samples in `$OO_PS4_TOOLCHAIN/samples` work too, but they write into their own folder, so copy a
sample together with `samples/_common` into the project first.

- The content ID has exactly 36 characters: `IV0000-`, 9 for the title ID, `_00-`, and 16 more.
- Compile C++ with `-std=gnu++…`, not `-std=c++…`: the strict mode hides POSIX functions that the
  toolchain's own headers use.
- `bin/ps4 PkgTool.Core pkg_validate app.pkg` checks a package, `pkg_listentries` and `pkg_extract` show
  what is in it.

For an undefined `sce…` symbol, find the stub library that has it:

```sh
bin/ps4 bash -c 'cd $OO_PS4_TOOLCHAIN/lib; for l in *.so; do llvm-nm -D $l | grep -q " T scePadReadState$" && echo $l; done'
```

## Run the emulator

```sh
bin/ps4 ps4-shot <app.pkg> <step>...
```

A folder that has `eboot.bin` in it works in place of the package (`build/app` in the example).

| Step | Does |
| --- | --- |
| `shot:FILE.png` | saves the screen, 1920×1080 |
| `key:NAME` | presses CROSS CIRCLE SQUARE TRIANGLE L1 R1 L2 R2 L3 R3 OPTIONS TOUCHPAD, UP DOWN LEFT RIGHT (d-pad), LUP LDOWN LLEFT LRIGHT (left stick), RUP RDOWN RLEFT RRIGHT (right stick) |
| `tap:X,Y` | touches the touchpad, X 0–1919, Y 0–940 |
| `wait:SECONDS` | lets the app run |
| `burst:N:SECONDS:DIR` | N screenshots SECONDS apart, as `DIR/1.png` … `DIR/N.png` (padded, so they sort) |

- Each run has a fresh, throwaway emulated PS4, and stops only the emulator it started. Your own shadPS4
  and desktop are never touched.
- `BOOT_WAIT` (default 3) is the number of seconds between the app starting and the first step.
- `PS4_DATA=build/emu/data bin/ps4 ps4-shot …` uses that folder as `/data`. Put test files there before the
  run, and read what the app wrote after it. Without it `/data` is empty and is thrown away. `/app0`, the
  package's files, is read-only.
- `PS4_FS=~/ps4-fs bin/ps4 ps4-shot …` adds Sony's files to the emulated PS4, see below.
- `bin/ps4 ps4-sheet DIR sheet.png [columns]` makes one picture of a burst. Look at it rather than at
  one shot.
- `bin/ps4 magick-pixel FILE.png X Y` prints `RRGGBB`, for checks in scripts.
- `key:TOUCHPAD` presses the touchpad in its middle, so the app gets a touch at 960,470 as well.
- A tap's X can arrive one less than it was sent: the emulator rounds down.

### When the app crashes or exits

`ps4-shot` fails if the app crashes, exits before the last step, or exits with a code other than 0, and
prints the end of the emulator's log. An app that exits normally during the last step is fine.
Homebrew closes itself with `sceSystemServiceLoadExec("exit", NULL)`.

What the app prints with `printf` is in that log as `[Tty] … [stdout] …`, so printing before a suspicious
place helps. A function the emulator does not have is there too: `Stub: FT_New_Face … called, returning zero`.
A crash looks like `Unhandled access violation at code address 0x4000c4: Write to address 0x0`. The app is
loaded at `0x400000` and its ELF file starts at 0, so subtract that. Use the file `ld.lld` wrote, not
`eboot.bin`, and build with `-g` to get lines:

```sh
bin/ps4 llvm-addr2line -f -e build/app.elf 0xc4
```

## Test a change on screen

Every change that is visible on the screen is checked in the emulator before it is called done. A build
that compiles is not a check.

1. **Scripted input is the reliable way.** `key:` and `tap:` go through a virtual keyboard and mouse, and
   their timing depends on how fast the emulator runs. For a scenario of more than a press or two, compile
   the input into a test build. Count it in frames, not seconds.
2. **Never put scripted input into the project's own sources.** Copy the tracked files to a folder under
   the project that git ignores, for example `build/emu/src`, and change the copy:

   ```sh
   mkdir -p build/emu/src
   git ls-files -z | rsync -a --from0 --files-from=- ./ build/emu/src/
   ```

   New files must be known to git first (`git add -N <file>`).
3. In the copy, replace what the app reads from `scePadReadState()` with a list of steps. Keep the call:
   it fills in the sticks, which rest at 128 and not at 0. For example, right after it:

   ```cpp
   struct Step { uint32_t buttons; int tap_x = -1; int tap_y = -1; int wait = 45; };   // wait: frames
   static constexpr Step kSteps[] = { {ORBIS_PAD_BUTTON_CROSS}, {ORBIS_PAD_BUTTON_DOWN}, {0, 960, 470}, {ORBIS_PAD_BUTTON_OPTIONS} };
   static int frame = 0, next_frame = 120;
   static std::size_t step = 0;
   data.buttons = 0;
   data.touch.fingers = 0;
   if (++frame >= next_frame && step < std::size(kSteps)) {
       const Step& now = kSteps[step++];
       next_frame = frame + now.wait;
       data.buttons = now.buttons;
       if (now.tap_y >= 0) {
           data.touch.fingers = 1;
           data.touch.touch[0].x = now.tap_x;
           data.touch.touch[0].y = now.tap_y;
       }
   }
   ```

4. Build the copy from the project root, so the container sees both the copy and the output, then
   record it:

   ```sh
   bin/ps4 make -C build/emu/src
   PS4_DATA=build/emu/data bin/ps4 ps4-shot build/emu/src/build/app.pkg burst:40:0.3:build/emu/shots
   bin/ps4 ps4-sheet build/emu/shots build/emu/sheet.png
   ```

5. Look at the sheet and at the files in `build/emu/data`. **Check that the scenario reached its end**,
   for example its last screen or a file it writes, before you call it passed. A scenario that stopped half
   way looks fine in the first shots.

## What the emulator cannot show

- **FreeType and the system fonts.** The headers in `include/freetype` are for Sony's `libSceFreeTypeOl`
  module, which the image does not have. In the emulator those functions do nothing and return 0, and the app
  draws no text or crashes. Ship a font with the app and draw it with `stb_truetype.h`, as
  `examples/hello-ps4` does.
- **OpenGL ES (piglet).** It is Sony's module `libScePigletv2VSH.sprx`, and loading it fails with
  `0x80020002`. Drawing into the frame buffer works, and so does SDL2 with its software renderer.
- **Timing and speed.** The CPU draws everything here, so the emulator is not a measure of performance. An app
  that redraws the whole 1920×1080 screen gets 10 to 25 frames per second, so 45 frames can take 4 seconds:
  leave time for the whole scenario.

The first two need files that only the user can have: `PS4_FS` points at a folder with `sys_modules` and
`fonts`, laid out as in a shadPS4 installation. Ask for that folder. Do not download Sony's files, and never
commit them or add them to the image.

shadPS4 does not emulate everything. What matters is also checked on a real console.

## Working on this repo

- Tools come from `mise.toml`. `mise run check` lints (shellcheck, actionlint), `mise run test` runs
  `tests/wrapper.sh` and then `tests/smoke.sh`. `mise run image` rebuilds `localhost/ps4-dev`, which
  `bin/ps4` then prefers over the published image.
- `tests/smoke.sh` runs its parts at the same time, each with an emulator of about 1 GB. `tests/smoke.sh input`
  runs one of them.
- Every change in behaviour comes with a test that fails without it. Behaviour of `bin/ps4` is tested
  with fake engines in `tests/wrapper.sh`. Behaviour of the scripts inside the image is tested in
  `tests/smoke.sh`, in the real emulator.
- Both engines matter: test locally with podman, and CI tests with docker. Rootless podman maps root in
  the container to the caller; docker gets `--user` from `bin/ps4`, so nothing in the image may assume
  it runs as root.
- To update shadPS4, change its version and SHA-256. `ps4-shot` depends on its log (`(Game:Main)`,
  `Unreachable code`, `Exiting with status code`), its window title, its default keys and its folders, so
  run the smoke test after it.
- To update OpenOrbis, change its version and SHA-256, and LLVM if the release is built with another one:
  the version is in the name of the release's file.
- CI (`.github/workflows/ci.yml`) builds the image, runs the tests with docker, and on `main` pushes the
  tested image to `ghcr.io/nucllear/ps4-dev` as `latest` and `sha-<commit>`.
