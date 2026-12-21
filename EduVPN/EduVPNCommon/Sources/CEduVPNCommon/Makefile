export PATH := $(PATH):/usr/local/bin:/opt/homebrew/bin

# When called from Xcode, PLATFORM_NAME is set to the SDKROOT specified in the build settings
PLATFORM_NAME ?= macosx

# When called from Xcode, OBJROOT is set to a platform-agnostic path inside Xcode's derived data path
OBJROOT ?= lib

GOOS_macosx := darwin
GOOS_iphoneos := ios
GOOS_iphonesimulator := ios
CGO_FLAGS_macosx := -isysroot $(SDKROOT) -mmacosx-version-min=${MACOSX_DEPLOYMENT_TARGET}
CGO_FLAGS_iphoneos := -isysroot $(SDKROOT) -mios-version-min=${IPHONEOS_DEPLOYMENT_TARGET}
CGO_FLAGS_iphoneosimulator := -isysroot $(SDKROOT) -mios-simulator-version-min=${IPHONEOS_DEPLOYMENT_TARGET}

export CGO_ENABLED := 1
export GOOS := $(GOOS_$(PLATFORM_NAME))
export CGO_CFLAGS := $(CGO_FLAGS_$(PLATFORM_NAME))
export CGO_LDFLAGS := $(CGO_FLAGS_$(PLATFORM_NAME))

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
	echo "Building libeduvpn_common for $(PLATFORM_NAME) (GOOS: $(GOOS), GOARCH: arm64, CGO_CFLAGS: $(CGO_CFLAGS))"
	cd eduvpn-common && GOARCH=arm64 go build -v -o $(EDUVPN_COMMON_OBJ_DIR)/libeduvpn_common.a -buildmode=c-archive ./exports

$(OBJROOT)/libeduvpn_common/iphonesimulator/libeduvpn_common.a:
	mkdir -p $(OBJROOT)/libeduvpn_common/iphonesimulator
	echo "Building libeduvpn_common for $(PLATFORM_NAME) (GOOS: $(GOOS), GOARCH: $(NATIVE_ARCH))"
	cd eduvpn-common && GOARCH=$(NATIVE_ARCH) go build -v -o $(EDUVPN_COMMON_OBJ_DIR)/libeduvpn_common.a -buildmode=c-archive ./exports
