## updates.json

The updates.json file stores the available updates so that the macOS Developer
ID release can detect updates and assist the user in updating the app. When a
new Developer ID release is made, information about the release should be added to
updates.json to help existing apps update to this release.

## updates.json format

The updates.json is a JSON dictionary with one key: the app bundle id. The value of the key is an array of dictionaries.

  - Each dictionary in the array has these keys:
      - `app_version` denotes the version of the app
      - `min_os_version` is the minimum version of the OS that is required for this version of the app
      - `installer_url` points to the URL from which the installer can be downloaded
      - `sha256_hash` points to the SHA-256 hash of the installer, which can be used to verify it
      - `changelog_url` points to the URL for the changelog for this version
  - Different updates can be specified with different min OS versions. Each update should be a dictionary in the array.

The updates.json for Let's Connect is hosted at: https://app.letsconnect-vpn.org/macos/updates.json

The updates.json for eduVPN is hosted at: https://app.eduvpn.org/macos/updates.json

### Let's Connect updates.json format with a single app version

```
{
   "com.commonscaretakers.letsconnect-nonappstore.mac" : [
      {
         "app_version" : "<app_version>",
         "min_os_version" : "<min_os_version>",
         "installer_url" : "https://app.letsconnect-vpn.org/macos/letsconnect_<app_version>.pkg",
         "sha256_hash" : "<hash>"
         "changelog_url" : "<changelog_url>", # This is optional
      }
   ]
}
```

### eduVPN updates.json format with a single app version

```
{
   "org.eduvpn-nonappstore.app" : [
      {
         "app_version" : "<app_version>",
         "min_os_version" : "<min_os_version>",
         "installer_url" : "https://app.eduvpn.org/macos/eduvpn_<app_version>.pkg",
         "sha256_hash" : "<hash>"
         "changelog_url" : "<changelog_url>", # This is optional
      }
   ]
}
```
### Adding a release

  - If the updates.json doesn't exist, or doesn't have any releases, it should be created in the above format
  - If the updates.json already contains releases, we need to decide if the release we are making should replace an entry in the updates.json, or should we add it as an additional entry
      - If the new release has a <min_os_version> the same as an entry already present in updates.json, this new release should replace that entry
      - If the new release has a <min_os_version> that is not the same as any entry already present in updates.json, this new release should be added as an additional entry

