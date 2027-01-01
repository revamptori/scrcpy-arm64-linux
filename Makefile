# Build scrcpy for arm64 (aarch64) Linux.
#
# scrcpy is normally built with Meson; this Makefile only wraps that build so
# that a single "make" produces an arm64 Linux client. The C client is the only
# architecture-specific part: the Java server runs on Android and is the same
# for every host architecture.
#
# On an arm64 machine it builds natively. On any other machine it cross-compiles
# with an aarch64-linux-gnu toolchain (override with CROSS=1 / CROSS=0).
#
# Typical usage:
#   make                         # configure + build the arm64 client
#   make BUILD_TYPE=debug        # debug build
#   make STATIC=1 PORTABLE=1     # static, self-contained binary
#   make server                  # download the prebuilt server (v5.2) + verify it
#   make PREBUILT_SERVER=scrcpy-server
#   make install                 # install into PREFIX (default /usr/local)
#   make dist                    # stage a portable bundle in dist/arm64-linux
#   make clean                   # remove build/ output
#
# Cross-compiling (Debian/Ubuntu example):
#   sudo dpkg --add-architecture arm64
#   sudo apt update
#   sudo apt install build-essential meson ninja-build pkg-config \
#       gcc-aarch64-linux-gnu g++-aarch64-linux-gnu pkg-config-aarch64-linux-gnu \
#       libavformat-dev:arm64 libavcodec-dev:arm64 libavutil-dev:arm64 \
#       libswresample-dev:arm64 libavdevice-dev:arm64 libsdl3-dev:arm64 \
#       libusb-1.0-0-dev:arm64 libv4l-dev:arm64 libdrm-dev:arm64 libva-dev:arm64
#   make
#
# If the arm64 libraries live somewhere else (e.g. a sysroot), point
# PKG_CONFIG_LIBDIR / SYSROOT at them.
#
# Building the server from source instead of using the prebuilt one requires a
# JDK and the Android SDK, as described in doc/build.md:
#   make PREBUILT_SERVER= COMPILE_SERVER=true

# --- Configuration ---------------------------------------------------------

MESON      ?= meson
NINJA      ?= ninja

BUILD_TYPE ?= release
BUILDDIR   ?= build-arm64-linux
DISTDIR    ?= dist/arm64-linux
PREFIX     ?= /usr/local

# Native on arm64/aarch64, cross-compile everywhere else.
HOST_ARCH := $(shell uname -m)
ifneq ($(filter aarch64 arm64,$(HOST_ARCH)),)
CROSS ?= 0
else
CROSS ?= 1
endif

# Cross-compilation settings (ignored when CROSS=0).
# CROSS_FILE points at the checked-in Meson cross file. When CROSS_PREFIX,
# PKG_CONFIG or SYSROOT are overridden, a copy with those values is generated
# as $(CROSSDIR)/arm64.txt (git-ignored) and used instead.
CROSS_FILE   ?= cross_arm64.txt
CROSSDIR     ?= build-cross
CROSS_PREFIX ?= aarch64-linux-gnu-
SYSROOT      ?= /
PKG_CONFIG   ?= pkg-config

# Meson feature options.
STATIC         ?= false
PORTABLE       ?= false
V4L2           ?= true
USB            ?= true
VAAPI          ?= true
COMPILE_SERVER ?= false
PREBUILT_SERVER ?=
# Passed through to meson setup unchanged.
MESON_ARGS     ?=

# Strip/LTO are enabled for release builds (matching the official builds).
ifeq ($(BUILD_TYPE),release)
STRIP ?= true
LTO   ?= true
else
STRIP ?= false
LTO   ?= false
endif

# Server version expected by this client release (see install_release.sh).
SERVER_VERSION  := 5.2
SERVER_URL      := https://github.com/Genymobile/scrcpy/releases/download/v$(SERVER_VERSION)/scrcpy-server-v$(SERVER_VERSION)
SERVER_SHA256   := 24c077cb675b72adfa759e9d46a561585201a999fba172e196de85c71aae7e56

# --- Derived flags ---------------------------------------------------------

# Accept 1/true/yes/on as true (meson itself rejects anything but true/false).
ifeq ($(filter 1 true yes on TRUE YES ON,$(STATIC)),)
  M_STATIC := false
else
  M_STATIC := true
endif
ifeq ($(filter 1 true yes on TRUE YES ON,$(PORTABLE)),)
  M_PORTABLE := false
else
  M_PORTABLE := true
endif
ifeq ($(filter 1 true yes on TRUE YES ON,$(V4L2)),)
  M_V4L2 := false
else
  M_V4L2 := true
endif
ifeq ($(filter 1 true yes on TRUE YES ON,$(USB)),)
  M_USB := false
else
  M_USB := true
endif
ifeq ($(filter 1 true yes on TRUE YES ON,$(VAAPI)),)
  M_VAAPI := false
else
  M_VAAPI := true
endif
ifeq ($(filter 1 true yes on TRUE YES ON,$(STRIP)),)
  M_STRIP := false
else
  M_STRIP := true
endif
ifeq ($(filter 1 true yes on TRUE YES ON,$(LTO)),)
  M_LTO := false
else
  M_LTO := true
endif
ifeq ($(filter 1 true yes on TRUE YES ON,$(COMPILE_SERVER)),)
  M_COMPILE_SERVER := false
else
  M_COMPILE_SERVER := true
endif

ifneq ($(strip $(PREBUILT_SERVER)),)
  ifeq ($(wildcard $(PREBUILT_SERVER)),)
    $(error Prebuilt server '$(PREBUILT_SERVER)' not found (run 'make server'))
  endif
  M_PREBUILT_SERVER := $(abspath $(PREBUILT_SERVER))
else
  M_PREBUILT_SERVER :=
endif

# Server handling: explicit prebuilt file, else build from source, else try to
# use a scrcpy-server in the project root, else skip the server entirely (the
# client can still be built and the server installed separately).
ifneq ($(M_PREBUILT_SERVER),)
  SERVER_FLAGS := -Dcompile_server=false -Dprebuilt_server=$(M_PREBUILT_SERVER)
else ifeq ($(M_COMPILE_SERVER),true)
  SERVER_FLAGS := -Dcompile_server=true
else ifneq ($(wildcard scrcpy-server),)
  SERVER_FLAGS := -Dcompile_server=false -Dprebuilt_server=$(CURDIR)/scrcpy-server
else
  SERVER_FLAGS := -Dcompile_server=false
endif

MESON_FLAGS := \
	--buildtype=$(BUILD_TYPE) \
	--prefix=$(PREFIX) \
	-Dcompile_app=true \
	-Dstrip=$(M_STRIP) \
	-Db_lto=$(M_LTO) \
	-Dstatic=$(M_STATIC) \
	-Dportable=$(M_PORTABLE) \
	-Dv4l2=$(M_V4L2) \
	-Dusb=$(M_USB) \
	-Dvaapi=$(M_VAAPI) \
	$(SERVER_FLAGS) \
	$(MESON_ARGS)

ifeq ($(CROSS_PREFIX),aarch64-linux-gnu-)
  ifeq ($(SYSROOT),/)
    ifeq ($(PKG_CONFIG),pkg-config)
      GENERATE_CROSS_FILE := 0
    else
      GENERATE_CROSS_FILE := 1
    endif
  else
    GENERATE_CROSS_FILE := 1
  endif
else
  GENERATE_CROSS_FILE := 1
endif

ifeq ($(CROSS),0)
  CROSS_FLAGS :=
  BUILD_ENV   :=
  EFFECTIVE_CROSS_FILE :=
else
  ifeq ($(GENERATE_CROSS_FILE),1)
    GENERATED_CROSS_FILE := $(CROSSDIR)/arm64.txt
    EFFECTIVE_CROSS_FILE := $(GENERATED_CROSS_FILE)
  else
    GENERATED_CROSS_FILE :=
    EFFECTIVE_CROSS_FILE := $(CROSS_FILE)
  endif
  CROSS_FLAGS := --cross-file=$(EFFECTIVE_CROSS_FILE)
  # Point pkg-config at the arm64 libraries (Debian/Ubuntu multiarch layout by
  # default; override PKG_CONFIG_LIBDIR for a custom sysroot). Clear
  # PKG_CONFIG_SYSROOT_DIR so an inherited value cannot leak into the build.
  ifeq ($(SYSROOT),/)
    PKG_CONFIG_LIBDIR ?= /usr/lib/aarch64-linux-gnu/pkgconfig:/usr/share/pkgconfig
    PKG_CONFIG_SYSROOT_DIR ?=
  else
    PKG_CONFIG_LIBDIR ?= $(SYSROOT)/usr/lib/aarch64-linux-gnu/pkgconfig:$(SYSROOT)/usr/share/pkgconfig
    PKG_CONFIG_SYSROOT_DIR ?= $(SYSROOT)
  endif
  BUILD_ENV := PKG_CONFIG_LIBDIR="$(PKG_CONFIG_LIBDIR)" PKG_CONFIG_SYSROOT_DIR="$(PKG_CONFIG_SYSROOT_DIR)"
endif

CONFIG_STAMP := $(BUILDDIR)/.configured
CONFIG_ARGS  := $(CROSS_FLAGS) $(MESON_FLAGS) [$(BUILD_ENV)]

# --- Targets ---------------------------------------------------------------

.DEFAULT_GOAL := all

.PHONY: all configure build server install uninstall dist test clean distclean check-tools cross-file help

all: build

# Fail early with an actionable message when a prerequisite is missing.
check-tools:
	@command -v $(MESON) >/dev/null 2>&1 || { \
		echo "ERROR: '$(MESON)' not found. Install meson (e.g. 'pip install meson' or 'apt install meson')." >&2; \
		exit 1; }
	@command -v $(NINJA) >/dev/null 2>&1 || { \
		echo "ERROR: '$(NINJA)' not found. Install ninja (e.g. 'apt install ninja-build')." >&2; \
		exit 1; }
ifeq ($(CROSS),1)
	@command -v $(CROSS_PREFIX)gcc >/dev/null 2>&1 || { \
		echo "ERROR: '$(CROSS_PREFIX)gcc' not found. Install gcc-aarch64-linux-gnu or set CROSS_PREFIX." >&2; \
		exit 1; }
	@test -f $(CROSS_FILE) || { \
		echo "ERROR: cross file '$(CROSS_FILE)' not found." >&2; \
		exit 1; }
endif

cross-file: check-tools $(GENERATED_CROSS_FILE)
	@echo "Cross-compiling: $(CROSS) (host $(HOST_ARCH))"
	@echo "Cross file:      $(EFFECTIVE_CROSS_FILE)"
	@echo "Meson flags:     $(CROSS_FLAGS) $(MESON_FLAGS)"

# Generate a cross file variant when the toolchain prefix, pkg-config binary
# or sysroot differ from the defaults baked into cross_arm64.txt. The file is
# rewritten only when its content changes, so a plain "make" stays a no-op.
ifeq ($(if $(filter 1,$(CROSS)),$(filter 1,$(GENERATE_CROSS_FILE))),1)
$(GENERATED_CROSS_FILE): $(CROSS_FILE) FORCE
	@mkdir -p $(dir $@)
	@sed -e "s|^c = .*|c = '$(CROSS_PREFIX)gcc'|" \
		-e "s|^cpp = .*|cpp = '$(CROSS_PREFIX)g++'|" \
		-e "s|^ar = .*|ar = '$(CROSS_PREFIX)ar'|" \
		-e "s|^strip = .*|strip = '$(CROSS_PREFIX)strip'|" \
		-e "s|^pkg-config = .*|pkg-config = '$(PKG_CONFIG)'|" \
		-e "s|^sys_root = .*|sys_root = '$(SYSROOT)'|" \
		$(CROSS_FILE) > $@.tmp
	@if cmp -s $@.tmp $@; then rm -f $@.tmp; else \
		echo "Updated $@ (prefix $(CROSS_PREFIX), pkg-config $(PKG_CONFIG), sysroot $(SYSROOT))"; \
		mv $@.tmp $@; \
	fi
endif

.PHONY: FORCE
FORCE:

$(BUILDDIR):
	@mkdir -p $@

# Re-run meson setup only when the flags change; wipe a stale build dir when
# they do, so no meson reconfigure quirks leak in.
configure: check-tools $(GENERATED_CROSS_FILE)
	@new='$(CONFIG_ARGS)'; \
	if [ -n "$(EFFECTIVE_CROSS_FILE)" ] && [ -f "$(EFFECTIVE_CROSS_FILE)" ]; then \
		new="$$(printf '%s\n%s' "$$new" "$$(cat $(EFFECTIVE_CROSS_FILE))")"; \
	fi; \
	if [ -d $(BUILDDIR)/meson-private ] && [ -f $(CONFIG_STAMP) ] && [ "$$(cat $(CONFIG_STAMP))" = "$$new" ]; then \
		echo "Meson configuration unchanged."; \
	else \
		if [ -d $(BUILDDIR)/meson-private ]; then \
			echo "Build flags changed: reconfiguring $(BUILDDIR)"; \
			rm -rf $(BUILDDIR); \
		else \
			echo "Configuring $(BUILDDIR) (build type: $(BUILD_TYPE), cross: $(CROSS))"; \
		fi; \
		mkdir -p $(BUILDDIR); \
		env $(BUILD_ENV) $(MESON) setup $(BUILDDIR) $(CROSS_FLAGS) $(MESON_FLAGS) && \
			printf '%s\n' "$$new" > $(CONFIG_STAMP); \
	fi

build: configure
	env $(BUILD_ENV) $(NINJA) -C $(BUILDDIR)

# Download and verify the prebuilt server matching this release.
server:
	@if [ -f scrcpy-server ]; then \
		echo "scrcpy-server already present; verifying..."; \
	else \
		echo "Downloading $(SERVER_URL)"; \
		curl -fL --retry 3 -o scrcpy-server.tmp $(SERVER_URL) || \
		wget -O scrcpy-server.tmp $(SERVER_URL) || { rm -f scrcpy-server.tmp; exit 1; }; \
		mv scrcpy-server.tmp scrcpy-server; \
	fi
	@echo "$(SERVER_SHA256)  scrcpy-server" | sha256sum -c -

install: build
	env $(BUILD_ENV) $(NINJA) -C $(BUILDDIR) install

uninstall:
	env $(BUILD_ENV) $(NINJA) -C $(BUILDDIR) uninstall

# Stage a portable bundle (binary + server + icons + man page).
dist: build
	@rm -rf $(DISTDIR)
	@mkdir -p $(DISTDIR)
	cp $(BUILDDIR)/app/scrcpy $(DISTDIR)/
	@if [ -f $(BUILDDIR)/server/scrcpy-server ]; then \
		cp $(BUILDDIR)/server/scrcpy-server $(DISTDIR)/; \
	else \
		echo "WARNING: no scrcpy-server in build (run 'make server' then 'make dist')." >&2; \
	fi
	cp app/data/scrcpy.png app/data/disconnected.png $(DISTDIR)/
	cp app/scrcpy.1 LICENSE $(DISTDIR)/
	@echo "Bundle ready in $(DISTDIR)"

test: build
	env $(BUILD_ENV) $(NINJA) -C $(BUILDDIR) test

clean:
	rm -rf $(BUILDDIR) $(CROSSDIR)

distclean: clean
	rm -rf $(DISTDIR)

help:
	@echo "scrcpy arm64 Linux build"
	@echo
	@echo "Targets: all/build (default), configure, server, install, uninstall, dist, test, clean, distclean, help"
	@echo
	@echo "Variables:"
	@echo "  CROSS=0|1                 Native on arm64 / cross-compile elsewhere (default: $(CROSS))"
	@echo "  BUILD_TYPE=release        Meson build type (release, debug, debugoptimized, plain)"
	@echo "  BUILDDIR=...              Build directory (default: $(BUILDDIR))"
	@echo "  PREFIX=...                Install prefix (default: $(PREFIX))"
	@echo "  STATIC=1                  Use static dependencies"
	@echo "  PORTABLE=1                Look for scrcpy-server next to the executable"
	@echo "  V4L2=0 USB=0 VAAPI=0      Disable optional features"
	@echo "  COMPILE_SERVER=1          Build the Java server with Gradle (needs JDK + Android SDK)"
	@echo "  PREBUILT_SERVER=path      Use a prebuilt server file"
	@echo "  CROSS_PREFIX=...          Toolchain prefix (default: $(CROSS_PREFIX))"
	@echo "  CROSS_FILE=...            Meson cross file (default: $(CROSS_FILE))"
	@echo "  SYSROOT=...               Sysroot for the target libraries"
	@echo "  PKG_CONFIG_LIBDIR=...     pkg-config search path for arm64 .pc files"
	@echo "  MESON_ARGS=...            Extra flags appended to meson setup"
