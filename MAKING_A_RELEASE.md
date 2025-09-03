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

### Build Let's Connect for macOS

~~~
cp EduVPN/xcconfig/LetsConnect-macOS.xcconfig.release EduVPN/xcconfig/LetsConnect-macOS.xcconfig
open EduVPN/EduVPN.xcodeproj/
~~~

In Xcode:
  - Choose the _LetsConnect-macOS_ scheme
  - _Product_ > _Archive_


### Build Let's Connect for iOS

~~~
cp EduVPN/xcconfig/LetsConnect-iOS.xcconfig.release EduVPN/xcconfig/LetsConnect-iOS.xcconfig
open EduVPN/EduVPN.xcodeproj/
~~~

In Xcode:
  - Choose the _LetsConnect-iOS_ scheme
  - _Product_ > _Archive_

### Build eduVPN for macOS

~~~
cp EduVPN/xcconfig/EduVPN-macOS.xcconfig.release EduVPN/xcconfig/EduVPN-macOS.xcconfig
open EduVPN/EduVPN.xcodeproj/
~~~

In Xcode:
  - Choose the _EduVPN-macOS_ scheme
  - _Product_ > _Archive_


### Build eduVPN for iOS

~~~
cp EduVPN/xcconfig/EduVPN-iOS.xcconfig.release EduVPN/xcconfig/EduVPN-iOS.xcconfig
open EduVPN/EduVPN.xcodeproj/
~~~

In Xcode:
  - Choose the _EduVPN-iOS_ scheme
  - _Product_ > _Archive_


### Build govVPN for macOS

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


