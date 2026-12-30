#ifndef RF_TRACE_SESSION_H
#define RF_TRACE_SESSION_H

#include <CoreFoundation/CoreFoundation.h>
#include <fcntl.h>
#include <signal.h>
#include <spawn.h>
#include <sys/wait.h>
#include <unistd.h>

#ifdef RF_TRACE_TEST
#define TRACE_USER kCFPreferencesCurrentUser
#define TRACE_DOMAIN CFSTR("io.github.josssphzhou.RemoteFlow.Mic.IsolatedTest")
#define TRACE_MARKER "./test-lease"
static int reload_count;
static bool reload_bluetooth(void) { ++reload_count; return true; }
#else
#define TRACE_USER kCFPreferencesAnyUser
#define TRACE_DOMAIN CFSTR("com.apple.MobileBluetooth.debug")
#define TRACE_MARKER SUPPORT "/.live-session"
static bool reload_bluetooth(void)
{
    pid_t pid;
    char *const args[] = { "killall", "-USR1", "bluetoothd", NULL };
    char *const env[] = { "PATH=/usr/bin:/bin:/usr/sbin:/sbin", NULL };
    int status;
    if (posix_spawn(&pid, "/usr/bin/killall", NULL, NULL, args, env)) return false;
    while (waitpid(pid, &status, 0) < 0) if (errno != EINTR) return false;
    return WIFEXITED(status) && WEXITSTATUS(status) == 0;
}
#endif

#define TRACE_KEY CFSTR("HCITraces")
#define TRACE_HOST kCFPreferencesAnyHost

static CFDictionaryRef live_options(void)
{
    const void *keys[] = { CFSTR("StackDebugEnabled"), CFSTR("HCILiveTraces"),
                           CFSTR("HCIFileTraces"), CFSTR("RawAudioTrace") };
    const void *values[] = { kCFBooleanTrue, kCFBooleanTrue, kCFBooleanFalse, kCFBooleanTrue };
    return CFDictionaryCreate(NULL, keys, values, 4, &kCFTypeDictionaryKeyCallBacks,
                              &kCFTypeDictionaryValueCallBacks);
}

// A crash may leave the lease behind. Only undo our exact value, never a changed profile.
static bool end_diagnostics(void)
{
    if (access(TRACE_MARKER, F_OK)) return errno == ENOENT;
    if (!CFPreferencesSynchronize(TRACE_DOMAIN, TRACE_USER, TRACE_HOST)) return false;
    CFPropertyListRef current = CFPreferencesCopyValue(TRACE_KEY, TRACE_DOMAIN, TRACE_USER, TRACE_HOST);
    CFDictionaryRef options = live_options();
    const bool ours = current && CFEqual(options, current);
    CFRelease(options);
    if (current) CFRelease(current);
    if (ours) {
        CFPreferencesSetValue(TRACE_KEY, NULL, TRACE_DOMAIN, TRACE_USER, TRACE_HOST);
        if (!CFPreferencesSynchronize(TRACE_DOMAIN, TRACE_USER, TRACE_HOST)) return false;
    }
    if (!reload_bluetooth()) return false;
    return unlink(TRACE_MARKER) == 0;
}

static bool begin_diagnostics(void)
{
    if (!end_diagnostics() || !CFPreferencesSynchronize(TRACE_DOMAIN, TRACE_USER, TRACE_HOST)) return false;
    CFPropertyListRef current = CFPreferencesCopyValue(TRACE_KEY, TRACE_DOMAIN, TRACE_USER, TRACE_HOST);
    if (current) {
        CFRelease(current);
        return true;  // Use the system's existing policy as-is.
    }
    int marker = open(TRACE_MARKER, O_CREAT | O_EXCL | O_WRONLY | O_NOFOLLOW, 0600);
    if (marker < 0) return false;
    close(marker);
    CFDictionaryRef options = live_options();
    CFPreferencesSetValue(TRACE_KEY, options, TRACE_DOMAIN, TRACE_USER, TRACE_HOST);
    CFRelease(options);
    if (CFPreferencesSynchronize(TRACE_DOMAIN, TRACE_USER, TRACE_HOST) && reload_bluetooth()) return true;
    end_diagnostics();
    return false;
}
#endif
