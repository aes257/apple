export PATH := $(PATH):/usr/local/bin:/opt/homebrew/bin

# When called from Xcode, PLATFORM_NAME is set to the SDKROOT specified in the build settings
PLATFORM_NAME ?= macosx

# When called from Xcode, OBJROOT is set to a platform-agnostic path inside Xcode's derived data path
OBJROOT ?= lib

GOOS_macosx := darwin
GOOS_iphoneos := ios
GOARCH_macosx := $(NATIVE_ARCH)
GOARCH_iphoneos := arm64

# FIXME: Currently, the lib is built in macos for only the native arch.
#        This is fine for debug builds, but for release, we should
#        build for both amd64 and arm64 and merge them with lipo.

export CGO_ENABLED := 1
export GOOS := $(GOOS_$(PLATFORM_NAME))
export GOARCH := $(GOARCH_$(PLATFORM_NAME))

# -tags=release is needed for libeduvpn-common to have server discovery info embedded in it
export GOFLAGS := -tags=release

EDUVPN_COMMON_OBJ_DIR := $(OBJROOT)/libeduvpn_common/$(PLATFORM_NAME)

build: $(EDUVPN_COMMON_OBJ_DIR)/libeduvpn_common.a
install: $(EDUVPN_COMMON_OBJ_DIR)/libeduvpn_common.a

$(EDUVPN_COMMON_OBJ_DIR):
	mkdir -p $@

$(EDUVPN_COMMON_OBJ_DIR)/libeduvpn_common.a: $(EDUVPN_COMMON_OBJ_DIR)
	echo "Building libeduvpn_common for $(PLATFORM_NAME) (GOOS: $(GOOS), GOARCH: $(GOARCH))"
	cd eduvpn-common && go build -v -o $@ -buildmode=c-archive ./exports
