#include <orbis/Pad.h>
#include <orbis/SystemService.h>
#include <orbis/UserService.h>
#include <orbis/VideoOut.h>
#include <orbis/libkernel.h>

#include <cstdint>
#include <cstdio>
#include <cstring>
#include <iterator>
#include <vector>

#define STB_TRUETYPE_IMPLEMENTATION
#include <stb/stb_truetype.h>

static constexpr int kWidth = 1920;
static constexpr int kHeight = 1080;

// A8R8G8B8. tests/smoke.sh checks these colours in the screenshot.
static constexpr uint32_t kNavy = 0xFF102040;
static constexpr uint32_t kOrange = 0xFFFF8000;
static constexpr uint32_t kWhite = 0xFFFFFFFF;

static std::vector<uint8_t> readFile(const char* path) {
    std::vector<uint8_t> data;
    FILE* in = std::fopen(path, "rb");
    if (!in) return data;
    uint8_t buf[4096];
    size_t n;
    while ((n = std::fread(buf, 1, sizeof buf, in)) > 0) data.insert(data.end(), buf, buf + n);
    std::fclose(in);
    return data;
}

static void copyFile(const char* from, const char* to) {
    const std::vector<uint8_t> data = readFile(from);
    if (data.empty()) return;
    FILE* out = std::fopen(to, "wb");
    if (!out) return;
    std::fwrite(data.data(), 1, data.size(), out);
    std::fclose(out);
}

// Every input the app gets is one line in hello-log.txt, so a test can check what arrived.
static FILE* inputLog;

template <typename... Args>
static void logInput(const char* format, Args... args) {
    if (!inputLog) return;
    std::fprintf(inputLog, format, args...);
    std::fflush(inputLog);
}

// -1, 0 or 1 for a stick axis, which rests at about 128.
static int direction(int axis) { return axis < 64 ? -1 : axis > 192 ? 1 : 0; }

static void logStick(const char* name, stick now, int (&last)[2]) {
    const int x = direction(now.x), y = direction(now.y);
    if ((x || y) && (x != last[0] || y != last[1])) logInput("%s %d,%d\n", name, x, y);
    last[0] = x;
    last[1] = y;
}

using Canvas = std::vector<uint32_t>;

static void drawRectangle(Canvas& canvas, int left, int top, int width, int height, uint32_t color) {
    for (int y = top; y < top + height; y++) {
        std::fill_n(canvas.begin() + y * kWidth + left, width, color);
    }
}

// The app brings its own font and draws it itself: the console's FreeType and fonts are Sony's
// files, which the emulator does not have.
static void drawText(Canvas& canvas, const stbtt_fontinfo& font, int x, int baseline, float size, const char* text) {
    const float scale = stbtt_ScaleForPixelHeight(&font, size);
    float pen = x;
    for (; *text; text++) {
        int width, height, left, top, advance, bearing;
        uint8_t* glyph = stbtt_GetCodepointBitmap(&font, scale, scale, *text, &width, &height, &left, &top);
        for (int row = 0; row < height; row++) {
            for (int column = 0; column < width; column++) {
                const int px = static_cast<int>(pen) + left + column, py = baseline + top + row;
                if (px < 0 || px >= kWidth || py < 0 || py >= kHeight) continue;
                if (glyph[row * width + column] > 127) canvas[py * kWidth + px] = kWhite;
            }
        }
        stbtt_FreeBitmap(glyph, nullptr);
        stbtt_GetCodepointHMetrics(&font, *text, &advance, &bearing);
        pen += advance * scale;
    }
}

// Two frame buffers in the memory the console shows the picture from.
class Screen {
public:
    bool init() {
        constexpr size_t kAlign = 0x200000;
        constexpr size_t kFrame = (kWidth * kHeight * 4 + kAlign - 1) / kAlign * kAlign;
        video_ = sceVideoOutOpen(ORBIS_VIDEO_USER_MAIN, ORBIS_VIDEO_OUT_BUS_MAIN, 0, nullptr);
        if (video_ < 0) return false;
        if (sceKernelCreateEqueue(&flips_, "flips") < 0) return false;
        sceVideoOutAddFlipEvent(flips_, video_, nullptr);

        off_t physical = 0;
        void* memory = nullptr;
        // 3: WC_GARLIC, the memory for frame buffers. 0x33: the CPU and the GPU both read and write it.
        if (sceKernelAllocateDirectMemory(0, sceKernelGetDirectMemorySize(), 2 * kFrame, kAlign, 3, &physical) < 0) return false;
        if (sceKernelMapDirectMemory(&memory, 2 * kFrame, 0x33, 0, physical, kAlign) < 0) return false;
        for (size_t i = 0; i < std::size(buffers_); i++) buffers_[i] = static_cast<char*>(memory) + i * kFrame;

        OrbisVideoOutBufferAttribute attribute;
        // 0x80000000: A8R8G8B8 sRGB, 1: linear, not tiled.
        sceVideoOutSetBufferAttribute(&attribute, 0x80000000, 1, 0, kWidth, kHeight, kWidth);
        if (sceVideoOutRegisterBuffers(video_, 0, buffers_, std::size(buffers_), &attribute) < 0) return false;
        sceVideoOutSetFlipRate(video_, ORBIS_VIDEO_OUT_FLIP_60HZ);
        return true;
    }

    // Shows the canvas and waits until it is on the screen.
    void show(const Canvas& canvas) {
        const int buffer = frame_ % std::size(buffers_);
        std::memcpy(buffers_[buffer], canvas.data(), canvas.size() * sizeof canvas[0]);
        sceVideoOutSubmitFlip(video_, buffer, ORBIS_VIDEO_OUT_FLIP_VSYNC, frame_);
        while (true) {
            OrbisVideoOutFlipStatus status;
            sceVideoOutGetFlipStatus(video_, &status);
            if (status.flipArg == frame_) break;
            OrbisKernelEvent event;
            int count;
            if (sceKernelWaitEqueue(flips_, &event, 1, &count, nullptr) != 0) break;
        }
        frame_++;
    }

private:
    int video_ = -1;
    OrbisKernelEqueue flips_{};
    void* buffers_[2] = {};
    int64_t frame_ = 0;
};

int main() {
    // tests/smoke.sh puts these files in place and compares what comes back in /data.
    copyFile("/data/hello-in.txt", "/data/hello-out.txt");
    copyFile("/system/common/lib/hello-in.txt", "/data/hello-system.txt");
    inputLog = std::fopen("/data/hello-log.txt", "wb");

    Screen screen;
    if (!screen.init()) {
        std::printf("no screen\n");
        return 1;
    }

    OrbisUserServiceInitializeParams users{};
    users.priority = ORBIS_KERNEL_PRIO_FIFO_LOWEST;
    sceUserServiceInitialize(&users);
    int user = -1;
    sceUserServiceGetInitialUser(&user);
    scePadInit();
    const int pad = scePadOpen(user, ORBIS_PAD_PORT_TYPE_STANDARD, 0, nullptr);

    Canvas canvas(kWidth * kHeight, kNavy);
    const std::vector<uint8_t> fontFile = readFile("/app0/assets/font.ttf");
    stbtt_fontinfo font;
    if (!fontFile.empty() && stbtt_InitFont(&font, fontFile.data(), 0)) {
        drawText(canvas, font, 660, 220, 96, "Hello, PS4!");
        drawText(canvas, font, 440, 1000, 40, "Cross or a touch of the touchpad: recolour, OPTIONS: exit");
    }

    bool pressed = false, touched = false, touchHeld = false;
    uint32_t lastButtons = 0;
    int left[2] = {}, right[2] = {};

    while (true) {
        OrbisPadData data{};
        scePadReadState(pad, &data);
        const uint32_t down = data.buttons & ~lastButtons;
        lastButtons = data.buttons;
        if (down) logInput("buttons %06x\n", down);
        logStick("left", data.leftStick, left);
        logStick("right", data.rightStick, right);
        if (down & ORBIS_PAD_BUTTON_CROSS) pressed = !pressed;

        const bool touching = data.touch.fingers > 0;
        if (touching && !touchHeld) {
            logInput("touch %d,%d\n", data.touch.touch[0].x, data.touch.touch[0].y);
            touched = !touched;
        }
        touchHeld = touching;

        drawRectangle(canvas, 660, 320, 600, 180, pressed ? kWhite : kOrange);
        drawRectangle(canvas, 760, 600, 400, 260, touched ? kWhite : kOrange);
        screen.show(canvas);

        // OPTIONS leaves only after its line is in the log.
        if (down & ORBIS_PAD_BUTTON_OPTIONS) break;
    }

    if (inputLog) std::fclose(inputLog);
    // How homebrew closes itself: a PS4 app does not return from main().
    sceSystemServiceLoadExec("exit", nullptr);
    while (true) sceKernelUsleep(100000);
}
