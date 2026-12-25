# My Library

My Library is a free, ad-free iOS app for keeping a personal DVD collection and wishlist. Its app name and identity remain **My Library**.

## What it does

- Scan a DVD's UPC/EAN barcode, or enter it to look up available product details.
- Scan or enter a DVD title to search TMDB and preview movie posters.
- Choose barcode or DVD title scanning from the + menu; allow camera access when prompted. If scanning is unavailable, retry or enter details manually.
- Optionally open a Prime Video web search for the title; results are not imported.
- Add DVDs manually when a catalog has no match.
- Preview and choose suggested cover artwork, take a cover photo, select an image from Photos, or enter an image URL; provider images can be incorrect. Use images you have rights to use; Prime Video artwork is not imported automatically.
- Tap a loaded cover in the collection to view it larger, then pinch or use the zoom controls to inspect it.
- Save DVD artwork, director, format, runtime, release year, genre, and notes.
- Search and sort the collection, mark DVDs as watched, and keep a wishlist.
- Review collection, watched, wishlist, and genre statistics.
- Import and export the collection as CSV.
- Back up DVDs and local cover photos to this iPhone, and restore copies from a backup.
- Read the app's About and GNU General Public License (GPL-3.0-or-later) information.
- Optionally add a TMDB API read access token in About; it is stored in the device Keychain and can be removed. TMDB does not search barcodes or identify DVD editions.
- Use the DVD-disc app icon.

Local backups are not protected against loss of the device or deletion of the app; copy them elsewhere. CSV export does not include locally stored cover images. See [Data and compatibility](MyLibrary/README.md#data-and-compatibility) for details.

TMDB title results and poster previews are temporary and are not saved to the library. Obtain a read access token from [TMDB API settings](https://www.themoviedb.org/settings/api). TMDB's [API terms](https://www.themoviedb.org/api-terms-of-use) limit caching to six months and require a commercial agreement for commercial use. This application uses TMDB and the TMDB APIs but is not endorsed, certified, or otherwise approved by TMDB.

## License

My Library is distributed under the GNU General Public License, version 3 or any later version. See [LICENSE](LICENSE).
