# My Library

My Library is a free, ad-free, local-first SwiftUI app for DVD collections on iOS 17 and later. The app's localized name is **My Library** in English and **Mijn Bibliotheek** in Dutch. The selected app language in iOS controls the interface language.

## Features

- Add DVDs manually or scan/enter an 8-, 12-, 13-, or 14-digit UPC/EAN barcode.
- Scan a DVD title on device or type it to search UPCMDB. Tap a possible match and review the details before saving; a title match does not establish an exact edition.
- Barcode and title matches require review before saving. For an exact barcode match or selected title result, preview the provider's suggested images and choose the one matching your edition; provider artwork may still be incorrect. Alternatively, take a cover photo, choose an image from Photos, or enter an image URL. The camera offers a preview and retake; accepted photos stay in the draft until you save and are not added to Photos. You can replace or remove a cover; Cancel leaves the record unchanged. Choose only images you have rights to use. Prime Video artwork is not imported automatically.
- Store the director, disc format, runtime, genre, release year, notes, and cover artwork.
- Tap a loaded collection or wishlist cover to view it larger; pinch and drag or use the zoom buttons to inspect it. Tap the DVD details to edit the record.
- Search and sort the collection, keep a wishlist, and mark DVDs as watched.
- Tap a DVD's details, or touch and hold its row and choose **Edit DVD**, to edit it in the collection or wishlist. Changes are saved only when you tap Save.
- View collection, wishlist, watched, and genre statistics.
- Import and export a DVD-only CSV.
- Create local DVD backups, including saved cover images, and restore them as copies.
- View the app name, version, and GNU General Public License notice on the About screen.
- Use the DVD-disc app icon.

Barcode lookup uses [UPCitemdb](https://www.upcitemdb.com/) first and optionally [UPCMDB](https://upcmdb.com/) as a fallback for valid UPC-12 and EAN-13 physical movie releases. Create a UPCMDB account and enter its API key under **About → UPCMDB barcode lookup**; the masked key is stored in this device's Keychain, not in CSV exports, and can be removed there. UPCMDB currently advertises 500 free lookups per month; check its current plan and terms. A barcode is sent to UPCMDB only when a key is configured and the first provider has no exact single match. UPCMDB results must contain an exact barcode, movie type and supported disc format. Catalog coverage varies; lookup failures, denied access, and quota limits leave manual entry available. Selected artwork is stored locally on the device.

Title scanning uses on-device text recognition; after tapping recognized text, the text is sent to UPCMDB for search using the configured key. Edit the query and search again if needed. Selecting a result fills available title, year, format and edition details and offers that result's artwork for review; existing barcode and artwork are retained until changed and should be checked. UPCMDB's [terms](https://upcmdb.com/terms) prohibit redistribution but do not clarify whether personal storage or CSV export is permitted; contact UPCMDB for clarification.

The optional **Search Prime Video** button sends the entered title to Prime Video only when tapped. The system opens a Prime Video web search in the default browser or an associated app, without importing data; return to the app to enter details manually or search UPCMDB. Prime Video determines regional availability and storefront behavior; results can vary by location and account.

To mark a DVD watched or unwatched, swipe right on its collection row or touch and hold the row. When scanning, show the entire barcode in good light; move closer or pinch to zoom if necessary. The camera controls focus and exposure automatically.

## Data and compatibility

The **Backups** tab saves DVD records and locally stored cover photos in `On My iPhone > My Library > Backups` in the Files app. API keys and other Keychain credentials are not included. Tap **Back up now** to create a manual snapshot, or select a snapshot and confirm **Restore copies** to add its DVDs without replacing existing records. Swipe left on an individual backup and confirm **Delete backup** to remove only that file. Restoring the same backup more than once creates duplicates. Legacy non-DVD records are not included.

The app also attempts automatic snapshots after saved changes while it is active and when it opens. It keeps up to five automatic snapshots; manually created snapshots are not automatically removed. iOS may suspend or terminate the app, so background or immediate backups are not guaranteed. The Backups tab shows the latest automatic result; failures are reported. Copy backups to a separate device or storage location: deleting the app, losing the iPhone, or running out of storage can remove or prevent local backups. Backup files contain your library data and cover photos, so keep copies in a trusted location.

CSV export includes DVD fields and cover references, but not the locally stored cover image files; it is not a complete library backup. CSV import adds records rather than restoring an entire library.

An app-managed iCloud Documents or CloudKit backup would require an eligible Apple Developer Program or Apple Developer Enterprise Program team, an app identifier with the iCloud capability, a configured iCloud container and matching entitlements and provisioning profile. Apple's [supported capabilities](https://developer.apple.com/help/account/reference/supported-capabilities-ios/) do not list these iCloud services for a free Personal Team; see also [Configuring iCloud services](https://developer.apple.com/documentation/xcode/configuring-icloud-services). This project currently has no iCloud entitlement or container. Even with that setup, a signed-in iCloud account, sufficient storage, network access, and a working backup and restore implementation would be needed. Device-level iCloud Backup is a separate system feature, not an in-app backup or restore option.

The app retains its existing SwiftData `Book` model and legacy book-only columns as inert compatibility storage so existing DVD records can be preserved safely. The DVD interface shows DVD records only, and the app does not automatically delete existing book records.

No schema migration is introduced or promised. The retained model and columns do not guarantee migration between app versions or compatibility with future schema changes. Keep an independent backup of important data.

If a previous version saved a Google Books API key, it remains in the device Keychain. This version no longer uses or automatically removes it, and there is no in-app cleanup control.

Older CSV exports may contain both DVD and non-DVD rows. Before importing a mixed export, keep only rows explicitly marked `media_type=dvd`; the importer rejects non-DVD rows rather than converting or silently importing them. A legacy book-only CSV without a `media_type` column cannot be identified as a DVD export and is rejected. Preserve the original file before editing it.

## License

The About screen includes the GNU General Public License notice. The program is distributed under GPL version 3 or (at your option) any later version; see the repository's [LICENSE](../LICENSE).

## Build and installation

Building from source requires macOS with Xcode and its iOS SDK. The hosted GitHub Actions workflow can also produce the `MyLibrary-unsigned-IPA` artifact; download it from a successful **Build unsigned iOS IPA** run in the repository's Actions tab. The IPA is unsigned and must be signed with an appropriate Apple certificate and provisioning profile before installing it on a device.
