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
cp Scripts/create_developer_id_installer_config_letsconnect_release Scripts/create_developer_id_installer_config
sh ./Scripts/create_developer_id_installer.sh
~~~

You will need to authorize usage of your private key for signing while the script runs

The installer package file shall be created at:
~~~
dev_id_installer/letsconnect/create_installer/letsconnect_<version>.pkg
~~~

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
cp Scripts/create_developer_id_installer_config_eduvpn_release Scripts/create_developer_id_installer_config
sh ./Scripts/create_developer_id_installer.sh
~~~

You will need to authorize usage of your private key for signing while the script runs

The installer package file shall be created at:
~~~
dev_id_installer/eduvpn/create_installer/eduvpn_<version>.pkg
~~~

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

