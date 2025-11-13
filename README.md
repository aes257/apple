# eduVPN iOS and macOS apps

These apps depend on [TunnelKit](https://github.com/eduvpn/tunnelkit) and [WireGuardKit](https://codeberg.org/eduVPN/wireguard-apple.git).

The app contains a [Network Tunneling Protocol Client](https://developer.apple.com/documentation/networkextension) and allows its users to create a VPN tunnel if you are able to connect to an eduVPN or Let's Connect enabled server.

## License

Copyright (c) 2020-2024 The Commons Conservancy. All rights reserved.

### Part I

This project is licensed under the [GPLv3][license-content].

### Part II

As seen in [libsignal-protocol-c][license-signal]:

> Additional Permissions For Submission to Apple App Store: Provided that you are otherwise in compliance with the GPLv3 for each covered work you convey (including without limitation making the Corresponding Source available in compliance with Section 6 of the GPLv3), the Author also grants you the additional permission to convey through the Apple App Store non-source executable versions of the Program as incorporated into each applicable covered work as Executable Versions only under the Mozilla Public License version 2.0 (https://www.mozilla.org/en-US/MPL/2.0/).


## Beware

Due to the usage of Network Extensions, you can not fully test this app on a Simulator.

> The infrastructure for Network Extension (NE) providers is simply not present on the simulator because, conceptually, it lives ‘below’ the kernel, and the simulator is layered on the OS X kernel.

[More info here.](https://forums.developer.apple.com/message/134358#134358)

## Building

There are two flavours of apps that are built from the same codebase:

  - [eduVPN](https://www.eduvpn.org) app
  - [Let’s Connect!](https://www.letsconnect-vpn.org) app

Use the appropriate scheme in Xcode to build the correct app.

Only Let's Connect macOS app is implemented at present.

### Pre-requisites


 1. Go version 1.24 is required. You can install it using homebrew.

 2. An explicit App ID needs to be created at the Apple Developer website for each platform

    To do this, you can:

     1. Go to your [Apple Developer account page](https://developer.apple.com/account/)
     2. Go to Certificates, IDs and Profiles > Identifiers
     3. Create an _App ID_ with an _Explicit_ _Bundle ID_, with the following _Capabilities_:
          - App Groups
          - Network Extensions
     4. Specify the _Bundle ID_ in the appropriate `<app>-<os>.xcconfig` file under 'EduVPN/xcconfig/'.
        See the <app>-<os>.xcconfig.template file for help.

### Building the app

  - Open 'EduVPN/EduVPN.xcodeproj/' in Xcode and build the appropriate scheme. The schemes that can be built are:
      - LetsConnect-macOS
      - LetsConnect-iOS
      - EduVPN-iOS
      - EduVPN-macOS
      - GovVPN-macOS
      - GovVPN-iOS

### Duplicate symbols while building

In case you see errors about "duplicate symbols", they are because Go's C
runtime is included in both libeduvpn-common and wireguard-go. We don't
need wg-go in the app, but Xcode adds it unwantedly. To remove it:

 1. Open the project in Xcode: `open EduVPN/EduVPN.xcodeproj/`
 2. Go to: _View_ > _Navigators_ > _Project_ (if this has no visible effect, that's fine, you might already in the correct tab)
 3. Select the _EduVPN_ project in the top of the list on the left pane
 4. Under `TARGETS` in the editor pane, select either _EduVPN-macOS_ or _EduVPN-iOS_, depending on the platform you're building for
 5. Go to the _Build Phases_ tab
 6. Under _Link Binary With Libraries_, click on _WireGuardKit_, and then click on '-'
 7. Build / Archive

### Errors about missing files

In case you see any errors like "Build input file cannot be found", you can try doing this in Xcode:

 1. _Product_ > _Clean Build Folder..._
 2. _File_ > _Packages_ > _Reset Package Caches_

