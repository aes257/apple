#!/usr/bin/env bash

# This script is to help create the macOS installation package for distribtuing
# the macOS app outside of the Mac App Store, using Developer ID Distribution.
#
# Run this script from the root of the eduVPN code repository.
#
# Get an app-specific password from appleid.apple.com and pass that as the argument for the -p switch.
#
# For eduVPN, run:
#   ./Scripts/create_eduvpn_installer_macos.sh -n eduvpn -u <apple-id> -p <password> <path_to_notarized_app.app>
#
# For Let's Connect, run:
#   ./Scripts/create_eduvpn_installer_macos.sh -n letsconnect -u <apple-id> -p <password> <path_to_notarized_app.app>
#
# For govVPN, run:
#   ./Scripts/create_eduvpn_installer_macos.sh -n govvpn -u <apple-id> -p <password> <path_to_notarized_app.app>


usage() { echo "Usage: $0 -n <eduvpn|letsconnect|govvpn> -u <apple-id> -p <apple-id-password> <path_to_notarized_app.app>" 1>&2; exit 1; }

SIGNING_INPUTS_FILE="Scripts/create_developer_id_installer_config"
if [ -f "${SIGNING_INPUTS_FILE}" ]; then
    source "${SIGNING_INPUTS_FILE}"
else
    echo "Error: '${SIGNING_INPUTS_FILE}' does not exist. Please copy from '${SIGNING_INPUTS_FILE}_template' and edit it."
    exit
fi

# Read app version from AppVersion.xcconfig
APPVERSION_XCCONFIG="EduVPN/xcconfig/AppVersion.xcconfig"
if [ -e ${APPVERSION_XCCONFIG} ]; then
	APP_VERSION=$(grep -w "^APP_MARKETING_VERSION" ${APPVERSION_XCCONFIG} | cut -d'=' -f2 | tr -d ' ')
else
	echo "Can't find '${APPVERSION_XCCONFIG}'. Please run this script from the repo root directory."
	exit
fi
if [ -z "${APP_VERSION}" ]; then
    echo "Error: Could not figure out app version from '${APPVERSION_XCCONFIG}'"
    exit
fi

# Read min macOS deployment version from Xcode project file
XCODEPROJ_FILE="EduVPN/EduVPN.xcodeproj/project.pbxproj"
if [ -e ${XCODEPROJ_FILE} ]; then
	MIN_MACOS_VERSION=$(grep -w "MACOSX_DEPLOYMENT_TARGET" ${XCODEPROJ_FILE} | head -n 1 | cut -d';' -f1 | cut -d'=' -f2 |  tr -d ' ')
else
	echo "Can't find '${XCODEPROJ_FILE}'. Please run this script from the repo root directory."
	exit
fi
if [ -z "${MIN_MACOS_VERSION}" ]; then
    echo "Error: Could not figure out minimum macOS deployment version from '${XCODEPROJ_FILE}'"
    exit
fi

while getopts ":n:u:p:" o; do
    case "${o}" in
        n)
            n=${OPTARG}
            ((n == "eduvpn" || n == "letsconnect" || n == "govvpn")) || usage
            ;;
        u)
            u=${OPTARG}
            ;;
        p)
            p=${OPTARG}
            ;;
        *)
            usage
            ;;
    esac
done


shift $((OPTIND - 1))

APP_FILENAME=$1
shift

if [ -z "${n}" ] || [ -z "${u}" ] || [ -z "${p}" ] || [ -z "${APP_FILENAME}" ]; then
    usage
fi

if [ ! -e "${APP_FILENAME}" ]; then
    echo "Error: ${APP_FILENAME} does not exist"
    exit
fi

case "${n}" in
    eduvpn)
        APP_NAME=${EDUVPN_APP_NAME}
        APP_ID=${EDUVPN_APP_ID}
        DEVELOPMENT_TEAM=${EDUVPN_DEVELOPMENT_TEAM}
	CERTIFICATE_CN=${EDUVPN_INSTALLER_CERTIFICATE_CN}
	;;
    letsconnect)
        APP_NAME=${LETSCONNECT_APP_NAME}
        APP_ID=${LETSCONNECT_APP_ID}
        DEVELOPMENT_TEAM=${LETSCONNECT_DEVELOPMENT_TEAM}
	CERTIFICATE_CN=${LETSCONNECT_INSTALLER_CERTIFICATE_CN}
	;;
    govvpn)
        APP_NAME=${GOVVPN_APP_NAME}
        APP_ID=${GOVVPN_APP_ID}
        DEVELOPMENT_TEAM=${GOVVPN_DEVELOPMENT_TEAM}
	CERTIFICATE_CN=${GOVVPN_INSTALLER_CERTIFICATE_CN}
esac

echo "Creating installation package with:"
echo "  APP_NAME = ${APP_NAME}"
echo "  APP_ID = ${APP_ID}"
echo "  DEVELOPMENT_TEAM = ${DEVELOPMENT_TEAM}"
echo "  CERTIFICATE_CN=${CERTIFICATE_CN}"
echo "  APP_VERSION = ${APP_VERSION}"
echo "  MIN_MACOS_VERSION = ${MIN_MACOS_VERSION}"

if [ -z "${APP_NAME}" ]; then
    echo "Error: APP_NAME is not set for ${n} in the script"
    exit
fi
if [ -z "${APP_ID}" ]; then
    echo "Error: APP_ID is not set for ${n} in the script"
    exit
fi

if [ -z "${DEVELOPMENT_TEAM}" ]; then
    echo "DEVELOPMENT_TEAM is not set for ${n} in the script"
    exit
fi

if [ -z "${CERTIFICATE_CN}" ]; then
    echo "CERTIFICATE_CN is not set for ${n} in the script"
    exit
fi

echo ""
echo -n "-> Checking app \"${APP_FILENAME}\"..."
date "+ (at %H:%M:%S)"

if [ -e "${APP_FILENAME}" ]; then
    spctl -vvv --assess -t exec "${APP_FILENAME}" 2>&1 | tee /tmp/spctl_app.log
    if grep -q accepted /tmp/spctl_app.log; then
	echo "App \"${APP_FILENAME}\" appears to be notarized."
    else
        echo "Error: App \"${APP_FILENAME}\" is not notarized. Not creating installer." 1>&2; exit 1;
    fi
    rm -rf /tmp/spctl_app.log
else
    echo "Error: App \"${APP_FILENAME}\" not found. Not creating installer." 1>&2; exit 1;
fi

PACKAGE_FILENAME="./${n}_${APP_VERSION}.pkg"
echo ""
echo -n "-> Creating installer package \"${PACKAGE_FILENAME}\"..."
date "+ (at %H:%M:%S)"

INSTALLER_SCRIPTS_DIR="/tmp/${APP_ID}_developer_id_installer_scripts"
rm -rf "${INSTALLER_SCRIPTS_DIR}"
mkdir -p "${INSTALLER_SCRIPTS_DIR}"
PRE="${INSTALLER_SCRIPTS_DIR}/preinstall"
echo "#!/bin/sh" > ${PRE}
echo "date > /tmp/${APP_ID}_preinstall_script.log" >> ${PRE}
echo "codesign -dvvv \"/Applications/${APP_NAME}.app\" 2>&1 | grep -E \"^Authority=\" -m 1 | grep -q -E \"^Authority=Apple\"" >> ${PRE}
echo "if [ \$? -eq 0 ]; then"  >> ${PRE}
echo "    echo \"App Store version of ${APP_NAME}.app is installed. Aborting installation of non-app store version.\" >> /tmp/${APP_ID}_preinstall_script.log" >> ${PRE}
echo "    exit 1"  >> ${PRE}
echo "fi" >> ${PRE}
echo "if pgrep -x -f \"/Applications/${APP_NAME}.app/Contents/MacOS/${APP_NAME}\"; then" >> ${PRE}
echo "    echo \"App is running. Telling it to quit.\" >> /tmp/${APP_ID}_preinstall_script.log" >> ${PRE}
echo "    osascript -e 'tell application \"/Applications/${APP_NAME}.app\" to quit'" >> ${PRE}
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
echo "echo \"Running: open \'/Applications/${APP_NAME}.app\' --args -from_installer\" >> /tmp/${APP_ID}_postinstall_script.log" >> ${POST}
echo "open \"/Applications/${APP_NAME}.app\" --args -from_installer"  >> ${POST}
echo "echo \"exiting with status 0\" >> /tmp/${APP_ID}_postinstall_script.log" >> ${POST}
echo "exit 0" >> ${POST}

chmod +x ${POST}

pkgbuild --root "${APP_FILENAME}" --identifier ${APP_ID} --version ${APP_VERSION} --install-location "/Applications/${APP_NAME}.app" --scripts "${INSTALLER_SCRIPTS_DIR}" --min-os-version ${MIN_MACOS_VERSION} --sign "${CERTIFICATE_CN}" ${PACKAGE_FILENAME}

if [ $? -ne 0 ]; then
    exit 1
fi

echo ""
echo -n "-> Notarizing installer package \"${PACKAGE_FILENAME}\"..."
date "+ (at %H:%M:%S)"

xcrun notarytool submit ${PACKAGE_FILENAME} --apple-id "${u}" --password "${p}" --team-id ${DEVELOPMENT_TEAM} --wait

if [ $? -ne 0 ]; then
    exit 1
fi

echo ""
echo -n "-> Adding notarization information to package \"${PACKAGE_FILENAME}\"..."
date "+ (at %H:%M:%S)"

xcrun stapler staple ${PACKAGE_FILENAME}

if [ $? -ne 0 ]; then
    exit 1
fi

echo ""
echo -n "-> Checking installer package \"${PACKAGE_FILENAME}\"..."
date "+ (at %H:%M:%S)"

if [ -e "${PACKAGE_FILENAME}" ]; then
    spctl -vvv --assess -t install "${PACKAGE_FILENAME}" 2>&1 | tee /tmp/spctl_installer.log
    if grep -q accepted /tmp/spctl_installer.log; then
	echo "Looks good."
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
echo -n "-> Done"
date "+ (at %H:%M:%S)"

echo ""
echo "Notarized installation package is at: \"${PACKAGE_FILENAME}\""

