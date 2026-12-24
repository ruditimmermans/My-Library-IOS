# My Library

My Library is a free, ad-free iOS app for keeping a personal DVD collection and wishlist. Its app name and identity remain **My Library**.

## What it does

- Scan a DVD's UPC/EAN barcode, or enter it to look up available product details.
- Add DVDs manually when a catalog has no match.
- Save DVD artwork, director, format, runtime, release year, genre, and notes.
- Search and sort the collection, mark DVDs as watched, and keep a wishlist.
- Review collection, watched, wishlist, and genre statistics.
- Import and export the collection as CSV.
- Read the app's About and GNU General Public License (GPL-3.0-or-later) information.
- Use the DVD-disc app icon.

Barcode lookup depends on external catalog coverage; older, imported, or otherwise uncommon releases may not be found. A missing catalog result does not prevent adding a DVD manually. Artwork availability likewise depends on the source.

## Existing app data

The app keeps its existing SwiftData model and legacy book-only columns as inert compatibility storage. This preserves the storage shape used by existing DVD records; the DVD-focused app surface does not expose book actions. Existing book records are not automatically deleted.

This work does not introduce or promise a SwiftData schema migration. As with any app update, keep a separate backup of important data.

If a previous version saved a Google Books API key, it remains in the device Keychain. The DVD-only app no longer uses or automatically removes it, and no in-app cleanup control is provided.

## CSV files from older versions

Older CSV exports can contain both DVD and non-DVD rows. Import only rows explicitly marked `media_type=dvd`; any non-DVD row causes the mixed file to be rejected. A legacy book-only CSV with no `media_type` column is also rejected when it contains book-only columns, because those rows cannot be identified as DVDs. Do not treat legacy non-DVD rows as DVDs or rely on converting them automatically. Keep an untouched copy of the original export before preparing it.

## License

My Library is distributed under the GNU General Public License, version 3 or (at your option) any later version. See [LICENSE](LICENSE).
