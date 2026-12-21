export PATH := $(PATH):/usr/local/bin:/opt/homebrew/bin

# When called from Xcode, PLATFORM_NAME is set to the SDKROOT specified in the build settings
PLATFORM_NAME ?= macosx

# When called from Xcode, OBJROOT is set to a platform-agnostic path inside Xcode's derived data path
OBJROOT ?= lib

GOOS_macosx := darwin
GOOS_iphoneos := ios
GOOS_iphonesimulator := ios

export CGO_ENABLED := 1
export GOOS := $(GOOS_$(PLATFORM_NAME))

# When called from Xcode, IPHONEOS_DEPLOYMENT_TARGET / MACOSX_DEPLOYMENT_TARGET are set
# from the build settings. We pass the minimum OS version to the C compiler explicitly,
# rather than relying on clang reading these environment variables, because Go's build
# cache takes CGO_CFLAGS into account but not the environment variables. Without this,
# objects compiled earlier for a different minimum OS version get reused from the cache.
ifneq ($(IPHONEOS_DEPLOYMENT_TARGET),)
MIN_VERSION_FLAG_iphoneos := -miphoneos-version-min=$(IPHONEOS_DEPLOYMENT_TARGET)
MIN_VERSION_FLAG_iphonesimulator := -mios-simulator-version-min=$(IPHONEOS_DEPLOYMENT_TARGET)
endif
ifneq ($(MACOSX_DEPLOYMENT_TARGET),)
MIN_VERSION_FLAG_macosx := -mmacosx-version-min=$(MACOSX_DEPLOYMENT_TARGET)
endif
MIN_VERSION_FLAG := $(MIN_VERSION_FLAG_$(PLATFORM_NAME))

export CGO_CFLAGS := -isysroot $(SDKROOT) $(MIN_VERSION_FLAG)
export CGO_LDFLAGS := -isysroot $(SDKROOT) $(MIN_VERSION_FLAG)

# -tags=release is needed for libeduvpn-common to have server discovery info embedded in it
export GOFLAGS := -tags=release

EDUVPN_COMMON_OBJ_DIR := $(OBJROOT)/libeduvpn_common/$(PLATFORM_NAME)

build: $(EDUVPN_COMMON_OBJ_DIR)/libeduvpn_common.a
install: $(EDUVPN_COMMON_OBJ_DIR)/libeduvpn_common.a

$(OBJROOT)/libeduvpn_common/macosx/libeduvpn_common.a:
	mkdir -p $(OBJROOT)/libeduvpn_common/macosx
	echo "Building libeduvpn_common for $(PLATFORM_NAME) (GOOS: $(GOOS), GOARCH: amd64)"
	cd eduvpn-common && GOARCH=amd64 go build -v -o $(EDUVPN_COMMON_OBJ_DIR)/libeduvpn_common_amd64.a -buildmode=c-archive ./exports
	echo "Building libeduvpn_common for $(PLATFORM_NAME) (GOOS: $(GOOS), GOARCH: arm64)"
	cd eduvpn-common && GOARCH=arm64 go build -v -o $(EDUVPN_COMMON_OBJ_DIR)/libeduvpn_common_arm64.a -buildmode=c-archive ./exports
	echo "Merging libeduvpn_common archives for $(PLATFORM_NAME) with lipo"
	cd eduvpn-common && lipo -create -output "$@" $(EDUVPN_COMMON_OBJ_DIR)/libeduvpn_common_amd64.a $(EDUVPN_COMMON_OBJ_DIR)/libeduvpn_common_arm64.a


$(OBJROOT)/libeduvpn_common/iphoneos/libeduvpn_common.a:
	mkdir -p $(OBJROOT)/libeduvpn_common/iphoneos
	echo "Building libeduvpn_common for $(PLATFORM_NAME) (GOOS: $(GOOS), GOARCH: arm64)"
	cd eduvpn-common && GOARCH=arm64 go build -v -o $(EDUVPN_COMMON_OBJ_DIR)/libeduvpn_common.a -buildmode=c-archive ./exports

$(OBJROOT)/libeduvpn_common/iphonesimulator/libeduvpn_common.a:
	mkdir -p $(OBJROOT)/libeduvpn_common/iphonesimulator
	echo "Building libeduvpn_common for $(PLATFORM_NAME) (GOOS: $(GOOS), GOARCH: $(NATIVE_ARCH))"
	cd eduvpn-common && GOARCH=$(NATIVE_ARCH) go build -v -o $(EDUVPN_COMMON_OBJ_DIR)/libeduvpn_common.a -buildmode=c-archive ./exports
