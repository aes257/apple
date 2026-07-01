# Steps involved in making a release

## Tasks for the Developer

 1. Checkout `master` branch
 2. Make the following changes:
      - Update the version number in `EduVPN/xcconfig/AppVersion.xcconfig`
      - Add a changelog to `CHANGES.md`
      - Run `Scripts/set_build_number.sh` to set the build number in the Xcode project file
 3. Commit the changes made in step 2 with the commit message: "Version bump (vX.X.X)"
 4. Run `git tag -a X.X.X` with message: "Release version X.X.X"
 5. Push the commits: git push <remote> master
 6. Push the tag: git push <remote> X.X.X

## Tasks for the Release Manager

While building for archiving in Xcode, in case there are errors about duplicate symbols, please see
[Duplicate symbols while building](https://codeberg.org/eduVPN/apple/src/branch/master/README.md#duplicate-symbols-while-building)
in the README.

### Building for App Store release

#### Build Let's Connect for macOS

~~~
cp EduVPN/xcconfig/LetsConnect-macOS.xcconfig.release EduVPN/xcconfig/LetsConnect-macOS.xcconfig
open EduVPN/EduVPN.xcodeproj/
~~~

In Xcode:
  - Choose the _LetsConnect-macOS_ scheme
  - _Product_ > _Archive_

#### Build Let's Connect for iOS

~~~
cp EduVPN/xcconfig/LetsConnect-iOS.xcconfig.release EduVPN/xcconfig/LetsConnect-iOS.xcconfig
open EduVPN/EduVPN.xcodeproj/
~~~

In Xcode:
  - Choose the _LetsConnect-iOS_ scheme
  - _Product_ > _Archive_

#### Build eduVPN for macOS

~~~
cp EduVPN/xcconfig/EduVPN-macOS.xcconfig.release EduVPN/xcconfig/EduVPN-macOS.xcconfig
open EduVPN/EduVPN.xcodeproj/
~~~

In Xcode:
  - Choose the _EduVPN-macOS_ scheme
  - _Product_ > _Archive_


#### Build eduVPN for iOS

~~~
cp EduVPN/xcconfig/EduVPN-iOS.xcconfig.release EduVPN/xcconfig/EduVPN-iOS.xcconfig
open EduVPN/EduVPN.xcodeproj/
~~~

In Xcode:
  - Choose the _EduVPN-iOS_ scheme
  - _Product_ > _Archive_


#### Build govVPN for macOS

~~~
cp EduVPN/xcconfig/GovVPN-macOS.xcconfig.release EduVPN/xcconfig/GovVPN-macOS.xcconfig
open EduVPN/EduVPN.xcodeproj/
~~~

In Xcode:
  - Choose the _GovVPN-macOS_ scheme
  - _Product_ > _Archive_


### Build govVPN for iOS

~~~
cp EduVPN/xcconfig/GovVPN-iOS.xcconfig.release EduVPN/xcconfig/GovVPN-iOS.xcconfig
open EduVPN/EduVPN.xcodeproj/
~~~

In Xcode:
  - Choose the _GovVPN-iOS_ scheme
  - _Product_ > _Archive_


### Making Developer ID releases

#### Let's Connect for macOS (Developer ID)

##### Build Let's Connect for macOS (Developer ID)
~~~
cp EduVPN/xcconfig/LetsConnect-macOS.xcconfig.release EduVPN/xcconfig/LetsConnect-macOS.xcconfig
open EduVPN/EduVPN.xcodeproj/
~~~

In Xcode (assuming Xcode 26):
  - Go to: View > Navigators > Project (if this has no visible effect, that's fine, you might already in the correct tab)
  - Select the EduVPN project in the top of the list on the left pane
  - Set the app's provisioning profile
      - Under `TARGETS` in the editor pane, select _EduVPN-macOS-Dev-ID_
      - Go to the _Signing and Capabilities_ tab
      - Select the _LetsConnect-Release_ configuration under _Signing and Capabilities_
      - Ensure _Automaticaly manage signing_ is unchecked
      - Click on the _Provisioning Profile_ dropdown menu. Choose _Import profile_ and choose the *App's Provisioning Profile* downloaded from the Apple Developer portal. Subsequently, you can select this profile from the dropdown menu without having to import it again.
  - Set the tunnel's provisioning profile
      - Under `TARGETS` in the editor pane, select _TunnelExtension-macOS-Dev-ID_
      - Go to the _Signing and Capabilities_ tab
      - Select the _LetsConnect-Release_ configuration under _Signing and Capabilities_
      - Ensure _Automaticaly manage signing_ is unchecked
      - Click on the _Provisioning Profile_ dropdown menu. Choose _Import profile_ and choose the *Tunnel's Provisioning Profile* downloaded from the Apple Developer portal. Subsequently, you can select this profile from the dropdown menu without having to import it again.
  - Choose the _LetsConnect-macOS-Dev-ID_ scheme at the top
  - _Product_ > _Archive_
  - In the Organizer window that shows the archives, select the just built _LetsConnect-macOS-Dev-ID_ archive, click on _Distribute App_
  - Select _Custom_, then click on _Next_
  - Select _Direct Distribution_, then click on _Next_
  - Select _Upload_, then click on _Next_
  - Select the provisioning profiles for the app and the tunnel, then click on _Next_
  - Click on _Upload_
  - Once uploaded, Xcode shall say "Uploaded"
  - You can click on _Close_
  - Once notarization is complete (it can take a few minutes), the status in the Organizer window will change to _Ready to distribute_. Hover the mouse on the status, and an _Export App_ button will become visible.
  - Click on _Export App_ and save it somewhere.

##### Create installer for Let's Connect for macOS (Developer ID)

Xcode doesn't provide any UI to create and notarize the app installer, so we'll use a script.

In Terminal / iTerm:
  - `cd` to the root of the repo
  - Run: 
    ```
    cp Scripts/create_developer_id_installer_config_release Scripts/create_developer_id_installer_config
    ./Scripts/create_developer_id_installer.sh -n letsconnect -u <AppleDev_user> -p <app_specific_password> <exported_notarized_app>
    ```
  - You will need to authorize usage of your private key for signing while the script runs
  - The installer package file (letsconnect_x.x.x.pkg) will be written to the current directory

##### Publish update for Let's Connect for macOS (Developer ID)

  - Create a minisign signature for the package. This SHOULD be a pre-hashed minisign signature (which is the default in minisign).
    ```
    # Replace both 'x.x.x's with the version number
    minisign -S -t "timestamp:`date +%s` file:letsconnect_x.x.x.pkg" -m letsconnect_x.x.x.pkg
    ```
  - Verify the signature
    ```
    # Replace both 'x.x.x's with the version number
    minisign -H -V -x letsconnect_x.x.x.pkg.minisig -m letsconnect_x.x.x.pkg -P <public_key>
    ```
  - Upload the installer package to
    ```
    # Replace the 'x.x.x' with the version number
    https://app.letsconnect-vpn.org/macos/letsconnect_x.x.x.pkg
    ```
    If applicable, also upload to `https://app.letsconnect-vpn.org/macos/letsconnect_latest.pkg`.
  - Upload the installer package's minisign signature to
    ```
    # Replace the 'x.x.x' with the version number
    https://app.letsconnect-vpn.org/macos/letsconnect_x.x.x.pkg.minisig
    ```
  - Compute the SHA256 hash of the installer package
    ```
    sha256 letsconnect_x.x.x.pkg
    ```
  - Edit the `updates.json` file at `https://app.letsconnect-vpn.org/macos/updates.json` to include this release.
    See [UPDATES_JSON_FORMAT.md](UPDATES_JSON_FORMAT.md).
  - Create a minisign signature for the updated `updates.json` file. This signature can be either pre-hashed or legacy.
    You can use the signing command from [sign.sh](https://codeberg.org/eduVPN/app.eduvpn.org/src/branch/main/macos/sign.sh).
  - Verify the signature
    ```
    minisign -V -x updates.json.minisig -m updates.json -P RWTbIHtCWd57+tcyjPSn30I7xhPGow35NR7wBzj3qDm13TE6YFk2L2M8
    ```
  - Upload the `updates.json` and its minisign signature to
    ```
    https://app.letsconnect-vpn.org/macos/updates.json
    https://app.letsconnect-vpn.org/macos/updates.json.minisig
    ```

#### eduVPN for macOS (Developer ID)

##### Build eduVPN for macOS (Developer ID)

~~~
cp EduVPN/xcconfig/eduVPN-macOS.xcconfig.release EduVPN/xcconfig/eduVPN-macOS.xcconfig
open EduVPN/EduVPN.xcodeproj/
~~~

In Xcode (assuming Xcode 26):
  - Go to: View > Navigators > Project (if this has no visible effect, that's fine, you might already in the correct tab)
  - Select the EduVPN project in the top of the list on the left pane
  - Set the app's provisioning profile
      - Under `TARGETS` in the editor pane, select _EduVPN-macOS-Dev-ID_
      - Go to the _Signing and Capabilities_ tab
      - Select the _eduVPN-Release_ configuration under _Signing and Capabilities_
      - Ensure _Automaticaly manage signing_ is unchecked
      - Click on the _Provisioning Profile_ dropdown menu. Choose _Import profile_ and choose the *App's Provisioning Profile* downloaded from the Apple Developer portal. Subsequently, you can select this profile from the dropdown menu without having to import it again.
  - Set the tunnel's provisioning profile
      - Under `TARGETS` in the editor pane, select _TunnelExtension-macOS-Dev-ID_
      - Go to the _Signing and Capabilities_ tab
      - Select the _eduVPN-Release_ configuration under _Signing and Capabilities_
      - Ensure _Automaticaly manage signing_ is unchecked
      - Click on the _Provisioning Profile_ dropdown menu. Choose _Import profile_ and choose the *Tunnel's Provisioning Profile* downloaded from the Apple Developer portal. Subsequently, you can select this profile from the dropdown menu without having to import it again.
  - Choose the eduVPN-macOS-Dev-ID_ scheme at the top
  - _Product_ > _Archive_
  - In the Organizer window that shows the archives, select the just built _eduVPN-macOS-Dev-ID_ archive, click on _Distribute App_
  - Select _Custom_, then click on _Next_
  - Select _Direct Distribution_, then click on _Next_
  - Select _Upload_, then click on _Next_. This will upload the build to Apple for notarizing the app.
  - Select the provisioning profiles for the app and the tunnel, then click on _Next_
  - Click on _Upload_
  - Once uploaded, Xcode shall say "Uploaded"
  - You can click on _Close_
  - Once notarization is complete (it can take a few minutes), the status in the Organizer window will change to _Ready to distribute_. Hover the mouse on the status, and an _Export App_ button will become visible.
  - Click on _Export App_ and save it somewhere.

##### Create installer for eduVPN for macOS (Developer ID)

Xcode doesn't provide any UI to create and notarize the app installer, so we'll use a script.

In Terminal / iTerm:
  - `cd` to the root of the repo
  - Run:
    ```
    cp Scripts/create_developer_id_installer_config_release Scripts/create_developer_id_installer_config
    ./Scripts/create_developer_id_installer.sh -n eduvpn -u <AppleDev_user> -p <app_specific_password> <exported_notarized_app>
    ```
  - You will need to authorize usage of your private key for signing while the script runs
  - The installer package will be written to the current directory

##### Publish update for eduVPN for macOS (Developer ID)

  - Create a minisign signature for the package. This SHOULD be a pre-hashed minisign signature (which is the default in minisign).
    ```
    # Replace both 'x.x.x's with the version number
    minisign -S -t "timestamp:`date +%s` file:eduvpn_x.x.x.pkg" -m eduvpn_x.x.x.pkg
    ```
  - Verify the signature
    ```
    # Replace both 'x.x.x's with the version number
    minisign -H -V -x eduvpn_x.x.x.pkg.minisig -m eduvpn_x.x.x.pkg -P <public_key>
    ```
  - Upload the installer package to
    ```
    # Replace the 'x.x.x' with the version number
    https://app.eduvpn.org/macos/eduvpn_x.x.x.pkg
    ```
    If applicable, also upload to `https://app.eduvpn.org/macos/eduvpn_latest.pkg`.
  - Upload the installer package's minisign signature to
    ```
    # Replace the 'x.x.x' with the version number
    https://app.eduvpn.org/macos/eduvpn_x.x.x.pkg.minisig
    ```
  - Compute the SHA256 hash of the installer package
    ```
    sha256 eduvpn_x.x.x.pkg
    ```
  - Edit the `updates.json` file at `https://app.eduvpn.org/macos/updates.json` to include this release.
    See [UPDATES_JSON_FORMAT.md](UPDATES_JSON_FORMAT.md).
  - Create a minisign signature for the updated `updates.json` file. This signature can be either pre-hashed or legacy.
    You can use the signing command from [sign.sh](https://codeberg.org/eduVPN/app.eduvpn.org/src/branch/main/macos/sign.sh).
  - Verify the signature
    ```
    minisign -V -x updates.json.minisig -m updates.json -P RWTbIHtCWd57+tcyjPSn30I7xhPGow35NR7wBzj3qDm13TE6YFk2L2M8
    ```
  - Upload the `updates.json` and its minisign signature to
    ```
    https://app.eduvpn.org/macos/updates.json
    https://app.eduvpn.org/macos/updates.json.minisig
    ```
#### govVPN for macOS (Developer ID)

##### Build govVPN for macOS (Developer ID)

~~~
cp EduVPN/xcconfig/govVPN-macOS.xcconfig.release EduVPN/xcconfig/govVPN-macOS.xcconfig
open EduVPN/EduVPN.xcodeproj/
~~~

In Xcode (assuming Xcode 26):
  - Go to: View > Navigators > Project (if this has no visible effect, that's fine, you might already in the correct tab)
  - Select the EduVPN project in the top of the list on the left pane
  - Set the app's provisioning profile
      - Under `TARGETS` in the editor pane, select _EduVPN-macOS-Dev-ID_
      - Go to the _Signing and Capabilities_ tab
      - Select the _govVPN-Release_ configuration under _Signing and Capabilities_
      - Ensure _Automaticaly manage signing_ is unchecked
      - Click on the _Provisioning Profile_ dropdown menu. Choose _Import profile_ and choose the *App's Provisioning Profile* downloaded from the Apple Developer portal. Subsequently, you can select this profile from the dropdown menu without having to import it again.
  - Set the tunnel's provisioning profile
      - Under `TARGETS` in the editor pane, select _TunnelExtension-macOS-Dev-ID_
      - Go to the _Signing and Capabilities_ tab
      - Select the _govVPN-Release_ configuration under _Signing and Capabilities_
      - Ensure _Automaticaly manage signing_ is unchecked
      - Click on the _Provisioning Profile_ dropdown menu. Choose _Import profile_ and choose the *Tunnel's Provisioning Profile* downloaded from the Apple Developer portal. Subsequently, you can select this profile from the dropdown menu without having to import it again.
  - Choose the govVPN-macOS-Dev-ID_ scheme at the top
  - _Product_ > _Archive_
  - In the Organizer window that shows the archives, select the just built _govVPN-macOS-Dev-ID_ archive, click on _Distribute App_
  - Select _Custom_, then click on _Next_
  - Select _Direct Distribution_, then click on _Next_
  - Select _Upload_, then click on _Next_. This will upload the build to Apple for notarizing the app.
  - Select the provisioning profiles for the app and the tunnel, then click on _Next_
  - Click on _Upload_
  - Once uploaded, Xcode shall say "Uploaded"
  - You can click on _Close_
  - Once notarization is complete (it can take a few minutes), the status in the Organizer window will change to _Ready to distribute_. Hover the mouse on the status, and an _Export App_ button will become visible.
  - Click on _Export App_ and save it somewhere.

##### Create installer for govVPN for macOS (Developer ID)

Xcode doesn't provide any UI to create and notarize the app installer, so we'll use a script.

In Terminal / iTerm:
  - `cd` to the root of the repo
  - Run:
    ```
    cp Scripts/create_developer_id_installer_config_release Scripts/create_developer_id_installer_config
    ./Scripts/create_developer_id_installer.sh -n govvpn -u <AppleDev_user> -p <app_specific_password> <exported_notarized_app>
    ```
  - You will need to authorize usage of your private key for signing while the script runs
  - The installer package will be written to the current directory

##### Publish update for govVPN for macOS (Developer ID)

  - Create a minisign signature for the package. This SHOULD be a pre-hashed minisign signature (which is the default in minisign).
    ```
    # Replace both 'x.x.x's with the version number
    minisign -S -t "timestamp:`date +%s` file:govvpn_x.x.x.pkg" -m govvpn_x.x.x.pkg
    ```
  - Verify the signature
    ```
    # Replace both 'x.x.x's with the version number
    minisign -H -V -x govvpn_x.x.x.pkg.minisig -m govvpn_x.x.x.pkg -P <public_key>
    ```
  - Upload the installer package to
    ```
    # Replace the 'x.x.x' with the version number
    https://cdn.govvpn.nl/macos/govvpn_x.x.x.pkg
    ```
    If applicable, also upload to `https://cdn.govvpn.nl/macos/govvpn_latest.pkg`.
  - Upload the installer package's minisign signature to
    ```
    # Replace the 'x.x.x' with the version number
    https://cdn.govvpn.nl/macos/govvpn_x.x.x.pkg.minisig
    ```
  - Compute the SHA256 hash of the installer package
    ```
    sha256 govvpn_x.x.x.pkg
    ```
  - Edit the `updates.json` file at `https://cdn.govvpn.nl/macos/updates.json` to include this release.
    See [UPDATES_JSON_FORMAT.md](UPDATES_JSON_FORMAT.md).
  - Create a minisign signature for the updated `updates.json` file. This signature can be either pre-hashed or legacy.
    You can use the signing command from [sign.sh](https://codeberg.org/eduVPN/app.eduvpn.org/src/branch/main/macos/sign.sh).
  - Verify the signature
    ```
    minisign -V -x updates.json.minisig -m updates.json -P RWTbIHtCWd57+tcyjPSn30I7xhPGow35NR7wBzj3qDm13TE6YFk2L2M8
    ```
  - Upload the `updates.json` and its minisign signature to
    ```
    https://cdn.govvpn.nl/macos/updates.json
    https://cdn.govvpn.nl/macos/updates.json.minisig
    ```
