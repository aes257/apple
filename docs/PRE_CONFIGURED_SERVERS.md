## Pre-configured Servers

Pre-configured servers are servers that are not added by the user in the app,
but set in UserDefaults.

The _preConfiguredServers_ setting in UserDefaults should be set to a
comma-separated string of server URLs when the app is launched. The app reads
this only at launch time, and doesn't track changes to it while the app is
running.

This feature works in all flavours of the app (eduVPN, Let’s Connect!, govVPN).

In macOS, this feature can be used in both App Store and Developer ID versions
of the app.

The setting can be set using the `defaults` command (macOS only) or through MDM
(macOS and iOS).

When setting it using the `defaults` command in macOS, you may see an error
like "Error: Could not write domain". That indicates you need to give
permission for your terminal app (Terminal, iTerm, etc.) to access the folder
where the preferences are stored. In that case, please grant your terminal app
permission in _System Settings_ > _Privacy & Security_ > _Full Disk Access_
and run the `defaults` command again.

### Examples

Here are some ways to set this setting through the command-line:

  - A single server
    - `defaults write <app_id> preConfiguredServers -string "https://demo.eduvpn.nl/"`
  - A single server with a name
    - `defaults write <app_id> preConfiguredServers -string "Demo Server=https://demo.eduvpn.nl/"`
  - Multiple servers, comma-separated
    - `defaults write <app_id> preConfiguredServers -string "https://demo.eduvpn.nl/,https://vpn.tuxed.net/"`
  - Multiple servers with names, comma-separated
    - `defaults write <app_id> preConfiguredServers -string "Demo Server=https://demo.eduvpn.nl/,Fr Ko=https://vpn.tuxed.net/"`

For reference, the are the app ids for each app that can be used in place of `<app_id>` in the above examples:

  - macOS:
      - eduVPN
          - App Store: `org.eduvpn.app`
          - Developer ID: `org.eduvpn-nonappstore.app`
      - Let’s Connect!
          - App Store: `com.commonscaretakers.letsconnect.mac`
          - Developer ID: `com.commonscaretakers.letsconnect-nonappstore.mac`
      - govVPN
          - App Store: `org.govVPN.macOS`
          - Developer ID: `org.govVPN-nonappstore.macos`
  - iOS:
      - eduVPN: `org.eduvpn.client`
      - Let’s Connect!: `com.commonscaretakers.letsconnect.app`
      - govVPN: `org.govVPN.app`

### To note

  - The server URLs must be full well-formed URLs, starting with `https://`
  - The names, if provided, are used in the list view and server view of the app
  - No spaces should be part of the URLs
  - No commas can be part of the names or URLs


