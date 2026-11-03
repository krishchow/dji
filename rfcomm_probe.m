#import <IOBluetooth/IOBluetooth.h>
#include <signal.h>
#include <stdio.h>
#include <time.h>

static volatile sig_atomic_t interrupted;
static void handleInterrupt(int number) { (void)number; interrupted = 1; }
static void stamp(const char *kind) {
    struct timespec t;
    clock_gettime(CLOCK_REALTIME, &t);
    printf("%lld.%03ld %s", (long long)t.tv_sec, t.tv_nsec / 1000000, kind);
}

@interface RFCOMMProbe : NSObject <IOBluetoothRFCOMMChannelDelegate>
@property(strong) NSMutableArray<IOBluetoothRFCOMMChannel *> *channels;
@property BOOL discoveryComplete;
@property unsigned opened;
@property unsigned packets;
@property unsigned long long bytes;
@end

@implementation RFCOMMProbe
- (instancetype)init {
    if ((self = [super init])) _channels = [NSMutableArray array];
    return self;
}
- (void)sdpQueryComplete:(IOBluetoothDevice *)device status:(IOReturn)status {
    if (self.discoveryComplete) return;
    self.discoveryComplete = YES;
    stamp("SDP_COMPLETE"); printf(" result=0x%08x\n", status);
    if (status != kIOReturnSuccess) return;
    NSMutableSet<NSNumber *> *seen = [NSMutableSet set];
    // Only the three service classes observed on this Mic Mini. No HFP connection.
    for (NSNumber *uuid in @[@0xe003, @0xe004, @0x1101]) {
        IOBluetoothSDPServiceRecord *service = [device getServiceRecordForUUID:
            [IOBluetoothSDPUUID uuid16:uuid.unsignedShortValue]];
        BluetoothRFCOMMChannelID channelID = 0;
        if (!service || [service getRFCOMMChannelID:&channelID] != kIOReturnSuccess) {
            stamp("SERVICE_UNAVAILABLE"); printf(" uuid=0x%04x\n", uuid.unsignedShortValue);
            continue;
        }
        if (channelID == 1 || channelID == 0 || [seen containsObject:@(channelID)]) continue;
        [seen addObject:@(channelID)];
        IOBluetoothRFCOMMChannel *channel = nil;
        IOReturn result = [device openRFCOMMChannelAsync:&channel withChannelID:channelID delegate:self];
        stamp("RFCOMM_OPEN_REQUEST");
        printf(" uuid=0x%04x channel=%u result=0x%08x\n", uuid.unsignedShortValue, channelID, result);
        if (result == kIOReturnSuccess && channel) [self.channels addObject:channel];
    }
}
- (void)rfcommChannelOpenComplete:(IOBluetoothRFCOMMChannel *)channel status:(IOReturn)status {
    stamp("RFCOMM_OPEN"); printf(" channel=%u result=0x%08x\n", channel.getChannelID, status);
    if (status == kIOReturnSuccess) {
        self.opened++;
        stamp("READY"); printf(" channel=%u receive_only=true\n", channel.getChannelID);
    }
}
- (void)rfcommChannelData:(IOBluetoothRFCOMMChannel *)channel data:(void *)data length:(size_t)length {
    self.packets++;
    self.bytes += length;
    stamp("RFCOMM_DATA"); printf(" channel=%u length=%zu hex=", channel.getChannelID, length);
    const unsigned char *bytes = data;
    for (size_t i = 0; i < length; i++) printf("%02x", bytes[i]);
    printf("\n");
}
- (void)rfcommChannelClosed:(IOBluetoothRFCOMMChannel *)channel {
    stamp("RFCOMM_CLOSED"); printf(" channel=%u\n", channel.getChannelID);
}
@end

int runRFCOMMProbe(long seconds) {
    NSMutableArray<IOBluetoothDevice *> *matches = [NSMutableArray array];
    for (IOBluetoothDevice *device in [IOBluetoothDevice pairedDevices]) {
        NSString *name = device.name ?: @"";
        if (device.isConnected && [name rangeOfString:@"DJI Mic Mini" options:NSCaseInsensitiveSearch].location != NSNotFound)
            [matches addObject:device];
    }
    if (matches.count != 1) {
        fprintf(stderr, "Expected exactly one connected paired DJI Mic Mini; visible matches=%lu. Check Bluetooth connection/permission or run in Terminal outside the agent sandbox.\n", (unsigned long)matches.count);
        return 1;
    }
    IOBluetoothDevice *device = matches.firstObject;
    RFCOMMProbe *probe = [[RFCOMMProbe alloc] init];
    stamp("TARGET"); printf(" name=%s seconds=%ld\n", device.name.UTF8String, seconds);
    printf("Opens advertised serial services; sends no application payloads. This is not a sniffer for existing OS connections.\n"
           "Wait for READY, then 10 seconds idle, then short-click Link five times two seconds apart. Let the probe finish.\n");
    IOReturn result = [device performSDPQuery:probe];
    stamp("SDP_REQUEST"); printf(" result=0x%08x\n", result);
    if (result != kIOReturnSuccess) return 1;
    interrupted = 0;
    void (*previousHandler)(int) = signal(SIGINT, handleInterrupt);
    double deadline = clock_gettime_nsec_np(CLOCK_MONOTONIC) / 1e9 + seconds;
    while (!interrupted && clock_gettime_nsec_np(CLOCK_MONOTONIC) / 1e9 < deadline) {
        @autoreleasepool { CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.25, false); }
    }
    stamp("SUMMARY"); printf(" discovery_complete=%s channels_opened=%u callbacks=%u bytes=%llu interrupted=%s\n",
        probe.discoveryComplete ? "yes" : "no", probe.opened, probe.packets, probe.bytes,
        interrupted ? "yes" : "no");
    for (IOBluetoothRFCOMMChannel *channel in probe.channels) {
        [channel setDelegate:nil];
        [channel closeChannel];
    }
    signal(SIGINT, previousHandler);
    return probe.opened ? 0 : 1;
}
