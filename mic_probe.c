#include <CoreFoundation/CoreFoundation.h>
#include <IOKit/hid/IOHIDManager.h>
#include <IOKit/hidsystem/IOHIDLib.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

// Passive, device-scoped capture: never seize devices or send output reports.
static unsigned long reports = 0, values = 0;
static int devices = 0;

static const char *access_name(IOHIDAccessType access) {
    switch (access) {
        case kIOHIDAccessTypeGranted: return "granted";
        case kIOHIDAccessTypeDenied: return "denied";
        case kIOHIDAccessTypeUnknown: return "unknown";
        default: return "unrecognized";
    }
}

static void stamp(const char *kind) {
    struct timespec t;
    clock_gettime(CLOCK_REALTIME, &t);
    printf("%lld.%03ld %s", (long long)t.tv_sec, t.tv_nsec / 1000000, kind);
}

static void hex(const uint8_t *bytes, CFIndex count) {
    for (CFIndex i = 0; i < count; i++) printf("%02x", bytes[i]);
}

static void property(IOHIDDeviceRef device, CFStringRef key) {
    CFTypeRef value = IOHIDDeviceGetProperty(device, key);
    if (!value) { printf("?"); return; }
    CFStringRef description = CFCopyDescription(value);
    char buffer[512];
    if (CFStringGetCString(description, buffer, sizeof(buffer), kCFStringEncodingUTF8))
        printf("%s", buffer);
    CFRelease(description);
}

static void identity(IOHIDDeviceRef device) {
    printf(" device=%p product=", (void *)device);
    property(device, CFSTR(kIOHIDProductKey));
    printf(" transport=");
    property(device, CFSTR(kIOHIDTransportKey));
}

static void matched(void *context, IOReturn result, void *sender, IOHIDDeviceRef device) {
    (void)context; (void)sender;
    devices++;
    stamp("DEVICE"); identity(device);
    printf(" result=0x%08x\n", result);
    CFDataRef descriptor = IOHIDDeviceGetProperty(device, CFSTR(kIOHIDReportDescriptorKey));
    if (descriptor && CFGetTypeID(descriptor) == CFDataGetTypeID()) {
        stamp("DESCRIPTOR");
        printf(" hex="); hex(CFDataGetBytePtr(descriptor), CFDataGetLength(descriptor));
        printf("\n");
    }
}

static void removed(void *context, IOReturn result, void *sender, IOHIDDeviceRef device) {
    (void)context; (void)sender; (void)result;
    devices--;
    stamp("REMOVED"); identity(device); printf("\n");
}

static void report(void *context, IOReturn result, void *sender,
                   IOHIDReportType type, uint32_t reportID, uint8_t *bytes, CFIndex count) {
    (void)context;
    reports++;
    stamp("REPORT");
    printf(" sender=%p result=0x%08x type=%u id=0x%02x length=%ld hex=",
           sender, result, type, reportID, count);
    hex(bytes, count); printf("\n");
}

static void value(void *context, IOReturn result, void *sender, IOHIDValueRef input) {
    (void)context; (void)sender;
    values++;
    IOHIDElementRef element = IOHIDValueGetElement(input);
    CFIndex length = IOHIDValueGetLength(input);
    stamp("VALUE"); identity(IOHIDElementGetDevice(element));
    printf(" result=0x%08x report=0x%02x page=0x%04x usage=0x%04x",
           result, IOHIDElementGetReportID(element), IOHIDElementGetUsagePage(element),
           IOHIDElementGetUsage(element));
    if (length <= (CFIndex)sizeof(CFIndex))
        printf(" value=%ld", IOHIDValueGetIntegerValue(input));
    printf(" hex="); hex(IOHIDValueGetBytePtr(input), length); printf("\n");
}

int main(int argc, char **argv) {
    setvbuf(stdout, NULL, _IOLBF, 0);
    if (argc == 2 && strcmp(argv[1], "--request-access") == 0) {
        IOHIDAccessType before = IOHIDCheckAccess(kIOHIDRequestTypeListenEvent);
        stamp("INPUT_ACCESS"); printf(" before=%s\n", access_name(before));
        bool granted = IOHIDRequestAccess(kIOHIDRequestTypeListenEvent);
        IOHIDAccessType after = IOHIDCheckAccess(kIOHIDRequestTypeListenEvent);
        stamp("ACCESS_REQUEST"); printf(" granted=%s status=%s\n",
            granted ? "true" : "false", access_name(after));
        if (after != kIOHIDAccessTypeGranted) {
            printf("Enable the requesting app in System Settings > Privacy & Security > Input Monitoring.\n"
                   "It may be listed as your terminal app or mic-probe. Relaunch the requesting app after enabling access, then run the capture again.\n"
                   "A pending prompt can mean access is not granted yet; the return value alone does not prove denial.\n");
        }
        return after == kIOHIDAccessTypeGranted ? 0 : 1;
    }
    char *end = NULL;
    long seconds = argc > 1 ? strtol(argv[1], &end, 10) : 120;
    if (argc > 2 || seconds < 1 || seconds > 3600 || (argc > 1 && (!*argv[1] || *end))) {
        fprintf(stderr, "Usage: %s [seconds: 1..3600; default 120] | --request-access\n", argv[0]);
        return 2;
    }
    IOHIDManagerRef manager = IOHIDManagerCreate(kCFAllocatorDefault, kIOHIDOptionsTypeNone);
    int vendor = 0x2ca3, product = 0x4011;
    CFNumberRef vid = CFNumberCreate(NULL, kCFNumberIntType, &vendor);
    CFNumberRef pid = CFNumberCreate(NULL, kCFNumberIntType, &product);
    const void *keys[] = {CFSTR(kIOHIDVendorIDKey), CFSTR(kIOHIDProductIDKey)};
    const void *data[] = {vid, pid};
    CFDictionaryRef matching = CFDictionaryCreate(NULL, keys, data, 2,
        &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
    IOHIDManagerSetDeviceMatching(manager, matching);
    CFRelease(matching); CFRelease(vid); CFRelease(pid);
    IOHIDManagerRegisterDeviceMatchingCallback(manager, matched, NULL);
    IOHIDManagerRegisterDeviceRemovalCallback(manager, removed, NULL);
    IOHIDManagerRegisterInputReportCallback(manager, report, NULL);
    IOHIDManagerRegisterInputValueCallback(manager, value, NULL);
    IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetCurrent(), kCFRunLoopDefaultMode);
    IOReturn result = IOHIDManagerOpen(manager, kIOHIDOptionsTypeNone);
    stamp("OPEN"); printf(" result=0x%08x vendor=0x2ca3 product=0x4011 seconds=%ld\n", result, seconds);
    IOHIDAccessType access = IOHIDCheckAccess(kIOHIDRequestTypeListenEvent);
    stamp("INPUT_ACCESS"); printf(" status=%s\n", access_name(access));
    if (access != kIOHIDAccessTypeGranted) {
        stamp("NOTICE"); printf(" input-listening permission is not confirmed; silence cannot establish absence of device events\n");
    }
    if (result != kIOReturnSuccess) {
        fprintf(stderr, "Cannot open HID receiver. macOS privacy or process sandbox restrictions may block access.\n"
                "Run this binary in Terminal. If access is still denied, check System Settings > Privacy & Security > Input Monitoring for the launching app, then relaunch it.\n");
        CFRelease(manager);
        return 1;
    }
    stamp("LISTENING"); printf(" passive capture; press transmitter buttons separately\n");
    CFRunLoopRunInMode(kCFRunLoopDefaultMode, (CFTimeInterval)seconds, false);
    stamp("SUMMARY"); printf(" connected=%d reports=%lu values=%lu\n", devices, reports, values);
    IOHIDManagerUnscheduleFromRunLoop(manager, CFRunLoopGetCurrent(), kCFRunLoopDefaultMode);
    IOHIDManagerClose(manager, kIOHIDOptionsTypeNone);
    CFRelease(manager);
    return 0;
}
