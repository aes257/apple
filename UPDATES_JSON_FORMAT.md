## updates.json

The updates.json file stores the available updates so that the macOS Developer
ID release can detect updates and assist the user in updating the app. When a
new Developer ID release is made, information about the release should be added to
updates.json to help existing apps update to this release.

## updates.json format

### Let's Connect updates.json format

```
{
   "com.commonscaretakers.letsconnect-nonappstore.mac" : [
      {
         "app_version" : "<app_version>",
         "changelog_url" : "<changelog_url>",
         "installer_url" : "https://app.letsconnect-vpn.org/macos/letsconnect_<app_version>.pkg",
         "min_os_version" : "<min_os_version>",
         "minisig_url" : "https://app.letsconnect-vpn.org/macos/letsconnect_<app_version>.pkg.minisig"
      }
   ]
}
```

### eduVPN updates.json format

```
{
   "org.eduvpn-nonappstore.app" : [
      {
         "app_version" : "<app_version>",
         "changelog_url" : "<changelog_url>",
         "installer_url" : "https://app.eduvpn.org/macos/eduvpn_<app_version>.pkg",
         "min_os_version" : "<min_os_version>",
         "minisig_url" : "https://app.eduvpn.org/macos/eduvpn_<app_version>.pkg.minisig"
      }
   ]
}
```
### Adding a release

  - If the updates.json doesn't exist, or doesn't have any releases, it should be created in the above format
  - If the updates.json already contains releases, we need to decide if the release we are making should replace an entry in the updates.json, or should we add it as an additional entry
      - If the new release has a <min_os_version> the same as an entry already present in updates.json, this new release should replace that entry
      - If the new release has a <min_os_version> that is not the same as any entry already present in updates.json, this new release should be added as an additional entry

