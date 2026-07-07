# Checking for Updates

The Developer ID build of the app can periodically check for updates and assist
the user in installing an update to the app.

## The updates.json file

The detection of updates works by obtaining information about released installer packages (.pkg files)
from an updates.json file hosted in a webserver.

The updates.json is hosted at:
  - For eduVPN: https://app.eduvpn.org/macos/updates.json
  - For Let's Connect: https://app.letsconnect-vpn.org/macos/updates.json

The app periodicaly queries the updates.json and use the information in it to
detect updates applicable to the app.

The format of the updates.json file is described in [UPDATES_JSON_FORMAT.md](UPDATES_JSON_FORMAT.md).

The URL of the updates.json file should be specified in the xcconfig file, as
the `UPDATES_JSON_URL`. It will get included in the Info.plist file which will
be bundled with the app, and will be accessible by the app at runtime.

The updates.json is verified against a minisig signature file. That file URL is
assumed to be `UPDATES_JSON_URL` + `.minisig`. If it's different, it can be
specified in `UPDATES_JSON_MINISIG_URL` in the xcconfig.

The scheme (`https://`) should NOT be specified in both `UPDATES_JSON_URL` and
`UPDATES_JSON_MINISIG_URL` in the xcconfig because the xcconfig format
interprets the `//` in `https://` as the start of a comment.

## The update detection flow in the app

  - Once the app is launched, after 5 seconds, the app checks for updates
  - To check for updates, the app does the following:
      - The app fetches the updates.json file, and verifies it against the updates.json.minisig fetched from the same location in the server
      - The app parses the JSON and does the following:
          - Filter out the dictionaries that have current OS version >= `min_os_version`
          - Among the filtered dictionaries, find the dictionary that has the highest `app_version`
          - If such a dictionary was found, and if the `app_version` of that is > current app version, then it has identified an app update
      - If an app update is identified, the app shows an indication in the app (just below the toolbar):
          - "Version X.X.X is available [Update]"
      - Clicking on the "[Update]" button does this:
          - The Developer ID app opens a sheet for downloading the installer package
              - Once the installer package is downloaded to the app's storage directory, and its SHA-256 hash is verified to be the same as what's listed in updates.json, the app shows an "[Install Update]" button
              - Clicking on the "[Install Update]" button does this:
                  - If the app's VPN is on, the app stops it
                  - The app writes the current app version of the app in a file on disk, say `last_launched_app_version`
                  - The app asks the OS to open the installer package
                  - The OS opens it with Installer.app
                  - The user follows the Installer.app's UI to install the app, including authorization prompts
                  - The pre-install script in the installer package sends a quit signal to the app, and the app terminates
                  - The post-install script in the installer package opens the app with an `-from_installer` command-line argument
                  - The new version of the app is launched
                  - The app sees the `-from_installer` arg, and knows that it's launched by Installer.app -- it shows a message alert asking the user to close Installer.app
                      - The app can know whether it's an update or fresh install by looking at the `last_launched_app_version` file
                      - It may show a different alert message for an update vs. fresh install
                  - The app tries to clean up any stray downloaded installer packages at each launch
  - The app also checks for updates 1 hour (+ 5 seconds) after launch, repeating every hour
  - The user can force the app to check for updates immediately by using the "Check for updates" menu item in the app menu

## Turning off checking for updates

### User control

  - The user can turn off the app's automatic checking for updates by unchecking the "Automatically check for updates" checkbox in Settings
  - When "Automatically check for updates" is disabled:
      - The app doesn't check for updates 5 seconds after launch
      - The app doesn't check for updates 1 hour after launch, repeating every 1 hour
  - Even when "Automatically check for updates" is disabled, the user can manually check for updates by using the "Check for updates" menu item in the app menu
  - By default, "Automatically check for updates" is enabled

### MDM control

  - If the app is managed by MDM, and the organization prefers to update the apps themselves, the MDM can set the user default setting `isCheckingForUpdatesAllowed` to false
  - When `isCheckingForUpdatesAllowed` is false:
      - The app doesn't check for updates 5 seconds after launch
      - The app doesn't check for updates 1 hour after launch, repeating every 1 hour
      - The app doesn't show the "Check for updates" menu item in the app menu
  - If `isCheckingForUpdatesAllowed` is not defined, it's assumed to be true

