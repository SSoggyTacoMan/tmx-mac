# Builds the TMX tools and the ETS2 plugin. Needs only the Xcode Command Line Tools.
#   make        build everything into build/
#   make test   build and run every test. Sends nothing to any device.

CFLAGS := -std=c11 -O2 -Wall -Wextra -Wshadow -Wconversion -Wno-sign-conversion
CXXFLAGS := -std=c++11 -O2 -Wall -Wextra -Wshadow
INC := -Isrc/common -Isrc/init -Isrc/watch -Isrc/ffb -Itools/probe
APPLE := -framework IOKit -framework CoreFoundation

SDK := third_party/scs_sdk_1_17/include
# ETS2 for Mac is x86_64 only, so the plugin and its test host are too.
GAME := -arch x86_64 -mmacosx-version-min=11.0
SAN := -g -fsanitize=address,undefined -fno-sanitize-recover=all

HEADERS := $(wildcard src/*/*.h tools/probe/*.h tests/*.h)
TOOLS := build/tmx-switch build/tmx-watch build/tmx-ffb build/tmx-decode build/usb_descriptors
TESTS := build/test_switch build/test_report build/test_usb_decode build/test_ffb build/test_wheel build/test_measure

all: $(TOOLS) build/tmxffb.dylib

build:
	mkdir -p $@

build/tmx-switch: src/init/main.c src/init/tmx_switch.c $(HEADERS) | build
	$(CC) $(CFLAGS) $(INC) $(filter %.c,$^) $(APPLE) -o $@

build/tmx-watch: src/watch/watch_main.c src/watch/tmx_report.c src/ffb/tmx_hid.c $(HEADERS) | build
	$(CC) $(CFLAGS) $(INC) $(filter %.c,$^) $(APPLE) -o $@

build/tmx-ffb: src/ffb/ffb_main.c src/ffb/measure.c src/ffb/tmx_wheel.c src/ffb/tmx_hid.c src/ffb/ffb_model.c src/watch/tmx_report.c $(HEADERS) | build
	$(CC) $(CFLAGS) $(INC) $(filter %.c,$^) $(APPLE) -o $@

build/tmx-decode: src/watch/decode_main.c src/watch/tmx_report.c src/common/hex.c $(HEADERS) | build
	$(CC) $(CFLAGS) $(INC) $(filter %.c,$^) -o $@

build/usb_descriptors: tools/probe/usb_descriptors.c tools/probe/usb_decode.c src/common/hex.c $(HEADERS) | build
	$(CC) $(CFLAGS) $(INC) $(filter %.c,$^) $(APPLE) -o $@

PLUGIN_C := ffb_model ffb_gate ffb_settings tmx_wheel wheel_output tmx_report
PLUGIN_CXX := src/telemetry/plugin.cpp src/telemetry/input.cpp
PLUGIN_OBJ := $(PLUGIN_C:%=build/x86_%.o)
PLUGIN_LINK = $(CXX) $(CXXFLAGS) $(GAME) -dynamiclib -fno-exceptions $(INC) -isystem $(SDK) $(filter %.cpp %.o,$^) $(APPLE) \
	-install_name @rpath/tmxffb.dylib -Wl,-exported_symbol,_scs_telemetry_init -Wl,-exported_symbol,_scs_telemetry_shutdown \
	-Wl,-exported_symbol,_scs_input_init -Wl,-exported_symbol,_scs_input_shutdown

build/x86_%.o: src/ffb/%.c $(HEADERS) | build
	$(CC) $(CFLAGS) $(GAME) -fPIC $(INC) -c $< -o $@

build/x86_tmx_report.o: src/watch/tmx_report.c $(HEADERS) | build
	$(CC) $(CFLAGS) $(GAME) -fPIC $(INC) -c $< -o $@

build/x86_fake_hid.o: tests/fake_hid.c $(HEADERS) | build
	$(CC) $(CFLAGS) $(GAME) -fPIC $(INC) -c $< -o $@

build/tmxffb.dylib: $(PLUGIN_CXX) $(PLUGIN_OBJ) build/x86_tmx_hid.o $(HEADERS)
	$(PLUGIN_LINK) -o $@
	codesign --force --sign - $@

# The same plugin with a fake wheel. This is the only one the tests load.
build/tmxffb_fake.dylib: $(PLUGIN_CXX) $(PLUGIN_OBJ) build/x86_fake_hid.o $(HEADERS)
	$(PLUGIN_LINK) -Wl,-exported_symbol,_fake_get -o $@

build/test_switch: tests/test_switch.c src/init/tmx_switch.c
build/test_report: tests/test_report.c src/watch/tmx_report.c src/common/hex.c
build/test_usb_decode: tests/test_usb_decode.c tools/probe/usb_decode.c src/common/hex.c
build/test_ffb: tests/test_ffb.c src/ffb/ffb_model.c src/ffb/ffb_gate.c src/ffb/ffb_settings.c
build/test_wheel: tests/test_wheel.c src/ffb/tmx_wheel.c src/ffb/ffb_model.c src/common/hex.c
build/test_measure: tests/test_measure.c src/ffb/measure.c src/ffb/tmx_wheel.c src/ffb/ffb_model.c
$(TESTS): $(HEADERS) | build
	$(CC) $(CFLAGS) $(SAN) $(INC) $(filter %.c,$^) -o $@

build/test_plugin: tests/test_plugin.cpp tests/check.h | build
	$(CXX) $(CXXFLAGS) $(GAME) -isystem $(SDK) $< -o $@

# Moves the wheel. Never run by "make test".
build/drive_sim: tests/drive_sim.cpp | build
	$(CXX) $(CXXFLAGS) $(GAME) -isystem $(SDK) $< -o $@

test: all $(TESTS) build/test_plugin build/tmxffb_fake.dylib
	@set -e; for t in $(TESTS); do ./$$t; done
	@./build/test_plugin build/tmxffb_fake.dylib
	@./tests/test_tools.sh
	@./tests/test_install.sh

clean:
	rm -rf build

.PHONY: all test clean
