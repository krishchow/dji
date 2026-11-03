# Receiver diagnostics

Build with `make probes`. These programs are for investigation; the menu-bar app does not depend on them.

## USB

```sh
./mic-probe --request-access
./mic-probe 60 2>&1 | tee capture-usb.log
```

Run in Terminal with Input Monitoring allowed. Look for `INPUT_ACCESS status=granted` and a `DEVICE` line. Leave 10 seconds idle, then short-click the transmitter’s link button five times, two seconds apart. If needed, select the USB receiver in an audio application to establish an active audio session. Avoid touching other receiver controls during the test.

The verified signal is:

```text
press:   raw 060100; report=0x06 page=0x000c usage=0x00e9 value=1
release: raw 060000; report=0x06 page=0x000c usage=0x00e9 value=0
```

Raw and parsed callbacks describe the same event; do not count them twice. Four captured pairs were converted into a relative-time test fixture, without device names, timestamps, addresses, or serial numbers.

The receiver exposes consumer, telephony, and vendor-defined HID reports alongside audio and an accessory interface. Advertised report descriptors alone do not establish that a physical button emits a report. A silent capture with unconfirmed permission is inconclusive.

## Bluetooth research (unsupported by the app)

```sh
./bt-probe --request-access
./bt-probe 60 2>&1 | tee capture-bluetooth.log
./bt-probe --rfcomm 60 2>&1 | tee capture-bluetooth-rfcomm.log
```

Unplug the USB receiver and connect the transmitter directly. The default mode lists cached DJI service records and uses a listen-only macOS media-event tap. Press the keyboard Volume Down once as a positive control, wait 10 seconds, then try link clicks. Media events do not identify their source. The observed experiment captured keyboard controls but no mic-button events.

Observed Bluetooth Classic services include Handsfree on RFCOMM channel 1, two undecoded service UUIDs ending in `e003` and `e004` on channels 10/11, and Serial Port on channel 12. These are SDP records, not BLE GATT notifications. See [Bluetooth assigned numbers](https://www.bluetooth.com/specifications/assigned-numbers/).

`--rfcomm` refreshes SDP, resolves those three non-audio services, opens client connections, and logs incoming payloads. It sends discovery/connection handshakes but no application commands. It does not sniff the existing OS hands-free connection. Wait for `READY`; successful `OPEN_REQUEST` only means an asynchronous attempt started. The initial experiment had open requests but no completion callbacks before stopping; it did not establish open listening channels or absence of Bluetooth button traffic.

Raw logs can identify devices. They are ignored by Git. Share sanitized excerpts only.
