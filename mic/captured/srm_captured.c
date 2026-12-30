// RemoteFlow's optional input. Audio clients start the stream, never the login session.
#include <CoreAudio/CoreAudio.h>
#include <CoreFoundation/CoreFoundation.h>
#include <dispatch/dispatch.h>
#include <notify.h>
#include <os/log.h>
#include <signal.h>
#include <spawn.h>
#include <sys/wait.h>
#include "../driver/SiriRemoteMicIPC.h"

#define SUPPORT "/Library/Application Support/SiriRemoteMic"
#include "TraceSession.h"
#define ROUTER SUPPORT "/srm_router"
#define LOGGER SUPPORT "/PacketLogger.app/Contents/Resources/packetlogger"
#define NOTIFICATION "au.holodata.SiriRemoteMic.consumers"

static pid_t logger = -1, router = -1;
static int token;
static dispatch_source_t watchdog;
static bool stopping;
static unsigned retries;

static AudioDeviceID microphone(void)
{
    CFStringRef uid = CFSTR("SiriRemoteMic_UID");
    AudioDeviceID device = kAudioObjectUnknown;
    UInt32 size = sizeof device;
    AudioObjectPropertyAddress address = { kAudioHardwarePropertyTranslateUIDToDevice,
        kAudioObjectPropertyScopeGlobal, kAudioObjectPropertyElementMain };
    if (AudioObjectGetPropertyData(kAudioObjectSystemObject, &address, sizeof uid, &uid,
                                   &size, &device) != noErr) return kAudioObjectUnknown;
    return device;
}

static bool in_use(void)
{
    uint64_t count = 0;
    if (notify_get_state(token, &count) != NOTIFY_STATUS_OK || !count) return false;
    // The Darwin notification alone is untrusted. Confirm an actual recording client.
    AudioDeviceID device = microphone();
    UInt32 active = 0, size = sizeof active;
    AudioObjectPropertyAddress address = { kAudioDevicePropertyDeviceIsRunningSomewhere,
        kAudioObjectPropertyScopeGlobal, kAudioObjectPropertyElementMain };
    return device && AudioObjectGetPropertyData(device, &address, 0, NULL, &size, &active) == noErr && active;
}

static pid_t spawn_stream(const char *path, char *const argv[], int in, int out)
{
    posix_spawn_file_actions_t actions;
    posix_spawnattr_t flags;
    if (posix_spawn_file_actions_init(&actions)) return -1;
    if (posix_spawnattr_init(&flags)) {
        posix_spawn_file_actions_destroy(&actions);
        return -1;
    }
    char *const env[] = { "PATH=/usr/bin:/bin:/usr/sbin:/sbin", "HOME=/var/root", "LANG=C", NULL };
    pid_t pid = -1;
    if (posix_spawnattr_setflags(&flags, POSIX_SPAWN_CLOEXEC_DEFAULT) ||
        (in >= 0 ? posix_spawn_file_actions_adddup2(&actions, in, STDIN_FILENO)
                 : posix_spawn_file_actions_addopen(&actions, STDIN_FILENO, "/dev/null", O_RDONLY, 0)) ||
        (out >= 0 ? posix_spawn_file_actions_adddup2(&actions, out, STDOUT_FILENO)
                  : posix_spawn_file_actions_addopen(&actions, STDOUT_FILENO, "/dev/null", O_WRONLY, 0)) ||
        posix_spawn_file_actions_addopen(&actions, STDERR_FILENO, "/dev/null", O_WRONLY, 0) ||
        posix_spawn(&pid, path, &actions, &flags, argv, env)) pid = -1;
    posix_spawnattr_destroy(&flags);
    posix_spawn_file_actions_destroy(&actions);
    return pid;
}

static void stop_stream(void)
{
    if (logger <= 0 && router <= 0) { end_diagnostics(); return; }
    stopping = true;
    if (logger > 0) kill(logger, SIGKILL);
    if (router > 0) kill(router, SIGTERM);
    if (!end_diagnostics()) os_log_error(OS_LOG_DEFAULT, "RemoteFlow could not restore Bluetooth diagnostics");
}

static void start_stream(void)
{
    int fds[2];
    if (router > 0 || logger > 0 || pipe(fds)) return;
    if (!begin_diagnostics()) { close(fds[0]); close(fds[1]); return; }
    stopping = false;
    char *const reader[] = { ROUTER, "--live-remote", "--quiet", NULL };
    char *const writer[] = { LOGGER, "convert", "-s", "-f", "anhdtr", NULL };
    router = spawn_stream(ROUTER, reader, fds[0], -1);
    if (router > 0) logger = spawn_stream(LOGGER, writer, -1, fds[1]);
    close(fds[0]);
    close(fds[1]);
    if (router <= 0 || logger <= 0) {
        os_log_error(OS_LOG_DEFAULT, "RemoteFlow Mic could not start its audio services");
        stop_stream();
    }
}

static void reconcile(void)
{
    if (in_use()) {
        if (logger < 0 && router < 0 && retries < 4) { ++retries; start_stream(); }
        return;
    }
    stop_stream();
    uint64_t count = 0;
    if ((notify_get_state(token, &count) || !count) && access(TRACE_MARKER, F_OK)) {
        dispatch_source_set_timer(watchdog, DISPATCH_TIME_FOREVER, DISPATCH_TIME_FOREVER, 0);
        retries = 0;
    }
}

static void demand_changed(void)
{
    retries = 0;
    dispatch_source_set_timer(watchdog, dispatch_time(DISPATCH_TIME_NOW, 150 * NSEC_PER_MSEC),
                              NSEC_PER_SEC, 20 * NSEC_PER_MSEC);
    reconcile();
}

int main(int argc, char **argv)
{
    if (argc == 2 && !strcmp(argv[1], "--device")) return microphone() ? 0 : 1;
    if (geteuid() != 0 || srm_prepare_ring() != 0) {
        perror("Cannot prepare Siri Remote Mic");
        return 1;
    }
    if (argc == 2 && !strcmp(argv[1], "--prepare")) return 0;
    if (!end_diagnostics()) return 1;
    if (argc == 2 && !strcmp(argv[1], "--restore")) return 0;
    if (argc != 1 || access(LOGGER, X_OK) || access(ROUTER, X_OK)) return 1;
    dispatch_queue_t queue = dispatch_get_main_queue();
    watchdog = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, queue);
    dispatch_source_set_event_handler(watchdog, ^{ reconcile(); });
    dispatch_resume(watchdog);
    dispatch_source_t exited = dispatch_source_create(DISPATCH_SOURCE_TYPE_SIGNAL, SIGCHLD, 0, queue);
    dispatch_source_set_event_handler(exited, ^{
        pid_t pid;
        while ((pid = waitpid(-1, NULL, WNOHANG)) > 0) {
            if (pid == router) router = -1;
            if (pid == logger) logger = -1;
            if (!stopping) {
                os_log_error(OS_LOG_DEFAULT, "RemoteFlow Mic stream ended. Check the remote and Bluetooth capture authorization.");
                stop_stream();
            }
        }
    });
    dispatch_resume(exited);
    signal(SIGTERM, SIG_IGN);
    dispatch_source_t term = dispatch_source_create(DISPATCH_SOURCE_TYPE_SIGNAL, SIGTERM, 0, queue);
    dispatch_source_set_event_handler(term, ^{ stop_stream(); _exit(0); });
    dispatch_resume(term);
    if (notify_register_dispatch(NOTIFICATION, &token, queue, ^(int t) {
        (void)t;
        demand_changed();
    }) != NOTIFY_STATUS_OK) return 1;
    demand_changed();
    dispatch_main();
}
