/* Optional offline libretro capture frontend. Never linked into the app. */
#include <assert.h>
#include <dlfcn.h>
#include <inttypes.h>
#include <png.h>
#include <stdarg.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "libretro.h"

static const char *output;
static uint64_t frame;
static unsigned held, width, height, format = RETRO_PIXEL_FORMAT_RGB565;
static unsigned char pixels[256 * 384 * 3];
static struct { char *key, *value; } variables[128];
static unsigned variable_count;

static void log_message(enum retro_log_level level, const char *fmt, ...) {
    (void)level;
    va_list args; va_start(args, fmt); vfprintf(stderr, fmt, args); va_end(args);
}

static bool environment(unsigned command, void *data) {
    switch (command) {
    case RETRO_ENVIRONMENT_GET_CORE_OPTIONS_VERSION: *(unsigned *)data = 0; return true;
    case RETRO_ENVIRONMENT_GET_VARIABLE_UPDATE: *(bool *)data = false; return true;
    case RETRO_ENVIRONMENT_GET_CAN_DUPE: *(bool *)data = true; return true;
    case RETRO_ENVIRONMENT_GET_LANGUAGE: *(unsigned *)data = RETRO_LANGUAGE_ENGLISH; return true;
    case RETRO_ENVIRONMENT_GET_AUDIO_VIDEO_ENABLE: *(unsigned *)data = 3; return true;
    case RETRO_ENVIRONMENT_GET_FASTFORWARDING: *(bool *)data = true; return true;
    case RETRO_ENVIRONMENT_GET_SYSTEM_DIRECTORY:
    case RETRO_ENVIRONMENT_GET_SAVE_DIRECTORY: *(const char **)data = output; return true;
    case RETRO_ENVIRONMENT_GET_LOG_INTERFACE:
        ((struct retro_log_callback *)data)->log = log_message; return true;
    case RETRO_ENVIRONMENT_SET_PIXEL_FORMAT:
        format = *(unsigned *)data; return format <= RETRO_PIXEL_FORMAT_RGB565;
    case RETRO_ENVIRONMENT_SET_VARIABLES: {
        const struct retro_variable *v = data;
        assert(variable_count == 0);
        for (; v->key; ++v) {
            assert(variable_count < 128);
            const char *start = strstr(v->value, "; "); assert(start);
            char *value = strdup(start + 2); assert(value);
            char *end = strchr(value, '|'); if (end) *end = 0;
            variables[variable_count].key = strdup(v->key);
            variables[variable_count++].value = value;
        }
        return true;
    }
    case RETRO_ENVIRONMENT_GET_VARIABLE: {
        struct retro_variable *v = data;
        /* Keep the reference renderer native-resolution, software and unskipped. */
        if (!strcmp(v->key, "desmume_opengl_mode")) v->value = "disabled";
        else if (!strcmp(v->key, "desmume_internal_resolution")) v->value = "256x192";
        else if (!strcmp(v->key, "desmume_screens_layout")) v->value = "top/bottom";
        else if (!strcmp(v->key, "desmume_frameskip")) v->value = "0";
        else if (!strcmp(v->key, "desmume_cpu_mode")) {
            v->value = getenv("HGSS_REFERENCE_CPU");
            if (!v->value) v->value = "interpreter";
            assert(!strcmp(v->value, "interpreter") || !strcmp(v->value, "jit"));
        }
        else {
            v->value = NULL;
            for (unsigned i = 0; i < variable_count; ++i)
                if (!strcmp(v->key, variables[i].key)) v->value = variables[i].value;
        }
        return v->value != NULL;
    }
    case RETRO_ENVIRONMENT_SET_INPUT_DESCRIPTORS:
    case RETRO_ENVIRONMENT_SET_CONTROLLER_INFO:
    case RETRO_ENVIRONMENT_SET_MEMORY_MAPS:
    case RETRO_ENVIRONMENT_SET_SUPPORT_NO_GAME: return true;
    default: return false;
    }
}

static void video(const void *data, unsigned w, unsigned h, size_t pitch) {
    if (!data) return;
    assert(w == 256 && h == 384); width = w; height = h;
    for (unsigned y = 0; y < h; ++y) for (unsigned x = 0; x < w; ++x) {
        const unsigned char *row = (const unsigned char *)data + y * pitch;
        unsigned r, g, b;
        if (format == RETRO_PIXEL_FORMAT_XRGB8888) {
            uint32_t c; memcpy(&c, row + x * 4, 4); r = (c >> 16) & 255; g = (c >> 8) & 255; b = c & 255;
        } else {
            uint16_t c; memcpy(&c, row + x * 2, 2);
            if (format == RETRO_PIXEL_FORMAT_RGB565) {
                r = ((c >> 11) & 31) * 255 / 31; g = ((c >> 5) & 63) * 255 / 63;
            } else {
                r = ((c >> 10) & 31) * 255 / 31; g = ((c >> 5) & 31) * 255 / 31;
            }
            b = (c & 31) * 255 / 31;
        }
        size_t p = (y * w + x) * 3; pixels[p] = r; pixels[p + 1] = g; pixels[p + 2] = b;
    }
}

static void poll_input(void) {}
static int16_t input(unsigned port, unsigned device, unsigned index, unsigned id) {
    (void)index;
    return port == 0 && device == RETRO_DEVICE_JOYPAD && id < 16 ? !!(held & (1u << id)) : 0;
}
static void audio(int16_t left, int16_t right) { (void)left; (void)right; }
static size_t audio_batch(const int16_t *data, size_t count) { (void)data; return count; }

static void path(char *dest, size_t size, const char *name, const char *suffix) {
    assert(*name && strspn(name, "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_") == strlen(name));
    int n = snprintf(dest, size, "%s/%s%s", output, name, suffix); assert(n > 0 && (size_t)n < size);
}
static void screenshot(const char *name) {
    assert(width && height);
    char file[4096]; path(file, sizeof(file), name, ".png");
    png_image image = {0}; image.version = PNG_IMAGE_VERSION;
    image.width = width; image.height = height; image.format = PNG_FORMAT_RGB;
    assert(png_image_write_to_file(&image, file, 0, pixels, 0, NULL));
}

#define LOAD(name) __typeof__(&name) api_##name = dlsym(core, #name); assert(api_##name)
static uint32_t read_ram(const unsigned char *ram, size_t size, uint32_t address) {
    assert(address >= 0x02000000 && address - 0x02000000 <= size - 4);
    size_t offset = address - 0x02000000;
    return ram[offset] | (uint32_t)ram[offset + 1] << 8 | (uint32_t)ram[offset + 2] << 16 | (uint32_t)ram[offset + 3] << 24;
}
/* Pinned32-bit SPL layouts, read-only QA observation. No engine callbacks are replaced. */
static bool ram_span(size_t size, uint32_t address, size_t count) {
    return address >= 0x02000000 && count <= size && address - 0x02000000 <= size - count;
}
static void particle_trace(FILE *trace, const unsigned char *ram, size_t size, uint32_t root, uint32_t control, uint32_t rng_address) {
    if (!read_ram(ram, size, root + 0x10)) return;
    uint32_t context = read_ram(ram, size, root + 0xc0);
    if (!ram_span(size, context, 0x5c)) return;
    for (unsigned slot = 0; slot < 16; ++slot) {
        uint32_t wrapper = read_ram(ram, size, context + 0x1c + slot * 4);
        if (!ram_span(size, wrapper, 4)) continue;
        uint32_t manager = read_ram(ram, size, wrapper);
        assert(ram_span(size, manager, 0x50));
        uint32_t resource_base = read_ram(ram, size, manager + 0x28);
        uint32_t emitter = read_ram(ram, size, manager + 4);
        unsigned emitter_order = 0;
        while (emitter) {
            assert(emitter_order++ < 20 && ram_span(size, emitter, 0x9c));
            uint32_t resource = read_ram(ram, size, emitter + 0x20);
            assert(resource >= resource_base && (resource - resource_base) % 32 == 0);
            for (unsigned child = 0; child < 2; ++child) {
                uint32_t list = emitter + (child ? 0x14 : 8);
                uint32_t particle = read_ram(ram, size, list), seen = 0;
                while (particle) {
                    assert(seen++ < 200 && ram_span(size, particle, 0x44));
                    uint32_t age_life = read_ram(ram, size, particle + 0x24);
                    uint32_t texture_visibility = read_ram(ram, size, particle + 0x2c);
                    fprintf(trace, "%" PRIu64 ",%u,%u,%u,%u,%u,%u,%u,%u,%u,%u,%u,%u,%u", frame,
                        read_ram(ram, size, control + 0x24), read_ram(ram, size, rng_address), slot, manager, emitter,
                        (resource - resource_base) / 32, read_ram(ram, size, emitter + 0x4c) & 65535,
                        read_ram(ram, size, emitter + 0x24), emitter_order - 1, child, seen - 1,
                        age_life >> 16, age_life & 65535);
                    for (unsigned field = 8; field <= 28; field += 4)
                        fprintf(trace, ",%d", (int32_t)read_ram(ram, size, particle + field));
                    fprintf(trace, ",%d,%u,%u,%u,%u", (int32_t)read_ram(ram, size, particle + 0x30),
                        read_ram(ram, size, particle + 0x20) & 65535, texture_visibility & 255,
                        read_ram(ram, size, particle + 0x34) >> 16, texture_visibility >> 16);
                    for (unsigned field = 0x38; field <= 0x40; field += 4)
                        fprintf(trace, ",%d", (int32_t)read_ram(ram, size, particle + field));
                    fputc('\n', trace);
                    particle = read_ram(ram, size, particle);
                }
                assert(seen == read_ram(ram, size, list + 4));
            }
            emitter = read_ram(ram, size, emitter);
        }
        assert(emitter_order == read_ram(ram, size, manager + 8));
    }
}
/* PaletteData/PaletteBuffer layout from the pinned include/palette.h (32-bit ABI). */
static void background_trace(FILE *trace, const unsigned char *ram, size_t size, uint32_t root, uint32_t control) {
    if (!read_ram(ram, size, root + 0x10)) return;
    uint32_t data = read_ram(ram, size, root + 0xc8);
    if (!ram_span(size, data, 284)) return;
    uint32_t opaque = read_ram(ram, size, data), faded = read_ram(ram, size, data + 4);
    if (!ram_span(size, opaque, 512) || !ram_span(size, faded, 512)) return;
    fprintf(trace, "%" PRIu64 ",%u,%u,%u,%u", frame, read_ram(ram, size, control + 0x24),
        read_ram(ram, size, data + 280), read_ram(ram, size, data + 12), read_ram(ram, size, data + 16));
    for (unsigned i = 0; i < 10; ++i) fprintf(trace, ",%u", read_ram(ram, size, root + 0x94 + i * 4));
    for (unsigned bank = 7; bank <= 9; bank += 2) {
        for (unsigned buffer = 0; buffer < 2; ++buffer) {
            fputc(',', trace);
            uint32_t address = (buffer ? faded : opaque) + bank * 32;
            for (unsigned i = 0; i < 16; ++i) {
                uint32_t value = read_ram(ram, size, address + (i / 2) * 4);
                fprintf(trace, "%s%u", i ? " " : "", (value >> ((i & 1) * 16)) & 65535);
            }
        }
    }
    fputc('\n', trace);
}

int main(int argc, char **argv) {
    if (argc == 3 && !strcmp(argv[1], "--selftest")) {
        static uint32_t rgba[257 * 384];
        static uint16_t rgb16[257 * 384];
        output = argv[2];
        for (unsigned y = 0; y < 384; ++y) {
            rgba[y * 257] = 0xff0000; rgba[y * 257 + 1] = 0x00ff00; rgba[y * 257 + 2] = 0x0000ff;
            rgb16[y * 257] = 0xf800; rgb16[y * 257 + 1] = 0x07e0; rgb16[y * 257 + 2] = 0x001f;
        }
        format = RETRO_PIXEL_FORMAT_XRGB8888; video(rgba, 256, 384, 257 * 4);
        for (unsigned y = 0; y < 384; ++y) {
            const unsigned char expected[9] = {255, 0, 0, 0, 255, 0, 0, 0, 255};
            assert(!memcmp(pixels + y * 256 * 3, expected, sizeof(expected)));
        }
        format = RETRO_PIXEL_FORMAT_RGB565; video(rgb16, 256, 384, 257 * 2);
        for (unsigned y = 0; y < 384; ++y) {
            const unsigned char expected[9] = {255, 0, 0, 0, 255, 0, 0, 0, 255};
            assert(!memcmp(pixels + y * 256 * 3, expected, sizeof(expected)));
            rgb16[y * 257] = 0x7c00; rgb16[y * 257 + 1] = 0x03e0;
        }
        format = RETRO_PIXEL_FORMAT_0RGB1555; video(rgb16, 256, 384, 257 * 2);
        const unsigned char expected[9] = {255, 0, 0, 0, 255, 0, 0, 0, 255};
        assert(!memcmp(pixels, expected, sizeof(expected)));
        screenshot("frontend-selftest"); puts("SELFTEST PASS"); return 0;
    }
    assert(argc == 4); output = argv[3];
    void *core = dlopen(argv[1], RTLD_NOW); if (!core) { fprintf(stderr, "%s\n", dlerror()); return 1; }
    LOAD(retro_set_environment); LOAD(retro_set_video_refresh); LOAD(retro_set_audio_sample);
    LOAD(retro_set_audio_sample_batch); LOAD(retro_set_input_poll); LOAD(retro_set_input_state);
    LOAD(retro_init); LOAD(retro_deinit); LOAD(retro_load_game); LOAD(retro_unload_game); LOAD(retro_run);
    LOAD(retro_serialize_size); LOAD(retro_serialize); LOAD(retro_unserialize);
    LOAD(retro_get_memory_data); LOAD(retro_get_memory_size); LOAD(retro_get_system_av_info);
    void (*debug_regs)(uint32_t *) = dlsym(core, "retro_hgss_regs");
    void *(*debug_dtcm)(void) = dlsym(core, "retro_hgss_dtcm");
    api_retro_set_environment(environment); api_retro_set_video_refresh(video);
    api_retro_set_audio_sample(audio); api_retro_set_audio_sample_batch(audio_batch);
    api_retro_set_input_poll(poll_input); api_retro_set_input_state(input); api_retro_init();
    struct retro_game_info game = {.path = argv[2]}; assert(api_retro_load_game(&game));
    struct retro_system_av_info av; api_retro_get_system_av_info(&av);
    printf("READY fps=%.6f ram=%zu\n", av.timing.fps, api_retro_get_memory_size(RETRO_MEMORY_SYSTEM_RAM)); fflush(stdout);
    char line[512], op[32], name[128]; unsigned n, interval; unsigned long long address, value;
    while (fgets(line, sizeof(line), stdin)) {
        assert(sscanf(line, "%31s", op) == 1);
        if (!strcmp(op, "run")) {
            assert(sscanf(line, "%*s %u %u %u %127s", &n, &held, &interval, name) == 4 && n <= 1000000 && held < 65536);
            for (unsigned i = 0; i < n; ++i) {
                api_retro_run(); ++frame;
                if (interval && (i + 1) % interval == 0) {
                    char tag[160]; snprintf(tag, sizeof(tag), "%s-%010" PRIu64, name, frame); screenshot(tag);
                }
            }
            held = 0;
        } else if (!strcmp(op, "capture") || !strcmp(op, "soundprobe")) {
            unsigned root, control, post_frames = 1, sound_id = 0;
            bool sound_probe = !strcmp(op, "soundprobe");
            if (sound_probe) assert(sscanf(line, "%*s %u %x %x %u %127s", &n, &root, &control, &sound_id, name) == 5 && sound_id <= 65535);
            else assert(sscanf(line, "%*s %u %x %x %u %127s", &n, &root, &control, &post_frames, name) == 5);
            assert(n <= 1000000 && post_frames >= 1 && post_frames <= 500);
            unsigned char *ram = api_retro_get_memory_data(RETRO_MEMORY_SYSTEM_RAM);
            size_t size = api_retro_get_memory_size(RETRO_MEMORY_SYSTEM_RAM);
            assert(ram && size >= 4);
            char file[4096]; path(file, sizeof(file), name, ".csv");
            FILE *trace = fopen(file, "w"); assert(trace);
            fputs("frame,mainTick,active,scriptWord,opcode,nativeTasks,spriteTasks,mainQueueRunning,mainQueueCallback,cpuPC,sound3,sound4,sound5,sound6\n", trace);
            const char *queue_pointer = getenv("HGSS_REFERENCE_MAIN_QUEUE_POINTER");
            uint32_t queue_address = queue_pointer ? (uint32_t)strtoul(queue_pointer, NULL, 0) : 0;
            assert(!queue_address || ram_span(size, queue_address, 4));
            const char *sound_pointer = getenv("HGSS_REFERENCE_SOUND_COUNTS");
            uint32_t sound_address = sound_pointer ? (uint32_t)strtoul(sound_pointer, NULL, 0) : 0;
            assert(!sound_probe || sound_address);
            assert(!sound_address || ram_span(size, sound_address, 7 * 0x24));
            bool patched = false, sound_started = false;
            uint64_t sound_start_frame = 0, sound_end_frame = 0;
            uint32_t sound_start_tick = 0, sound_end_tick = 0;
            FILE *particles = NULL;
            const char *rng_pointer = getenv("HGSS_REFERENCE_PARTICLE_RNG");
            uint32_t rng_address = rng_pointer ? (uint32_t)strtoul(rng_pointer, NULL, 0) : 0x021d4718;
            if (getenv("HGSS_REFERENCE_PARTICLE_TRACE")) {
                assert(ram_span(size, rng_address, 4));
                char particle_name[160]; snprintf(particle_name, sizeof(particle_name), "%s-particles", name);
                path(file, sizeof(file), particle_name, ".csv"); particles = fopen(file, "w"); assert(particles);
                fputs("frame,mainTick,rng,slot,manager,emitter,resource,emitterAge,emitterState,emitterOrder,child,particleOrder,age,life,x,y,z,vx,vy,vz,scale,rotation,texture,color,visibility,emitterX,emitterY,emitterZ\n", particles);
            }
            FILE *background = NULL;
            if (getenv("HGSS_REFERENCE_BACKGROUND_TRACE")) {
                char background_name[160]; snprintf(background_name, sizeof(background_name), "%s-background", name);
                path(file, sizeof(file), background_name, ".csv"); background = fopen(file, "w"); assert(background);
                fputs("frame,mainTick,selection,fadeParams,fadeTarget,var0,var1,var2,var3,var4,var5,var6,var7,var8,var9,opaque7,faded7,opaque9,faded9\n", background);
            }
            bool started = false, completed = false; unsigned tail = 0, captures = 0;
            held = 0;
            for (unsigned i = 0; i < n; ++i) {
                api_retro_run(); ++frame;
                uint32_t active = read_ram(ram, size, root + 0x10);
                uint32_t base = read_ram(ram, size, root + 0x14), pc = read_ram(ram, size, root + 0x18);
                if (sound_probe && active && !patched) {
                    assert(pc == base && ram_span(size, base, 41 * 4));
                    // Isolated RAM-only SSEQ probe: original play-SE22 and end4 handlers.
                    const uint32_t words[4] = {22, sound_id, 117, 4};
                    for (unsigned w = 0; w < 4; ++w) for (unsigned b = 0; b < 4; ++b)
                        ram[base - 0x02000000 + 37 * 4 + w * 4 + b] = (words[w] >> (b * 8)) & 255;
                    patched = true;
                }
                int word = active && pc >= base ? (int)((pc - base) / 4) : -1;
                uint32_t opcode = active ? read_ram(ram, size, pc) : 0;
                uint32_t counts = read_ram(ram, size, root + 0x8c);
                uint32_t busy = 2, callback = 0, regs[24] = {0}; //2 means queue observation was not configured.
                if (queue_address) {
                    uint32_t queue = read_ram(ram, size, queue_address);
                    assert(ram_span(size, queue, 52));
                    uint32_t running = read_ram(ram, size, queue + 44);
                    busy = running != queue + 4;
                    if (busy && ram_span(size, running, 28)) callback = read_ram(ram, size, running + 20);
                }
                if (debug_regs) debug_regs(regs);
                uint32_t sounds[4] = {0}, playing = 0;
                if (sound_address) for (unsigned player = 3; player <= 6; ++player) {
                    sounds[player - 3] = read_ram(ram, size, sound_address + player * 0x24) & 65535;
                    playing += sounds[player - 3];
                }
                uint32_t tick = read_ram(ram, size, control + 0x24);
                fprintf(trace, "%" PRIu64 ",%u,%u,%d,%u,%u,%u,%u,%u,%u,%u,%u,%u,%u\n", frame, tick, active, word, opcode, counts >> 16, read_ram(ram, size, root + 0x90) & 65535, busy, callback, regs[17], sounds[0], sounds[1], sounds[2], sounds[3]);
                if (sound_probe) {
                    if (playing && !sound_started) { sound_started = true; sound_start_frame = frame; sound_start_tick = tick; }
                    if (sound_started && !playing) { sound_end_frame = frame; sound_end_tick = tick; completed = true; break; }
                }
                if (particles) particle_trace(particles, ram, size, root, control, rng_address);
                if (background) background_trace(background, ram, size, root, control);
                if (active) started = true;
                if (started && !sound_probe) {
                    char tag[160]; snprintf(tag, sizeof(tag), "%s-%010" PRIu64, name, frame); screenshot(tag); ++captures;
                    if (!active && ++tail == post_frames) { completed = true; break; }
                }
            }
            fclose(trace);
            if (particles) fclose(particles);
            if (background) fclose(background);
            printf("CAPTURE started=%u completed=%u images=%u patched=%u soundStarted=%u startFrame=%" PRIu64 " endFrame=%" PRIu64 " startTick=%u endTick=%u\n",
                started, completed, captures, patched, sound_started, sound_start_frame, sound_end_frame, sound_start_tick, sound_end_tick);
        } else if (!strcmp(op, "battle")) {
            unsigned root, control;
            assert(sscanf(line, "%*s %u %x %x %127s", &n, &root, &control, name) == 4 && n <= 10000);
            unsigned char *ram = api_retro_get_memory_data(RETRO_MEMORY_SYSTEM_RAM);
            size_t size = api_retro_get_memory_size(RETRO_MEMORY_SYSTEM_RAM);
            uint32_t context = read_ram(ram, size, control + 0x2c);
            char file[4096]; path(file, sizeof(file), name, ".csv");
            FILE *trace = fopen(file, "w"); assert(trace);
            fputs("frame,mainTick,command,move,attacker,target,moveStatus,multiRemaining,active,scriptWord,playerHP,opponentHP,playerPP,opponentPP\n", trace);
            held = 0;
            for (unsigned i = 0; i < n; ++i) {
                api_retro_run(); ++frame;
                uint32_t active = read_ram(ram, size, root + 0x10);
                uint32_t base = read_ram(ram, size, root + 0x14), pc = read_ram(ram, size, root + 0x18);
                int word = active && pc >= base ? (int)((pc - base) / 4) : -1;
                fprintf(trace, "%" PRIu64 ",%u,%u,%u,%u,%u,%u,%u,%u,%d,%u,%u,%u,%u\n", frame,
                    read_ram(ram, size, control + 0x24), read_ram(ram, size, context + 8),
                    read_ram(ram, size, read_ram(ram, size, control + 0x5c)),
                    read_ram(ram, size, context + 0x64), read_ram(ram, size, context + 0x6c),
                    read_ram(ram, size, context + 0x216c), read_ram(ram, size, context + 0x217c) & 255, active, word,
                    read_ram(ram, size, read_ram(ram, size, control + 0x50)),
                    read_ram(ram, size, read_ram(ram, size, control + 0x54)),
                    read_ram(ram, size, read_ram(ram, size, control + 0x40)) & 255,
                    read_ram(ram, size, read_ram(ram, size, control + 0x44)) & 255);
                if (i % 2 == 0) {
                    char tag[160]; snprintf(tag, sizeof(tag), "%s-%010" PRIu64, name, frame); screenshot(tag);
                }
            }
            fclose(trace); printf("BATTLE frames=%u\n", n);
        } else if (!strcmp(op, "until")) {
            unsigned bytes;
            assert(sscanf(line, "%*s %u %u %llx %llx %u %u %127s", &n, &held, &address, &value, &bytes, &interval, name) == 7);
            assert(n <= 1000000 && held < 65536 && (bytes == 1 || bytes == 2 || bytes == 4));
            if (address >= 0x02000000) address -= 0x02000000;
            size_t size = api_retro_get_memory_size(RETRO_MEMORY_SYSTEM_RAM); assert(address <= size && bytes <= size - address);
            unsigned char *ram = api_retro_get_memory_data(RETRO_MEMORY_SYSTEM_RAM); assert(ram);
            bool matched = false;
            for (unsigned i = 0; i < n; ++i) {
                api_retro_run(); ++frame;
                if (interval && (i + 1) % interval == 0) {
                    char tag[160]; snprintf(tag, sizeof(tag), "%s-%010" PRIu64, name, frame); screenshot(tag);
                }
                uint64_t observed = 0;
                for (unsigned j = 0; j < bytes; ++j) observed |= (uint64_t)ram[address + j] << (8 * j);
                if (observed == value) { matched = true; break; }
            }
            held = 0; printf("MATCH %u\n", matched ? 1u : 0u);
        } else if (!strcmp(op, "shot")) {
            assert(sscanf(line, "%*s %127s", name) == 1); screenshot(name);
        } else if (!strcmp(op, "save") || !strcmp(op, "load")) {
            assert(sscanf(line, "%*s %127s", name) == 1);
            char file[4096]; path(file, sizeof(file), name, ".state");
            bool saving = !strcmp(op, "save"); FILE *f = fopen(file, saving ? "wb" : "rb"); assert(f);
            uint64_t header[3] = {UINT64_C(0x3146455253534748), frame, api_retro_serialize_size()};
            if (saving) { assert(fwrite(header, sizeof(header), 1, f) == 1); }
            else { assert(fread(header, sizeof(header), 1, f) == 1 && header[0] == UINT64_C(0x3146455253534748) && header[2] <= 100000000); }
            void *state = malloc(header[2]); assert(state);
            if (saving) { assert(api_retro_serialize(state, header[2])); assert(fwrite(state, header[2], 1, f) == 1); }
            else { assert(fread(state, header[2], 1, f) == 1); assert(api_retro_unserialize(state, header[2])); frame = header[1]; }
            free(state); fclose(f);
        } else if (!strcmp(op, "write") || !strcmp(op, "peek")) {
            int fields = sscanf(line, "%*s %llx %llx %u", &address, &value, &n);
            assert(fields == 3 && (n == 1 || n == 2 || n == 4));
            if (address >= 0x02000000) address -= 0x02000000;
            size_t size = api_retro_get_memory_size(RETRO_MEMORY_SYSTEM_RAM); assert(address <= size && n <= size - address);
            unsigned char *ram = api_retro_get_memory_data(RETRO_MEMORY_SYSTEM_RAM); assert(ram);
            if (!strcmp(op, "write")) for (unsigned i = 0; i < n; ++i) ram[address + i] = (value >> (8 * i)) & 255;
            else { value = 0; for (unsigned i = 0; i < n; ++i) value |= (uint64_t)ram[address + i] << (8 * i); printf("VALUE 0x%llx\n", value); }
        } else if (!strcmp(op, "regs")) {
            assert(debug_regs); uint32_t regs[24]; debug_regs(regs);
            printf("CPU pc=0x%08x lr=0x%08x sp=0x%08x cpsr=0x%08x\n", regs[17], regs[14], regs[13], regs[16]);
            printf("USER lr=0x%08x sp=0x%08x spsr_irq=0x%08x svc_lr=0x%08x svc_sp=0x%08x\n", regs[19], regs[18], regs[20], regs[22], regs[21]);
        } else if (!strcmp(op, "dump")) {
            assert(sscanf(line, "%*s %127s", name) == 1); char file[4096]; path(file, sizeof(file), name, ".ram");
            FILE *f = fopen(file, "wb"); assert(f); size_t size = api_retro_get_memory_size(RETRO_MEMORY_SYSTEM_RAM);
            assert(fwrite(api_retro_get_memory_data(RETRO_MEMORY_SYSTEM_RAM), size, 1, f) == 1); fclose(f);
            if (debug_dtcm) {
                path(file, sizeof(file), name, ".dtcm"); f = fopen(file, "wb"); assert(f);
                assert(fwrite(debug_dtcm(), 0x4000, 1, f) == 1); fclose(f);
            }
        } else if (!strcmp(op, "quit")) break;
        else { fprintf(stderr, "Unknown command: %s\n", op); return 1; }
        printf("FRAME %" PRIu64 " size=%ux%u format=%u\n", frame, width, height, format); fflush(stdout);
    }
    api_retro_unload_game(); api_retro_deinit(); dlclose(core); return 0;
}
