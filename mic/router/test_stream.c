// Synthetic microphone input. Never touches Bluetooth, the real audio ring or audio hardware.
#include <assert.h>
#include <math.h>
#include <signal.h>
#include <notify.h>
#include <string.h>
#include <sys/wait.h>
#include <time.h>
#include <opus/opus.h>
#include "../driver/SiriRemoteMicIPC.h"

#ifndef SRM_OFFLINE_TEST
#error test_stream requires an isolated test ring
#endif

static char name[32];
static void cleanup(void) { shm_unlink(name); }

static void send_frame(FILE *pipe, const char *device, unsigned handle, int sequence) {
    static OpusEncoder *encoder;
    if (!encoder) {
        int error;
        encoder = opus_encoder_create(16000, 1, OPUS_APPLICATION_RESTRICTED_LOWDELAY, &error);
        assert(encoder && error == OPUS_OK);
        assert(opus_encoder_ctl(encoder, OPUS_SET_BITRATE(32000)) == OPUS_OK);
        assert(opus_encoder_ctl(encoder, OPUS_SET_VBR(0)) == OPUS_OK);
    }
    opus_int16 pcm[320];
    for (int i = 0; i < 320; ++i) {
        double t = (sequence * 320 + i) / 16000.0;
        pcm[i] = (opus_int16)((0.7 + 0.3 * sin(19 * t)) *
                  (9000 * sin(2 * M_PI * 180 * t) + 3500 * sin(2 * M_PI * 720 * t)));
    }
    unsigned char pdu[92] = {88, 0, 4, 0, 0x1B, 0x36, 0, 0xCA, 0x5B, sequence, sequence >> 8, 80};
    assert(opus_encode(encoder, pcm, 320, pdu + 12, 80) == 80);
    assert(pdu[12] == 0xB8);
    for (unsigned start = 0; start < sizeof pdu; start += 46) {
        unsigned header = handle | (start ? 0x1000 : 0x2000);
        const char *addr = handle == 0x401 ? "02:12:34:56:78:ac" : "02:12:34:56:78:ab";
        fprintf(pipe, "Jul 23 15:45:23.502\t%s\t%s\t0x%04X\tRECV\t%02X %02X 2E 00",
                addr, strcmp(device, "TESTREMOTE01") ? device : addr, handle, header & 255, header >> 8);
        for (unsigned i = start; i < start + 46; ++i) fprintf(pipe, " %02X", pdu[i]);
        fputs("\t\r\n", pipe);
    }
}

static void wait_for_frames(SRMSharedMemory *ring, unsigned count, unsigned active) {
    for (unsigned attempt = 0; attempt < 3000; ++attempt) {
        if (atomic_load(&ring->writeIndex) == count * 960 && atomic_load(&ring->producerActive) == active)
            return;
        usleep(1000);
    }
    fprintf(stderr, "Unexpected write index %llu, active %u\n",
            (unsigned long long)atomic_load(&ring->writeIndex), atomic_load(&ring->producerActive));
    exit(1);
}

int main(int argc, char **argv) {
    assert(argc == 2);
    char suffix[12];
    snprintf(suffix, sizeof suffix, ".r%08x", arc4random());
    assert(setenv("SRM_IPC_SUFFIX", suffix, 1) == 0);
    snprintf(name, sizeof name, "%s%s", SRM_SHM_NAME, suffix);
    int token = -1;
    char metricsName[128];
    snprintf(metricsName, sizeof metricsName, "io.github.josssphzhou.RemoteFlow.Mic.metrics.test%s", suffix);
    assert(notify_register_check(metricsName, &token) == NOTIFY_STATUS_OK);
    int fd = srm_open_writer_ring();
    assert(fd >= 0);
    atexit(cleanup);
    SRMSharedMemory *ring = mmap(NULL, sizeof *ring, PROT_READ, MAP_SHARED, fd, 0);
    assert(ring != MAP_FAILED);
    close(fd);
    for (int interrupt = 0; interrupt <= 1; ++interrupt) {
        int ends[2];
        assert(pipe(ends) == 0);
        pid_t child = fork();
        assert(child >= 0);
        if (child == 0) {
            if (dup2(ends[0], STDIN_FILENO) < 0) _exit(1);
            close(ends[0]);
            close(ends[1]);
            execl(argv[1], argv[1], "--live-remote", "--quiet", NULL);
            _exit(1);
        }
        close(ends[0]);
        FILE *writer = fdopen(ends[1], "w");
        assert(writer != NULL);
        for (int n = 0; n < 8192; ++n) fputc(' ', writer);
        send_frame(writer, "Apple TV Remote", 0x402, 700);
        send_frame(writer, "Siri Remote", 0x401, 800);
        fputs("Jul 23 15:45:23.502\t02:12:34:56:78:ab\t\t0x0406\tSEND\t00\t\n", writer);
        send_frame(writer, "TESTREMOTE01", 0x406, 0);
        send_frame(writer, "TESTREMOTE01", 0x406, 1);
        fflush(writer);
        wait_for_frames(ring, 2, 0);
        send_frame(writer, "Siri Remote", 0x408, 500);
        send_frame(writer, "TESTREMOTE01", 0x406, 2);
        fflush(writer);
        wait_for_frames(ring, 3, 1);
        assert(ring->sampleRate == 48000 && ring->channels == 1);
        double squares = 0;
        for (unsigned n = 0; n < 2880; ++n) squares += ring->ring[n] * ring->ring[n];
        double rms = sqrt(squares / 2880);
        assert(rms > 0.01 && rms <= 1);
        uint64_t start = clock_gettime_nsec_np(CLOCK_MONOTONIC);
        for (int n = 3; n < 503; ++n) send_frame(writer, "TESTREMOTE01", 0x406, n);
        fflush(writer);
        wait_for_frames(ring, 503, 1);
        double elapsed = (clock_gettime_nsec_np(CLOCK_MONOTONIC) - start) / 1e6;
        if (interrupt) assert(kill(child, SIGTERM) == 0);
        else fclose(writer);
        int status;
        assert(waitpid(child, &status, 0) == child && WIFEXITED(status));
        if (interrupt) fclose(writer);
        assert(WEXITSTATUS(status) == (interrupt ? 128 + SIGTERM : 0));
        assert(atomic_load(&ring->producerActive) == 0);
        uint64_t metrics;
        assert(notify_get_state(token, &metrics) == NOTIFY_STATUS_OK);
        assert((metrics >> 48) == 1013 && ((metrics >> 32) & 65535) == 1010);
        assert(((metrics >> 16) & 65535) == 503 && (metrics & 65535) == 503);
        printf("stream test: PASS, 503 split frames, 48 kHz mono RMS %.3f, 10s in %.1fms, %s\n",
               rms, elapsed, interrupt ? "SIGTERM" : "EOF");
    }
    notify_cancel(token);
    munmap(ring, sizeof *ring);
}
