# sh ./create_app_icon_resized_images.sh <source_image> <target_directory>

usage="sh create_app_icon_resized_images.sh <source_image> <target_directory>"

srcimg=$1
dstdir=$2

if [[ -z "$1" ]]; then
	echo "$usage"
	exit 1
fi

if [[ -z "$2" ]]; then
	echo "$usage"
	exit 1
fi

magick "${srcimg}" -resize 1024x1024 "${dstdir}/app_icon_1024x1024.png"
magick "${srcimg}" -resize 120x120 "${dstdir}/app_icon_120x120.png"
magick "${srcimg}" -resize 152x152 "${dstdir}/app_icon_152x152.png"
magick "${srcimg}" -resize 167x167 "${dstdir}/app_icon_167x167.png"
magick "${srcimg}" -resize 180x180 "${dstdir}/app_icon_180x180.png"
magick "${srcimg}" -resize 20x20 "${dstdir}/app_icon_20x20.png"
magick "${srcimg}" -resize 29x29 "${dstdir}/app_icon_29x29.png"
magick "${srcimg}" -resize 40x40 "${dstdir}/app_icon_40x40.png"
magick "${srcimg}" -resize 58x58 "${dstdir}/app_icon_58x58.png"
magick "${srcimg}" -resize 60x60 "${dstdir}/app_icon_60x60.png"
magick "${srcimg}" -resize 76x76 "${dstdir}/app_icon_76x76.png"
magick "${srcimg}" -resize 80x80 "${dstdir}/app_icon_80x80.png"
magick "${srcimg}" -resize 87x87 "${dstdir}/app_icon_87x87.png"
magick "${srcimg}" -resize 128x128 "${dstdir}/app_icon_128x128.png"
magick "${srcimg}" -resize 16x16 "${dstdir}/app_icon_16x16.png"
magick "${srcimg}" -resize 32x32 "${dstdir}/app_icon_32x32.png"
magick "${srcimg}" -resize 64x64 "${dstdir}/app_icon_64x64.png"
magick "${srcimg}" -resize 256x256 "${dstdir}/app_icon_256x256.png"
magick "${srcimg}" -resize 512x512 "${dstdir}/app_icon_512x512.png"
