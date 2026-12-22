#!/usr/bin/env bash

# This script is to help create the macOS installation package for distribtuing
# the macOS app outside of the Mac App Store, using Developer ID Distribution.
#
# Run this script from the root of the eduVPN code repository.
#
# This command takes no arguments.
#
# This script takes its inputs from a config file:
#   Scripts/create_developer_id_installer_config
#
# A template for the config file is at:
#   Scripts/create_developer_id_installer_config_template.
#
# One of these configs can be used to make a release build:
#   Scripts/create_developer_id_installer_config_letsconnect_release
#   Scripts/create_developer_id_installer_config_eduvpn_release
# (by copying it to Scripts/create_developer_id_installer_config)
#
# See docs/PREPARING_FOR_A_DEVELOPER_ID_RELEASE.md before running this script.

SIGNING_INPUTS_FILE="Scripts/create_developer_id_installer_config"
if [ -f "${SIGNING_INPUTS_FILE}" ]; then
    source "${SIGNING_INPUTS_FILE}"
else
    echo "Error: '${SIGNING_INPUTS_FILE}' does not exist. Please copy from '${SIGNING_INPUTS_FILE}_template' and edit it."
    exit
fi

# Read min macOS deployment version from Xcode project file
XCODEPROJ_PKG="EduVPN/EduVPN.xcodeproj"
APPVERSION_XCCONFIG_FILE="EduVPN/xcconfig/AppVersion.xcconfig"
if [ -e ${APPVERSION_XCCONFIG_FILE} ]; then
	MIN_MACOS_VERSION=$(grep -w "MACOSX_DEPLOYMENT_TARGET" ${APPVERSION_XCCONFIG_FILE} | head -n 1 | cut -d';' -f1 | cut -d'=' -f2 |  tr -d ' ')
else
	echo "Can't find '${APPVERSION_XCCONFIG_FILE}'. Please run this script from the repo root directory."
	exit
fi
if [ -z "${MIN_MACOS_VERSION}" ]; then
    echo "Error: Could not figure out minimum macOS deployment version from '${XCODEPROJ_FILE}'"
    exit
fi

echo "Creating installation package with:"
echo "  Configured data:"
echo "    APP_NAME = ${APP_NAME}"
echo "    APP_ID = ${APP_ID}"
echo "    SIMPLIFIED_APP_NAME = ${SIMPLIFIED_APP_NAME}"
echo "    DEVELOPMENT_TEAM = ${DEVELOPMENT_TEAM}"
echo "    NOTARYTOOL_KEYCHAIN_PROFILE=${NOTARYTOOL_KEYCHAIN_PROFILE}"
echo "    APPLICATION_CERTIFICATE_CN=${APPLICATION_CERTIFICATE_CN}"
echo "    INSTALLER_CERTIFICATE_CN=${INSTALLER_CERTIFICATE_CN}"
echo "    APP_PROVISIONING_PROFILE_PATH=${APP_PROVISIONING_PROFILE_PATH}"
echo "    TUN_PROVISIONING_PROFILE_PATH=${TUN_PROVISIONING_PROFILE_PATH}"
echo "  Inferred data:"
echo "    MIN_MACOS_VERSION = ${MIN_MACOS_VERSION}"

if [ -z "${APP_NAME}" ]; then
    echo "Error: APP_NAME is not set in ${SIGNING_INPUTS_FILE}"
    exit
fi

if [ -z "${APP_ID}" ]; then
    echo "Error: APP_ID is not set in ${SIGNING_INPUTS_FILE}"
    exit
fi

if [ -z "${SIMPLIFIED_APP_NAME}" ]; then
    echo "Error: SIMPLIFIED_APP_NAME is not set in ${SIGNING_INPUTS_FILE}"
    exit
fi

if [ -z "${DEVELOPMENT_TEAM}" ]; then
    echo "DEVELOPMENT_TEAM is not set in ${SIGNING_INPUTS_FILE}"
    exit
fi

if [ -z "${NOTARYTOOL_KEYCHAIN_PROFILE}" ]; then
    echo "NOTARYTOOL_KEYCHAIN_PROFILE is not set in ${SIGNING_INPUTS_FILE}"
    exit
fi

if [ -z "${APPLICATION_CERTIFICATE_CN}" ]; then
    echo "APPLICATION_CERTIFICATE_CN is not set in ${SIGNING_INPUTS_FILE}"
    exit
fi

if [ -z "${INSTALLER_CERTIFICATE_CN}" ]; then
    echo "INSTALLER_CERTIFICATE_CN is not set in ${SIGNING_INPUTS_FILE}"
    exit
fi

if [ -z "${APP_PROVISIONING_PROFILE_PATH}" ]; then
    echo "APP_PROVISIONING_PROFILE_PATH is not set in ${SIGNING_INPUTS_FILE}"
    exit
fi

if [ -z "${TUN_PROVISIONING_PROFILE_PATH}" ]; then
    echo "TUN_PROVISIONING_PROFILE_PATH is not set in ${SIGNING_INPUTS_FILE}"
    exit
fi

if [ ! -f "${APP_PROVISIONING_PROFILE_PATH}" ]; then
    echo "File '${APP_PROVISIONING_PROFILE_PATH}' (set as APP_PROVISIONING_PROFILE_PATH) does not exist"
    exit
fi

if [ ! -f "${TUN_PROVISIONING_PROFILE_PATH}" ]; then
    echo "File '${TUN_PROVISIONING_PROFILE_PATH}' (set as TUN_PROVISIONING_PROFILE_PATH) does not exist"
    exit
fi

echo ""
echo "Cleaning up any files in dev_id_installer/${SIMPLIFIED_APP_NAME}"

rm -rf "dev_id_installer/${SIMPLIFIED_APP_NAME}"
mkdir -p "dev_id_installer/${SIMPLIFIED_APP_NAME}"

echo ""
echo -n "=====> Importing provisioning profiles"
date "+ (at %H:%M:%S)"
echo ""

PROV_PROF_DIR="dev_id_installer/${SIMPLIFIED_APP_NAME}/provisioning_profile"
APP_PROV_PROF_PLIST_FILE_PATH="${PROV_PROF_DIR}/app_provisioning_profile.plist"
TUN_PROV_PROF_PLIST_FILE_PATH="${PROV_PROF_DIR}/tun_provisioning_profile.plist"
mkdir -p "${PROV_PROF_DIR}"

security cms -D -i "${APP_PROVISIONING_PROFILE_PATH}" > "${APP_PROV_PROF_PLIST_FILE_PATH}"
APP_PROVISIONING_PROFILE_NAME=$(/usr/libexec/PlistBuddy -c "Print :Name" "${APP_PROV_PROF_PLIST_FILE_PATH}")
APP_PROVISIONING_PROFILE_UUID=$(/usr/libexec/PlistBuddy -c "Print :UUID" "${APP_PROV_PROF_PLIST_FILE_PATH}")

security cms -D -i "${TUN_PROVISIONING_PROFILE_PATH}" > "${TUN_PROV_PROF_PLIST_FILE_PATH}"
TUN_PROVISIONING_PROFILE_NAME=$(/usr/libexec/PlistBuddy -c "Print :Name" "${TUN_PROV_PROF_PLIST_FILE_PATH}")
TUN_PROVISIONING_PROFILE_UUID=$(/usr/libexec/PlistBuddy -c "Print :UUID" "${TUN_PROV_PROF_PLIST_FILE_PATH}")

if [ "${APP_PROVISIONING_PROFILE_UUID}" == "" ]; then
    echo "Cannot find UUID in app provisioning profile plist file ${APP_PROV_PROF_PLIST_FILE_PATH}"
    exit
fi

if [ "${TUN_PROVISIONING_PROFILE_UUID}" == "" ]; then
    echo "Cannot find UUID in tun provisioning profile plist file ${TUN_PROV_PROF_PLIST_FILE_PATH}"
    exit
fi

if [[ "${APP_PROVISIONING_PROFILE_UUID}" == Error* ]]; then
    echo "Error finding UUID in app provisioning profile plist file ${APP_PROV_PROF_PLIST_FILE_PATH}: ${APP_PROVISIONING_PROFILE_UUID}"
    exit
fi

if [[ "${TUN_PROVISIONING_PROFILE_UUID}" == Error* ]]; then
    echo "Error finding UUID in tun provisioning profile plist file ${TUN_PROV_PROF_PLIST_FILE_PATH}: ${TUN_PROVISIONING_PROFILE_UUID}"
    exit
fi

XCODE_PROVISIONING_PROFILES_DIR="${HOME}/Library/Developer/Xcode/UserData/Provisioning Profiles"

mkdir -p "${XCODE_PROVISIONING_PROFILES_DIR}"
cp "${APP_PROVISIONING_PROFILE_PATH}" "${XCODE_PROVISIONING_PROFILES_DIR}/${APP_PROVISIONING_PROFILE_UUID}.provisionprofile"
cp "${TUN_PROVISIONING_PROFILE_PATH}" "${XCODE_PROVISIONING_PROFILES_DIR}/${TUN_PROVISIONING_PROFILE_UUID}.provisionprofile"

echo "Imported provisioning profiles:"
echo "  App:    ${APP_PROVISIONING_PROFILE_NAME} (${APP_PROVISIONING_PROFILE_UUID})"
echo "  Tunnel: ${TUN_PROVISIONING_PROFILE_NAME} (${TUN_PROVISIONING_PROFILE_UUID})"

BUILD_ARCHIVE_DIR="dev_id_installer/${SIMPLIFIED_APP_NAME}/build_archive"
BUILD_ARCHIVE_FILE_PATH="${BUILD_ARCHIVE_DIR}/${SIMPLIFIED_APP_NAME}.xcarchive"

echo ""
echo -n "=====> Building archive \"${BUILD_ARCHIVE_FILE_PATH}\"..."
date "+ (at %H:%M:%S)"
echo ""
echo "Log written to: ${BUILD_ARCHIVE_DIR}/log"
echo ""

mkdir -p "${BUILD_ARCHIVE_DIR}"

if [ $? -ne 0 ]; then
    exit 1
fi

xcodebuild \
  -project "${XCODEPROJ_PKG}" \
  -scheme "${XCODE_SCHEME}" \
  -configuration "${XCODE_CONFIGURATION}" \
  -archivePath "${BUILD_ARCHIVE_FILE_PATH}" \
  -destination "generic/platform=macOS" \
  DEVELOPMENT_TEAM="${DEVELOPMENT_TEAM}" \
  CODE_SIGN_STYLE="Manual" \
  CODE_SIGN_IDENTITY="${APPLICATION_CERTIFICATE_CN}" \
  APP_PROVISIONING_PROFILE_NAME="${APP_PROVISIONING_PROFILE_NAME}" \
  TUN_PROVISIONING_PROFILE_NAME="${TUN_PROVISIONING_PROFILE_NAME}" \
  archive > "${BUILD_ARCHIVE_DIR}/log"

if [ $? -ne 0 ]; then
    exit 1
fi

EXPORT_APP_DIR="dev_id_installer/${SIMPLIFIED_APP_NAME}/export_app"
EXPOPT="${EXPORT_APP_DIR}/ExportOptions.plist"
EXPORT_APP_RESULT_PATH="${EXPORT_APP_DIR}/exported_app"
APP_FILENAME="${EXPORT_APP_RESULT_PATH}/${APP_NAME}.app"

echo ""
echo -n "=====> Exporting app to \"${APP_FILENAME}\"..."
date "+ (at %H:%M:%S)"
echo ""

mkdir -p "${EXPORT_APP_DIR}"

if [ $? -ne 0 ]; then
    exit 1
fi

echo "<?xml version=\"1.0\" encoding=\"UTF-8\"?>" > ${EXPOPT}
echo "<!DOCTYPE plist PUBLIC \"-//Apple//DTD PLIST 1.0//EN\" \"http://apple.com\">" >> ${EXPOPT}
echo "<plist version=\"1.0\">" >> ${EXPOPT}
echo "<dict>" >> ${EXPOPT}
echo "    <key>destination</key>" >> ${EXPOPT}
echo "    <string>export</string>" >> ${EXPOPT}
echo "    <key>method</key>" >> ${EXPOPT}
echo "    <string>developer-id</string>" >> ${EXPOPT}
echo "    <key>signingStyle</key>" >> ${EXPOPT}
echo "    <string>manual</string>" >> ${EXPOPT}
echo "    <key>signingCertificate</key>" >> ${EXPOPT}
echo "    <string>Developer ID Application</string>" >> ${EXPOPT}
echo "    <key>teamID</key>" >> ${EXPOPT}
echo "    <string>${DEVELOPMENT_TEAM}</string>" >> ${EXPOPT}
echo "    <key>provisioningProfiles</key>" >> ${EXPOPT}
echo "    <dict>" >> ${EXPOPT}
echo "        <key>${APP_ID}</key>" >> ${EXPOPT}
echo "        <string>${APP_PROVISIONING_PROFILE_NAME}</string>" >> ${EXPOPT}
echo "        <key>${APP_ID}.TunnelExtension</key>" >> ${EXPOPT}
echo "        <string>${TUN_PROVISIONING_PROFILE_NAME}</string>" >> ${EXPOPT}
echo "    </dict>" >> ${EXPOPT}
echo "</dict>" >> ${EXPOPT}
echo "</plist>" >> ${EXPOPT}

xcodebuild \
  -archivePath "${BUILD_ARCHIVE_FILE_PATH}" \
  -exportPath "${EXPORT_APP_RESULT_PATH}" \
  -exportOptionsPlist "${EXPOPT}" \
  -exportArchive

if [ $? -ne 0 ]; then
    exit 1
fi

echo ""
echo -n "=====> Notarizing app at \"${APP_FILENAME}\"..."
date "+ (at %H:%M:%S)"
echo ""

echo "Creating a zip bundle of the app at ${EXPORT_APP_RESULT_PATH}/${APP_NAME}.zip"
/usr/bin/ditto -c -k --keepParent "${APP_FILENAME}" "${EXPORT_APP_RESULT_PATH}/${APP_NAME}.zip"

if [ $? -ne 0 ]; then
    exit 1
fi

xcrun notarytool submit "${EXPORT_APP_RESULT_PATH}/${APP_NAME}.zip" --keychain-profile "${NOTARYTOOL_KEYCHAIN_PROFILE}" --wait

if [ $? -ne 0 ]; then
    exit 1
fi

echo ""
echo -n "=====> Adding notarization information to app at \"${APP_FILENAME}\"..."
date "+ (at %H:%M:%S)"
echo ""

xcrun stapler staple "${APP_FILENAME}"

if [ $? -ne 0 ]; then
    exit 1
fi

# Read app version from the app bundle
APP_VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "${APP_FILENAME}/Contents/Info.plist")
if [ -z "${APP_VERSION}" ]; then
    echo "Error: Could not figure out app version"
    exit
fi

echo ""
echo -n "=====> Checking exported and notarized app \"${APP_FILENAME}\"..."
date "+ (at %H:%M:%S)"
echo ""

if [ -e "${APP_FILENAME}" ]; then
    spctl -vvv --assess -t exec "${APP_FILENAME}" 2>&1 | tee /tmp/spctl_app.log
    if grep -q accepted /tmp/spctl_app.log; then
	echo "Appears to be notarized."
    else
        echo "Error: App \"${APP_FILENAME}\" is not notarized. Not creating installer." 1>&2; exit 1;
    fi
    rm -rf /tmp/spctl_app.log
else
    echo "Error: App \"${APP_FILENAME}\" not found. Not creating installer." 1>&2; exit 1;
fi

CREATE_INSTALLER_DIR="dev_id_installer/${SIMPLIFIED_APP_NAME}/create_installer"
PACKAGE_FILENAME="${CREATE_INSTALLER_DIR}/${SIMPLIFIED_APP_NAME}_${APP_VERSION}.pkg"
echo ""
echo -n "=====> Creating installer package \"${PACKAGE_FILENAME}\"..."
date "+ (at %H:%M:%S)"
echo ""

mkdir -p "${CREATE_INSTALLER_DIR}"

if [ $? -ne 0 ]; then
    exit 1
fi

INSTALLER_SCRIPTS_DIR="/tmp/${APP_ID}_developer_id_installer_scripts"
rm -rf "${INSTALLER_SCRIPTS_DIR}"
mkdir -p "${INSTALLER_SCRIPTS_DIR}"
PRE="${INSTALLER_SCRIPTS_DIR}/preinstall"
echo "#!/bin/sh" > ${PRE}
echo "date > /tmp/${APP_ID}_preinstall_script.log" >> ${PRE}
echo "codesign -dvvv \"/Applications/${APP_NAME}.app\" 2>&1 | grep -E \"^Identifier=\" -m 1 | grep -q -E \"^Identifier=${APP_ID}$\"" >> ${PRE}
echo "if [ \$? -eq 0 ]; then"  >> ${PRE}
echo "    echo \"Pre-existing version is installed at ${APP_NAME}.app instead of ${APP_NAME} (Developer ID).app. Attempting to remove ${APP_NAME}.app.\" >> /tmp/${APP_ID}_preinstall_script.log" >> ${PRE}
echo "    if pgrep -x -f \"/Applications/${APP_NAME}.app/Contents/MacOS/${APP_NAME}\"; then" >> ${PRE}
echo "        echo \"App ${APP_NAME}.app is running. Telling it to quit.\" >> /tmp/${APP_ID}_preinstall_script.log" >> ${PRE}
echo "        osascript -e 'tell application \"/Applications/${APP_NAME}.app\" to quit'" >> ${PRE}
echo "        command_status=\$?" >> ${PRE}
echo "        echo \"command_status = \$command_status\"  >> /tmp/${APP_ID}_preinstall_script.log" >> ${PRE}
echo "        if [ \"\$command_status\" -ne 0 ]; then" >> ${PRE}
echo "          echo \"exiting with status 1\" >> /tmp/${APP_ID}_preinstall_script.log" >> ${PRE}
echo "          exit 1" >> ${PRE}
echo "        fi" >> ${PRE}
echo "    else" >> ${PRE}
echo "        if pgrep -x \"${APP_ID}.TunnelExtension\"; then" >> ${PRE}
echo "            echo \"Tunnel is on, but app is not running. Continuing with attempt to remove.\" >> /tmp/${APP_ID}_preinstall_script.log" >> ${PRE}
echo "        fi" >> ${PRE}
echo "    fi" >> ${PRE}
echo "    rm -rf \"/Applications/${APP_NAME}.app\""  >> ${PRE}
echo "    if [ -d \"/Applications/${APP_NAME}.app\" ]; then" >> ${PRE}
echo "        echo \"Could not remove app at ${APP_NAME}.app\" >> /tmp/${APP_ID}_preinstall_script.log" >> ${PRE}
echo "    else" >> ${PRE}
echo "        echo \"Removed app at ${APP_NAME}.app\" >> /tmp/${APP_ID}_preinstall_script.log" >> ${PRE}
echo "    fi" >> ${PRE}
echo "fi" >> ${PRE}
echo "if pgrep -x -f \"/Applications/${APP_NAME} (Developer ID).app/Contents/MacOS/${APP_NAME}\"; then" >> ${PRE}
echo "    echo \"App is running. Telling it to quit.\" >> /tmp/${APP_ID}_preinstall_script.log" >> ${PRE}
echo "    osascript -e 'tell application \"/Applications/${APP_NAME} (Developer ID).app\" to quit'" >> ${PRE}
echo "    command_status=\$?" >> ${PRE}
echo "    echo \"command_status = \$command_status\"  >> /tmp/${APP_ID}_preinstall_script.log" >> ${PRE}
echo "    if [ \"\$command_status\" -ne 0 ]; then" >> ${PRE}
echo "      echo \"exiting with status 1\" >> /tmp/${APP_ID}_preinstall_script.log" >> ${PRE}
echo "      exit 1" >> ${PRE}
echo "    fi" >> ${PRE}
echo "else" >> ${PRE}
echo "    if pgrep -x \"${APP_ID}.TunnelExtension\"; then" >> ${PRE}
echo "        echo \"Tunnel is on, but app is not running. Continuing with installation.\" >> /tmp/${APP_ID}_preinstall_script.log" >> ${PRE}
echo "    fi" >> ${PRE}
echo "fi" >> ${PRE}
echo "echo \"exiting with status 0\" >> /tmp/${APP_ID}_preinstall_script.log" >> ${PRE}
echo "exit 0" >> ${PRE}

chmod +x ${PRE}

POST="${INSTALLER_SCRIPTS_DIR}/postinstall"
echo "#!/bin/sh" > ${POST}
echo "date > /tmp/${APP_ID}_postinstall_script.log" >> ${POST}
echo "echo \"Running: open \'/Applications/${APP_NAME} (Developer ID).app\' --args -from_installer\" >> /tmp/${APP_ID}_postinstall_script.log" >> ${POST}
echo "open \"/Applications/${APP_NAME} (Developer ID).app\" --args -from_installer"  >> ${POST}
echo "echo \"exiting with status 0\" >> /tmp/${APP_ID}_postinstall_script.log" >> ${POST}
echo "exit 0" >> ${POST}

chmod +x ${POST}

pkgbuild --root "${APP_FILENAME}" --identifier ${APP_ID} --version ${APP_VERSION} --install-location "/Applications/${APP_NAME} (Developer ID).app" --scripts "${INSTALLER_SCRIPTS_DIR}" --min-os-version ${MIN_MACOS_VERSION} --sign "${INSTALLER_CERTIFICATE_CN}" ${PACKAGE_FILENAME}

if [ $? -ne 0 ]; then
    exit 1
fi

echo ""
echo -n "=====> Notarizing installer package \"${PACKAGE_FILENAME}\"..."
date "+ (at %H:%M:%S)"
echo ""

xcrun notarytool submit ${PACKAGE_FILENAME} --keychain-profile "${NOTARYTOOL_KEYCHAIN_PROFILE}" --wait

if [ $? -ne 0 ]; then
    exit 1
fi

echo ""
echo -n "=====> Adding notarization information to installer package \"${PACKAGE_FILENAME}\"..."
date "+ (at %H:%M:%S)"
echo ""

xcrun stapler staple ${PACKAGE_FILENAME}

if [ $? -ne 0 ]; then
    exit 1
fi

echo ""
echo -n "=====> Checking installer package \"${PACKAGE_FILENAME}\"..."
date "+ (at %H:%M:%S)"
echo ""

if [ -e "${PACKAGE_FILENAME}" ]; then
    spctl -vvv --assess -t install "${PACKAGE_FILENAME}" 2>&1 | tee /tmp/spctl_installer.log
    if grep -q accepted /tmp/spctl_installer.log; then
	echo "Appears to be notarized."
    else
        echo "Error: \"${PACKAGE_FILENAME}\" is not notarized." 1>&2; exit 1;
    fi
    rm -rf /tmp/spctl_installer.log
else
    echo "Error: \"${PACKAGE_FILENAME}\" is not found." 1>&2; exit 1;
fi

if [ $? -ne 0 ]; then
    exit 1
fi

echo ""
echo -n "=====> Done"
date "+ (at %H:%M:%S)"
echo ""

echo "Notarized installation package is at: \"${PACKAGE_FILENAME}\""
