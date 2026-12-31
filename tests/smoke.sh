#!/bin/bash
# End-to-end check: build the example in the container, run it in the emulator, press every button,
# move the sticks, touch the touchpad, and compare pixels and the app's own input log.
# Then: a burst of screenshots, a contact sheet, files going both ways in /data, crashes and bad steps.
#
# Usage: smoke.sh [part...]   parts: screen input ends usage; by default all of them, at the same time
set -euo pipefail
cd "$(dirname "$0")/.."

out=build/smoke
app=examples/hello-ps4/build/hello-ps4.pkg

fail() { echo "FAIL: $*" >&2; exit 1; }

# expect_pixel <png> <x> <y> <RRGGBB> <what>
expect_pixel() {
    local got
    got=$(bin/ps4 magick-pixel "$1" "$2" "$3")
    [[ $got == "$4" ]] || fail "$5: pixel $2,$3 of $1 is $got, expected $4"
    echo "ok: $5"
}

part_screen() {
    mkdir -p "$out/data" "$out/fs/sys_modules"
    echo "seeded by the test" >"$out/data/hello-in.txt"
    echo "from the system folder" >"$out/fs/sys_modules/hello-in.txt"
    PS4_DATA=$out/data PS4_FS=$out/fs bin/ps4 ps4-shot "$app" "shot:$out/start.png" \
        key:CROSS "shot:$out/button.png" tap:960,470 "shot:$out/touch.png" "burst:3:0.3:$out/burst"

    [[ $(bin/ps4 identify -format '%wx%h' "$out/start.png") == 1920x1080 ]] || fail "screenshot is not 1920x1080"
    echo "ok: screenshot is exactly the screen"

    expect_pixel "$out/start.png" 10 10 102040 "background"
    expect_pixel "$out/start.png" 1910 1070 102040 "background in the far corner"
    expect_pixel "$out/start.png" 960 410 FF8000 "upper rectangle"
    expect_pixel "$out/start.png" 960 730 FF8000 "lower rectangle"
    expect_pixel "$out/button.png" 960 410 FFFFFF "the cross button recolours the upper rectangle"
    expect_pixel "$out/button.png" 960 730 FF8000 "the cross button leaves the lower one alone"
    expect_pixel "$out/touch.png" 960 410 FFFFFF "a touch leaves the upper rectangle alone"
    expect_pixel "$out/touch.png" 960 730 FFFFFF "a touch recolours the lower rectangle"

    # The title's box: the font file is in the package and the app could read it.
    local bright
    bright=$(bin/ps4 convert "$out/start.png" -crop 600x100+660+140 +repage \
        -colorspace gray -threshold 80% -format '%[fx:int(1000*mean)]' info:)
    (( bright >= 30 )) || fail "the title has no text: $bright/1000 of its box is bright"
    echo "ok: the app reads its files from the package"

    local i
    for i in 1 2 3; do
        [[ -s $out/burst/$i.png ]] || fail "burst: no $out/burst/$i.png"
    done
    [[ ! -e $out/burst/4.png ]] || fail "burst: more shots than asked for"
    expect_pixel "$out/burst/3.png" 10 10 102040 "burst shots show the app"

    bin/ps4 ps4-sheet "$out/burst" "$out/sheet.png"
    [[ -s $out/sheet.png ]] || fail "no contact sheet"
    echo "ok: contact sheet"

    [[ $(cat "$out/data/hello-out.txt" 2>/dev/null) == "seeded by the test" ]] ||
        fail "/data: the app did not copy hello-in.txt to hello-out.txt"
    echo "ok: /data is a project folder, both ways"

    [[ $(cat "$out/data/hello-system.txt" 2>/dev/null) == "from the system folder" ]] ||
        fail "PS4_FS: the app did not see /system/common/lib/hello-in.txt"
    [[ $(ls -A "$out/fs") == sys_modules && $(ls -A "$out/fs/sys_modules") == hello-in.txt ]] ||
        fail "PS4_FS: the emulator wrote into it"
    echo "ok: PS4_FS files are in the emulated PS4, and are only read"
}

part_input() {
    # Every key once. OPTIONS is last: it makes the example exit, and that is a normal end of a run.
    PS4_DATA=$out/input bin/ps4 ps4-shot "$app" \
        key:UP key:DOWN key:LEFT key:RIGHT key:CROSS key:CIRCLE key:SQUARE key:TRIANGLE \
        key:L1 key:R1 key:L2 key:R2 key:L3 key:R3 \
        key:LUP key:LDOWN key:LLEFT key:LRIGHT key:RUP key:RDOWN key:RLEFT key:RRIGHT \
        tap:0,0 tap:480,235 tap:1919,940 key:TOUCHPAD key:OPTIONS ||
        fail "a run that ends with the app's own exit is reported as a failure"
    echo "ok: the app may exit at the last step"

    # Buttons are the bits of OrbisPadButton. A pressed touchpad is a touch in its middle as well.
    local expected="buttons 000010
buttons 000040
buttons 000080
buttons 000020
buttons 004000
buttons 002000
buttons 008000
buttons 001000
buttons 000400
buttons 000800
buttons 000100
buttons 000200
buttons 000002
buttons 000004
left 0,-1
left 0,1
left -1,0
left 1,0
right 0,-1
right 0,1
right -1,0
right 1,0
touch 0,0
touch 480,235
touch 1919,940
touch 960,470
buttons 100000
buttons 000008"
    diff <(echo "$expected") "$out/input/hello-log.txt" >&2 ||
        fail "the app got other input than ps4-shot sent (< expected, > got)"
    echo "ok: every key, both sticks and the touchpad reach the app"
}

part_ends() {
    if BOOT_WAIT=1 bin/ps4 ps4-shot "$app" key:OPTIONS wait:1 "shot:$out/after-exit.png" 2>"$out/exit.txt"; then
        fail "ps4-shot succeeded although the app exited before the last step"
    fi
    grep -q 'exited' "$out/exit.txt" || fail "early exit: unclear message: $(cat "$out/exit.txt")"
    [[ ! -e $out/after-exit.png ]] || fail "early exit: a screenshot of nothing was saved"
    echo "ok: an app that exits early is an error"

    bin/ps4 make -C tests/crash OUT="../../$out/crash" >/dev/null || fail "tests/crash does not build"
    local key
    for key in CROSS CIRCLE SQUARE; do
        if BOOT_WAIT=1 bin/ps4 ps4-shot "$out/crash" "key:$key" 2>"$out/crash-$key.txt"; then
            fail "ps4-shot succeeded although the app crashed (key $key)"
        fi
        grep -q 'last words of the app' "$out/crash-$key.txt" ||
            fail "crash: the app's own output is not shown: $(cat "$out/crash-$key.txt")"
    done
    grep -q 'crashed' "$out/crash-CROSS.txt" || fail "crash: unclear message: $(cat "$out/crash-CROSS.txt")"
    grep -q 'crashed' "$out/crash-CIRCLE.txt" || fail "crash: unclear message: $(cat "$out/crash-CIRCLE.txt")"
    grep -q 'exited with code 3' "$out/crash-SQUARE.txt" || fail "exit code: unclear message: $(cat "$out/crash-SQUARE.txt")"
    if grep -q $'\e' "$out/crash-CROSS.txt"; then fail "crash: the log has colour codes in it"; fi
    echo "ok: a crash or an error code at the last step is an error"
}

part_usage() {
    if bin/ps4 ps4-shot no-such-file.pkg "shot:$out/none.png" 2>/dev/null; then
        fail "ps4-shot succeeded for a missing file"
    fi
    echo "ok: missing app is an error"

    echo "not a package" >"$out/bad.pkg"
    if bin/ps4 ps4-shot "$out/bad.pkg" "shot:$out/none.png" 2>"$out/bad.txt"; then
        fail "ps4-shot succeeded for a broken package"
    fi
    grep -q "ps4-shot: cannot unpack $out/bad.pkg" "$out/bad.txt" || fail "broken package: unclear message: $(cat "$out/bad.txt")"
    mkdir -p "$out/empty"
    if bin/ps4 ps4-shot "$out/empty" "shot:$out/none.png" 2>"$out/bad.txt"; then
        fail "ps4-shot succeeded for a folder without an app"
    fi
    grep -q "no eboot.bin in $out/empty" "$out/bad.txt" || fail "empty folder: unclear message: $(cat "$out/bad.txt")"
    echo "ok: something that is not an app is an error"

    local step status
    for step in burst:0:1:x key:A key: tap:1920,0 tap:0,941 wait:soon jump:1; do
        status=0
        bin/ps4 ps4-shot "$app" "$step" 2>/dev/null || status=$?
        [[ $status == 2 ]] || fail "ps4-shot accepted $step (exit $status)"
    done
    echo "ok: bad steps are errors"
}

if [[ ${SMOKE_PART:-} ]]; then
    "part_$SMOKE_PART"
    exit
fi

parts=("$@")
[[ $# -gt 0 ]] || parts=(screen input ends usage)
for part in "${parts[@]}"; do
    [[ $(type -t "part_$part") == function ]] || fail "no such part: $part"
done

rm -rf "$out" examples/hello-ps4/build
mkdir -p "$out"
bin/ps4 make -C examples/hello-ps4 >"$out/build.txt" 2>&1 || { cat "$out/build.txt" >&2; fail "the example does not build"; }
[[ -s $app ]] || fail "no $app"
if grep -q 'warning:' "$out/build.txt"; then cat "$out/build.txt" >&2; fail "the example builds with warnings"; fi
bin/ps4 PkgTool.Core pkg_validate "$app" >"$out/validate.txt" || fail "the package is not valid: $(cat "$out/validate.txt")"
if grep -qE '^\[([^O]|O[^K])' "$out/validate.txt"; then fail "the package is not valid: $(cat "$out/validate.txt")"; fi
echo "ok: example builds, and its package is valid"

# Each part has its own container and emulator, so they can run side by side.
pids=()
for part in "${parts[@]}"; do
    SMOKE_PART=$part "$0" >"$out/part-$part.txt" 2>&1 &
    pids+=($!)
done
failed=0
for i in "${!parts[@]}"; do
    wait "${pids[$i]}" || failed=1
    cat "$out/part-${parts[$i]}.txt"
done
[[ $failed == 0 ]] || fail "some parts failed"
echo "all passed"
