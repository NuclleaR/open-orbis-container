# open-orbis-container

A container for PS4 homebrew: build inside it, and run what you built in an emulator
that needs no monitor and no GPU. Works with podman and docker.

What the image has:

- the [OpenOrbis](https://github.com/OpenOrbis/OpenOrbis-PS4-Toolchain) toolchain with its headers, library
  stubs, samples, SDL2 and stb
- clang, lld and the other tools of LLVM 18, the version the toolchain's libraries are built with
- `create-fself`, `create-gp4` and `PkgTool.Core` for `.pkg`, and `readoelf`
- gcc, cmake, ninja, just, for host builds and tools next to the PS4 build
- [shadPS4](https://shadps4.net) on a virtual display, driven by `ps4-shot`
- `ps4-sheet` and `magick-pixel` to look at and check screenshots

## Use it

```sh
git clone https://github.com/NuclleaR/open-orbis-container ~/dev/open-orbis-container
cd your-ps4-project
~/dev/open-orbis-container/bin/ps4 make
~/dev/open-orbis-container/bin/ps4 ps4-shot build/app.pkg shot:build/1.png key:CROSS wait:1 shot:build/2.png
```

`bin/ps4 <command>` runs the command in the container with the current folder mounted at `/work`.
Without a command it opens a shell. Only files under the current folder are visible inside.
For a new project, start from [examples/hello-ps4](examples/hello-ps4).

The image is `ghcr.io/nucllear/ps4-dev:latest`, pulled on first use. `mise run image` (or
`bin/ps4 --build-image`) builds `localhost/ps4-dev` from `container/`, and once it exists that one is
used instead.

| Variable | Meaning |
| --- | --- |
| `CONTAINER_ENGINE` | `podman` or `docker`. By default podman if installed, else docker. |
| `PS4_IMAGE` | The image to run. |
| `PS4_DATA` | A folder under the current one to use as `/data`. |
| `PS4_FS` | A folder anywhere with Sony's files for the emulator, see below. |
| `BOOT_WAIT` | Seconds `ps4-shot` waits after the app starts (default 3). |

With docker the container runs as your user, so build output is not owned by root.

Plain docker or podman work as well:

```sh
docker run --rm -v "$PWD:/work" --user "$(id -u):$(id -g)" -e HOME=/tmp ghcr.io/nucllear/ps4-dev make
```

## The emulator

```sh
bin/ps4 ps4-shot app.pkg shot:start.png key:CROSS tap:960,470 wait:1 burst:20:0.3:shots
bin/ps4 ps4-sheet shots sheet.png
```

Every screenshot is 1920×1080. Buttons, both sticks and the touchpad work. If the app crashes,
`ps4-shot` fails and prints the end of the emulator's log, with what the app printed in it. Run
`bin/ps4 ps4-shot` without arguments for all steps. [AGENT.md](AGENT.md) describes how to test an
app this way.

### Sony's files

The image has none of Sony's modules and fonts. An app that draws by itself or with SDL2 does not need
them. These do:

- FreeType from the console (`FT_…`, `libSceFreeTypeOl.sprx`), which the toolchain's `font` and `SDL2`
  samples use. `stb_truetype.h` and a font in the package work without it, as in `examples/hello-ps4`;
- OpenGL ES (`libScePigletv2VSH.sprx`), which the `piglet` sample uses;
- the system fonts.

If you have them, put them in a folder and point `PS4_FS` at it. The container only reads it:

```
ps4-fs/sys_modules/libSceFreeTypeOl.sprx
ps4-fs/fonts/font/...   ps4-fs/fonts/font2/...
```

These are the `sys_modules` and `fonts` folders of a shadPS4 installation (on Linux
`~/.local/share/shadPS4`). The tests check that the emulated PS4 sees the files of that folder; how well
shadPS4 runs each of Sony's modules is not tested here.

## Develop this repo

```sh
mise run check   # shellcheck and actionlint
mise run test    # wrapper tests, then build the example, run it in shadPS4 and check pixels
```

CI does the same with docker and, on `main`, publishes the tested image to GHCR.

## License

MIT for this repo's files. The image bundles the OpenOrbis toolchain, LLVM, OpenSSL 1.1 and shadPS4 under
their own licenses.
