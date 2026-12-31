# Builds the TMX tools and the ETS2 plugin. Needs only the Xcode Command Line Tools.
#   make        build everything into build/
#   make unit   run portable C tests on Linux or macOS.
#   make test   build and run every test. Sends nothing to any device.

CFLAGS := -std=c11 -O2 -Wall -Wextra -Wshadow -Wconversion -Wno-sign-conversion
CXXFLAGS := -std=c++11 -O2 -Wall -Wextra -Wshadow
INC := -Isrc/common -Isrc/init -Isrc/watch -Isrc/ffb -Itools/probe
APPLE := -framework IOKit -framework CoreFoundation

SDK := third_party/scs_sdk_1_17/include
# ETS2 for Mac is x86_64 only, so the plugin and its test host are too.
GAME := -arch x86_64 -mmacosx-version-min=11.0
SAN := -g -fsanitize=address,undefined -fno-sanitize-recover=all
# Extra flags for every Swift compile, such as coverage or a sanitizer.
SWIFTFLAGS :=

HEADERS := $(wildcard src/*/*.h tools/probe/*.h tests/*.h)
TOOLS := build/crossover-wheeld build/tmx-switch build/tmx-watch build/tmx-ffb build/tmx-decode build/usb_descriptors
UNIT_TESTS := build/test_switch build/test_report build/test_usb_decode build/test_ffb build/test_wheel build/test_measure
TESTS := $(UNIT_TESTS) build/test_lock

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

PLUGIN_C := ffb_model ffb_gate ffb_settings tmx_wheel wheel_output wheel_lock tmx_report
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

# Windows games: the service and the proxy from crossover-wheel. Its own code style, so its own warnings.
CW := third_party/crossover-wheel
CW_HEADERS := $(shell find $(CW) -name '*.h')
CW_FLAGS := -std=c11 -O2 -Wall -Wextra -I$(CW)/include -I$(CW)/src -I$(CW)/src/t150d -D_POSIX_C_SOURCE=200809L -D_DARWIN_C_SOURCE
CW_LIB := $(addprefix $(CW)/src/lib/,encode.c proto.c revs.c)
CW_DAEMON := $(addprefix $(CW)/src/t150d/,session.c log.c backend_fake.c wirequeue.c wheel_t150.c wheel_classic.c \
	wheel_g923.c wheel_g29.c mixer.c) $(CW_LIB)
CW_TESTS := $(addprefix build/cw/build/bin/,header_check encode_check proto_check daemon_check wirequeue_check mixer_check revs_check)

build/crossover-wheeld: $(CW)/src/t150d/main.c $(CW)/src/t150d/hid_darwin.c $(CW)/src/mac/bootswitch.c $(CW_DAEMON) $(CW_HEADERS) | build
	$(CC) $(CW_FLAGS) $(filter %.c,$^) $(APPLE) -o $@

$(CW_TESTS): build/cw/build/bin/%: $(CW)/tests/%.c $(CW_DAEMON) $(CW_HEADERS)
	@mkdir -p $(@D)
	$(CC) $(CW_FLAGS) $(filter %.c,$^) -o $@

build/cw/build/bin/socket_check: $(CW)/tests/socket_check.c $(CW_LIB) build/crossover-wheeld
	@mkdir -p $(@D) build/cw/tmp
	$(CC) $(CW_FLAGS) $(filter %.c,$^) -o $@
	cp build/crossover-wheeld $(@D)/

build/test_lock: tests/test_lock.c src/ffb/wheel_lock.c $(CW)/src/mac/bootswitch.c $(CW_DAEMON) $(CW_HEADERS) $(HEADERS) | build
	$(CC) $(CW_FLAGS) $(INC) $(filter %.c,$^) $(APPLE) -o $@

# The proxy that goes into a Windows game's folder. Needs mingw-w64 (brew install mingw-w64).
WINCC := x86_64-w64-mingw32-gcc
DLL_SRC := $(addprefix $(CW)/src/dll/,main.c device.c effect.c client.c leds.c) $(CW)/src/lib/proto.c $(CW)/src/lib/revs.c
DLL_FLAGS := -std=c11 -O2 -Wall -Wextra -I$(CW)/include -I$(CW)/src/dll -DT150_PROXY_VERSION=\"tmx-mac\"
DLL_LIBS := -static-libgcc -ldxguid -luuid -lole32 -lws2_32

# Without the compiler, a proxy that is already in build/ is used as it is.
ifneq ($(shell command -v $(firstword $(WINCC))),)
dll: build/t150-dinput8.dll build/dll_check.exe build/proxy_check.exe build/probe_dinput.exe

build/t150-dinput8.dll: $(DLL_SRC) $(CW)/src/dll/dinput8.def $(CW_HEADERS) | build
	$(WINCC) $(DLL_FLAGS) -shared -Wl,--no-insert-timestamp -o $@ $(DLL_SRC) $(CW)/src/dll/dinput8.def $(DLL_LIBS)

build/dll_check.exe build/proxy_check.exe: build/%.exe: $(CW)/tests/%.c $(DLL_SRC) $(CW_HEADERS) | build
	$(WINCC) $(DLL_FLAGS) -o $@ $< $(filter-out %/main.c,$(DLL_SRC)) $(DLL_LIBS)

build/probe_dinput.exe: $(CW)/src/tools/probe_dinput.c $(CW_HEADERS) | build
	$(WINCC) $(DLL_FLAGS) -DT150_BUILD_VERSION=\"tmx-mac\" -o $@ $< -ldinput8 $(DLL_LIBS)
else
dll build/t150-dinput8.dll:
	@[ -f build/t150-dinput8.dll ] || { echo "The Windows part needs mingw: brew install mingw-w64"; exit 1; }
endif

# The control panel. A finished app also has the Windows part, so that needs mingw-w64.
APP := build/TMX Control Panel.app
APP_ARCH := arm64 x86_64
APP_C := $(addprefix src/ffb/,ffb_gate.c ffb_model.c ffb_settings.c tmx_hid.c tmx_wheel.c wheel_lock.c wheel_output.c) src/watch/tmx_report.c
APP_PROGRAM := $(APP_ARCH:%=build/app/%/TMXControlPanel)

APP_SWIFT := $(wildcard app/Core/*.swift app/UI/*.swift)

build/app/%/TMXControlPanel: $(APP_SWIFT) app/bridge.h $(APP_C) $(HEADERS)
	@mkdir -p $(@D)
	cd $(@D) && $(CC) $(CFLAGS) -arch $* -mmacosx-version-min=13.0 $(INC:-I%=-I$(CURDIR)/%) -c $(APP_C:%=$(CURDIR)/%)
	swiftc -O -swift-version 5 -target $*-apple-macos13.0 -module-name TMXControlPanel -import-objc-header app/bridge.h \
		$(INC:-I%=-Xcc -I%) $(APP_SWIFT) $(@D)/*.o -framework IOKit -framework ScreenCaptureKit -o $@

# The logic of the control panel, without its window.
# The app's tests get the fake wheel in place of the code that reaches a real one.
TEST_APP_C := $(filter-out %/tmx_hid.c,$(APP_C)) tests/fake_hid.c
TEST_APP_SWIFT := $(wildcard tests/test_app*.swift app/Core/*.swift) app/UI/WheelShape.swift

build/test_app: $(TEST_APP_SWIFT) tests/test_bridge.h app/games.json app/bridge.h $(TEST_APP_C) $(HEADERS)
	@rm -rf build/test_app.o && mkdir -p build/test_app.o
	cd build/test_app.o && $(CC) $(CFLAGS) $(INC:-I%=-I$(CURDIR)/%) -c $(TEST_APP_C:%=$(CURDIR)/%)
	swiftc -swift-version 5 -module-name TMXTests -import-objc-header tests/test_bridge.h $(INC:-I%=-Xcc -I%) \
		-O $(SWIFTFLAGS) $(TEST_APP_SWIFT) build/test_app.o/*.o -framework IOKit -o $@

# The command line tools with the same fake wheel, so that what --confirm does can be tested.
build/fake-tmx-ffb: src/ffb/ffb_main.c src/ffb/measure.c src/ffb/tmx_wheel.c tests/fake_hid.c src/ffb/ffb_model.c src/watch/tmx_report.c $(HEADERS) | build
	$(CC) $(CFLAGS) $(INC) $(filter %.c,$^) $(APPLE) -o $@

build/fake-tmx-watch: src/watch/watch_main.c src/watch/tmx_report.c tests/fake_hid.c src/ffb/tmx_wheel.c src/ffb/ffb_model.c $(HEADERS) | build
	$(CC) $(CFLAGS) $(INC) $(filter %.c,$^) $(APPLE) -o $@

build/AppIcon.icns: app/icon.png | build
	rm -rf build/AppIcon.iconset && mkdir build/AppIcon.iconset
	for s in 16 32 128 256 512; do \
		sips -z $$s $$s app/icon.png --out build/AppIcon.iconset/icon_$${s}x$$s.png >/dev/null && \
		sips -z $$((s * 2)) $$((s * 2)) app/icon.png --out build/AppIcon.iconset/icon_$${s}x$$s@2x.png >/dev/null; \
	done
	iconutil -c icns build/AppIcon.iconset -o $@

app: $(APP_PROGRAM) build/AppIcon.icns build/tmx-switch build/crossover-wheeld build/tmxffb.dylib build/t150-dinput8.dll
	rm -rf "$(APP)"
	mkdir -p "$(APP)/Contents/MacOS" "$(APP)/Contents/Resources/bin" "$(APP)/Contents/Resources/crossover-wheel"
	cp app/Info.plist "$(APP)/Contents/"
	lipo -create $(APP_PROGRAM) -output "$(APP)/Contents/MacOS/TMXControlPanel"
	cp build/AppIcon.icns app/games.json install.sh LICENSE "$(APP)/Contents/Resources/"
	cp $(filter build/tmx% build/cross% build/t150%,$^) "$(APP)/Contents/Resources/bin/"
	cp $(CW)/install.sh $(CW)/LICENSE "$(APP)/Contents/Resources/crossover-wheel/"
	codesign --force --deep --sign - "$(APP)"

# Opens the app's windows for a moment, one after the other.
pictures: build/app/$(shell uname -m)/TMXControlPanel
	$< --icon app/icon.png
	$< --pictures build/pictures

dmg: app
	rm -rf build/dmg build/TMX-Control-Panel.dmg && mkdir build/dmg
	cp -R "$(APP)" build/dmg/ && ln -s /Applications build/dmg/Applications
	hdiutil create -quiet -volname "TMX Control Panel" -srcfolder build/dmg -format UDZO build/TMX-Control-Panel.dmg

.PHONY: all app dll dmg pictures unit test clean

build/test_switch: tests/test_switch.c src/init/tmx_switch.c
build/test_report: tests/test_report.c src/watch/tmx_report.c src/common/hex.c
build/test_usb_decode: tests/test_usb_decode.c tools/probe/usb_decode.c src/common/hex.c
build/test_ffb: tests/test_ffb.c src/ffb/ffb_model.c src/ffb/ffb_gate.c src/ffb/ffb_settings.c
build/test_wheel: tests/test_wheel.c src/ffb/tmx_wheel.c src/ffb/ffb_model.c src/common/hex.c
build/test_measure: tests/test_measure.c src/ffb/measure.c src/ffb/tmx_wheel.c src/ffb/ffb_model.c

unit: $(UNIT_TESTS)
	@set -e; for t in $^; do ./$$t; done

# Expose open_memstream with strict C11 on Linux.
$(UNIT_TESTS): $(HEADERS) | build
	$(CC) $(CFLAGS) -D_POSIX_C_SOURCE=200809L $(SAN) $(INC) $(filter %.c,$^) -lm -o $@

build/test_plugin: tests/test_plugin.cpp tests/check.h | build
	$(CXX) $(CXXFLAGS) $(GAME) -isystem $(SDK) $< -o $@

# Moves the wheel. Never run by "make test".
build/drive_sim: tests/drive_sim.cpp | build
	$(CXX) $(CXXFLAGS) $(GAME) -isystem $(SDK) $< -o $@

test: all build/test_app $(CW_TESTS) build/cw/build/bin/socket_check $(TESTS) build/test_plugin build/tmxffb_fake.dylib build/fake-tmx-ffb build/fake-tmx-watch
	@set -e; for t in $(TESTS); do ./$$t; done
	@./build/test_plugin build/tmxffb_fake.dylib
	@# A home folder of their own: the app's tests write settings.
	@home=$$(mktemp -d) && mkdir -p "$$home/Library/Application Support" && \
		{ env -u TMXFFB_SETTINGS HOME="$$home" CFFIXED_USER_HOME="$$home" ./build/test_app; status=$$?; rm -rf "$$home"; exit $$status; }
	@set -e; cd build/cw; for t in build/bin/*_check; do ./$$t; done
	@sh $(CW)/tests/install_check.sh
	@./tests/test_tools.sh
	@./tests/test_install.sh

clean:
	rm -rf build

