CC = clang
CFLAGS = -std=c11 -Wall -Wextra -Werror -O2

.PHONY: all app probes test
all: app

app:
	bash scripts/build-app.sh

probes: mic-probe bt-probe

test:
	mkdir -p build/module-cache
	xcrun swiftc -swift-version 5 -warnings-as-errors -module-cache-path build/module-cache App/Shortcut.swift Tests/main.swift -framework AppKit -o build/core-tests
	./build/core-tests

mic-probe: mic_probe.c
	$(CC) $(CFLAGS) mic_probe.c -framework IOKit -framework CoreFoundation -o $@

bt-probe: bt_probe.m rfcomm_probe.m bt-probe-info.plist
	$(CC) -Wall -Wextra -Werror -O2 -fobjc-arc bt_probe.m rfcomm_probe.m -framework AppKit -framework IOBluetooth -Wl,-sectcreate,__TEXT,__info_plist,bt-probe-info.plist -o $@

.PHONY: clean
clean:
	rm -f mic-probe bt-probe
