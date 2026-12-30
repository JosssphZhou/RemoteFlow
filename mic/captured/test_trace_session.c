#include <assert.h>
#include <errno.h>
#include <stdio.h>
#define RF_TRACE_TEST
#include "TraceSession.h"

static CFPropertyListRef read_value(void) {
    return CFPreferencesCopyValue(TRACE_KEY, TRACE_DOMAIN, TRACE_USER, TRACE_HOST);
}
static void set_value(CFPropertyListRef value) {
    CFPreferencesSetValue(TRACE_KEY, value, TRACE_DOMAIN, TRACE_USER, TRACE_HOST);
    assert(CFPreferencesSynchronize(TRACE_DOMAIN, TRACE_USER, TRACE_HOST));
}

int main(void) {
    assert(read_value() == NULL);
    assert(begin_diagnostics());
    CFDictionaryRef active = read_value();
    assert(active && CFDictionaryGetCount(active) == 4);
    assert(CFDictionaryGetValue(active, CFSTR("HCIFileTraces")) == kCFBooleanFalse);
    assert(CFDictionaryGetValue(active, CFSTR("HCILiveTraces")) == kCFBooleanTrue);
    CFRelease(active);
    assert(end_diagnostics() && !read_value());
    assert(end_diagnostics() && reload_count == 2);
    set_value(CFSTR("Existing policy"));
    assert(begin_diagnostics() && end_diagnostics());
    assert(reload_count == 2);
    assert(CFEqual(read_value(), CFSTR("Existing policy")));
    set_value(NULL);
    assert(begin_diagnostics());
    set_value(CFSTR("New policy"));
    assert(end_diagnostics() && CFEqual(read_value(), CFSTR("New policy")));
    set_value(NULL);
    assert(begin_diagnostics());
    assert(!access(TRACE_MARKER, F_OK));
    assert(end_diagnostics() && read_value() == NULL);
    puts("PASS: temporary settings, opt-out for existing policy, preservation of external changes, restart cleanup");
}
