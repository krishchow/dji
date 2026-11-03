#import <AppKit/AppKit.h>
#import <IOBluetooth/IOBluetooth.h>
#import <IOKit/hidsystem/IOLLEvent.h>
#import <IOKit/hidsystem/ev_keymap.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

static CFMachPortRef eventTap;
static unsigned long events;
int runRFCOMMProbe(long seconds);

static void stamp(const char *kind) {
    struct timespec t;
    clock_gettime(CLOCK_REALTIME, &t);
    printf("%lld.%03ld %s", (long long)t.tv_sec, t.tv_nsec / 1000000, kind);
}

static const char *keyName(unsigned key) {
    switch (key) {
        case NX_KEYTYPE_SOUND_UP: return "volume_up";
        case NX_KEYTYPE_SOUND_DOWN: return "volume_down";
        case NX_KEYTYPE_MUTE: return "mute";
        case NX_KEYTYPE_PLAY: return "play_pause";
        default: return "other_aux_control";
    }
}

static CGEventRef onEvent(CGEventTapProxy proxy, CGEventType type,
                         CGEventRef event, void *context) {
    (void)proxy; (void)context;
    if (type == kCGEventTapDisabledByTimeout || type == kCGEventTapDisabledByUserInput) {
        stamp("TAP_REENABLE"); printf(" reason=%u\n", type);
        CGEventTapEnable(eventTap, true);
        return event;
    }
    if (type != NX_SYSDEFINED) return event;
    @autoreleasepool {
        NSEvent *ns = [NSEvent eventWithCGEvent:event];
        if (ns && ns.subtype == NX_SUBTYPE_AUX_CONTROL_BUTTONS) {
            unsigned data = (unsigned)ns.data1;
            unsigned key = data >> 16;
            unsigned state = (data >> 8) & 0xff;
            events++;
            stamp("MEDIA");
            printf(" key=%s keycode=%u state=0x%02x repeat=%u data1=0x%08x source=unattributed\n",
                   keyName(key), key, state, data & 1, data);
        }
    }
    return event; // Listen-only tap: never suppress or modify events.
}

static void inventory(void) {
    NSArray *paired = [IOBluetoothDevice pairedDevices];
    unsigned matches = 0;
    for (IOBluetoothDevice *device in paired) {
        NSString *name = device.name ?: @"";
        if ([name rangeOfString:@"DJI" options:NSCaseInsensitiveSearch].location == NSNotFound &&
            [name rangeOfString:@"Mic Mini" options:NSCaseInsensitiveSearch].location == NSNotFound)
            continue;
        matches++;
        stamp("BT_DEVICE");
        printf(" name=%s connected=%s cached_services=%lu\n", name.UTF8String,
               device.isConnected ? "yes" : "no", (unsigned long)device.services.count);
        for (IOBluetoothSDPServiceRecord *service in device.services) {
            stamp("BT_SERVICE");
            printf(" name=%s\n", ([service getServiceName] ?: @"unnamed").UTF8String);
            // Service classes, protocol list, profile list: no device addresses.
            for (NSNumber *attribute in @[@1, @4, @9]) {
                id data = [service getAttributeDataElement:attribute.unsignedShortValue];
                if (data) printf("  attribute=0x%04x %s\n", attribute.unsignedShortValue,
                                 [[data description] UTF8String]);
            }
        }
    }
    stamp("BT_INVENTORY"); printf(" matching_paired_devices=%u\n", matches);
    if (!matches)
        printf("No named DJI device visible in the paired-device cache. This can reflect permissions, sandbox restrictions, a renamed device, or pairing state; it does not prove Bluetooth is absent.\n");
}

int main(int argc, const char **argv) {
    @autoreleasepool {
        setvbuf(stdout, NULL, _IOLBF, 0);
        if (argc == 2 && strcmp(argv[1], "--request-access") == 0) {
            bool granted = CGRequestListenEventAccess();
            printf("MEDIA_ACCESS granted=%s\n", granted ? "true" : "false");
            if (!granted) printf("Check Input Monitoring for the requesting app, enable access, and relaunch it.\n");
            return granted ? 0 : 1;
        }
        bool rfcomm = argc > 1 && strcmp(argv[1], "--rfcomm") == 0;
        int position = rfcomm ? 2 : 1;
        char *end = NULL;
        long seconds = argc > position ? strtol(argv[position], &end, 10) : 60;
        if (argc > position + 1 || seconds < 1 || seconds > 3600 ||
            (argc > position && (!*argv[position] || *end))) {
            fprintf(stderr, "Usage: %s [--rfcomm] [seconds: 1..3600; default 60] | --request-access\n", argv[0]);
            return 2;
        }
        if (rfcomm) return runRFCOMMProbe(seconds);
        inventory();
        stamp("MEDIA_ACCESS"); printf(" granted=%s\n", CGPreflightListenEventAccess() ? "true" : "false");
        eventTap = CGEventTapCreate(kCGSessionEventTap, kCGHeadInsertEventTap,
            kCGEventTapOptionListenOnly, CGEventMaskBit(NX_SYSDEFINED), onEvent, NULL);
        if (!eventTap) {
            fprintf(stderr, "Cannot listen to media events. Run ./bt-probe --request-access in Terminal; this agent's sandbox may also prevent capture.\n");
            return 1;
        }
        CFRunLoopSourceRef source = CFMachPortCreateRunLoopSource(NULL, eventTap, 0);
        CFRunLoopAddSource(CFRunLoopGetCurrent(), source, kCFRunLoopDefaultMode);
        CGEventTapEnable(eventTap, true);
        stamp("LISTENING"); printf(" seconds=%ld media_controls_only source_unattributed=true\n", seconds);
        printf("Keep USB receiver unplugged. Press keyboard Volume Down once as a control, wait 10 seconds, then click transmitter Link five times.\n");
        CFRunLoopRunInMode(kCFRunLoopDefaultMode, (CFTimeInterval)seconds, false);
        stamp("SUMMARY"); printf(" media_events=%lu\n", events);
        CGEventTapEnable(eventTap, false);
        CFRunLoopRemoveSource(CFRunLoopGetCurrent(), source, kCFRunLoopDefaultMode);
        CFMachPortInvalidate(eventTap);
        CFRelease(source); CFRelease(eventTap);
        return 0;
    }
}
