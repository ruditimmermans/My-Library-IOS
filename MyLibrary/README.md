# My Library

An original, local-first SwiftUI catalog for books and DVDs on iOS 17 and later. The interface is localized in English and Dutch and follows the language selected for the app in iOS.

## Features

- Add books manually or look them up by title, keyword, or ISBN; scan an ISBN barcode.
- Add DVDs manually or search movie metadata by title/keyword or DVD barcode; scan a UPC/EAN barcode.
- Start the scanner directly from the collection or wishlist add menu, choose whether the scanned code is a book ISBN or DVD UPC/EAN, then review the lookup results before saving.
- A single verified edition or product that echoes the exact scanned ISBN or UPC/EAN can be added automatically unless that identifier already exists. Title/keyword searches, multiple or unverified matches, and lookup failures stay in the editable review/manual-add flow.
- A DVD barcode scan automatically looks up its UPC/EAN code; review and edit any product/movie metadata before saving.
- The About screen displays the app name and version from its bundle metadata, “Copyright 2027 by Rudi Timmermans”, and the GPLv3-or-later notice with a clickable license URL.
- The app icon uses the user-authorized book artwork, kept square and placed on an opaque background for iOS.
- Filter the collection and wishlist by media type, search and sort items, track books read and DVDs watched, and view separate statistics.
- Import and export a CSV containing book/DVD details and progress. Book-only CSVs from the earlier version still import as books.

The saved catalog stays on the device. Book ISBN barcode lookups query [Open Library](https://openlibrary.org/dev/docs/api/search), the [National Library of Poland API](https://data.bn.org.pl/docs/bibs), and, when a key is configured, [Google Books](https://developers.google.com/books/docs/v1/using) in parallel. Google Books requires an API key for public-data requests; enter one in the book lookup form and the app stores it in the device Keychain. Create a key in [Google Cloud API credentials](https://console.cloud.google.com/apis/credentials) and enable the Books API. Open Library and the National Library of Poland endpoint need no key for these user-initiated lookups. A returned ISBN is normalized and results with the same ISBN are merged across catalogs. Automatic addition requires one exact ISBN match verified by an edition-level source, with no conflicting titles, multiple results or provider failures; existing ISBNs are detected first. Open Library search results describe works rather than individual editions and alone always require review. If a catalog fails, other results remain available for review and the form reports which source failed. Title/keyword lookup uses Google Books and requires a key. These book catalogs are not sent DVD UPC/EAN codes.

DVD UPC/EAN scans normalize the captured digits and send them directly to [UPCitemdb](https://devs.upcitemdb.com/); automatic DVD addition requires a single returned product whose UPC or EAN exactly matches the scan, and duplicate barcodes are detected first. Other barcode matches are editable and require review; title/keyword search results are never automatically saved. Lookup misses or service errors leave the manual-add form available. When a product is found, its title can be searched in [TMDB](https://developer.themoviedb.org/) for movie metadata. Secure HTTPS cover images are validated and downloaded into app storage; a TMDB movie poster takes precedence over the barcode product image, and the barcode image is retained if TMDB has no poster. UPCitemdb's no-sign-up trial allows 100 combined requests per day, and barcode coverage depends on its catalog. A TMDB API Read Access Token is required only for movie metadata searches/details; enter it in the form and the app stores it in the device Keychain. Create a token in [TMDB API settings](https://www.themoviedb.org/settings/api). If no product or movie match is available, the scanned code remains in the editable DVD form for manual completion and saving. The app requests Dutch metadata from TMDB when Dutch is selected and English otherwise; availability depends on TMDB. A returned year is the film's release year, not the physical DVD edition date.

The other requested catalogs are not currently integrated: [WorldCat Search API](https://www.oclc.org/developer/api/oclc-apis/worldcat-search-api.en.html) support for v1 ended in 2024, and OCLC's documented access requires both a cataloging subscription and a FirstSearch/WorldCat Discovery subscription plus a WSKey; [ISBNPlus](https://isbnplus.com/) currently redirects to a domain-sale page and has no verifiable public API; no authoritative public API contract or access instructions could be verified for [Moly](https://moly.hu/); and the [Libris](https://libris.kb.se/xsearch) legacy JSON search returned no records for sampled valid ISBNs, with no current documented API contract verified. The app does not scrape these sites or use institutional credentials. None of these sources is configured as a DVD UPC/EAN product catalog.

The Credits screen displays the TMDB attribution in English and Dutch. This product uses the TMDB API but is not endorsed or certified by TMDB. Check TMDB's current terms before commercial distribution.

## Export a signed IPA on a Mac

This project was authored on Windows. The source ZIP does not contain a prebuilt IPA. The repository's `.github/workflows/unsigned-ios-ipa.yml` workflow builds an unsigned IPA on a hosted macOS runner and publishes it as a GitHub Actions artifact. **That IPA is unsigned and cannot be installed until you sign it.** To download it, open the repository's Actions tab, select the latest successful “Build unsigned iOS IPA” run, and download the `MyLibrary-unsigned-IPA` artifact. Creating a signed iOS IPA requires Apple's iOS SDK and signing tools on macOS.

Prerequisites:

- A Mac running a macOS version supported by Xcode 16 or newer, with Xcode and its iOS SDK installed.
- An Apple ID and a signing team. A shareable Ad Hoc or App Store IPA normally requires Apple Developer Program membership and the matching signing certificate/profile. A free Personal Team is intended for limited development installs, not App Store distribution.

Steps:

1. Open `MyLibrary.xcodeproj` in Xcode and select the `MyLibrary` app target.
2. In **Signing & Capabilities**, replace the placeholder bundle identifier `com.example.MyLibrary` with an identifier you control, select your Apple development team, and enable **Automatically manage signing** if appropriate for that team.
3. Choose **Any iOS Device (arm64)** (or **Generic iOS Device**) as the run destination. Resolve any signing or version-number prompts before archiving.
4. Choose **Product > Archive**. When the archive finishes, Xcode opens Organizer.
5. In Organizer, select the archive and choose **Distribute App**. Select an export method that fits your provisioning and intended distribution (for example **Development** or **Ad Hoc** for device testing, or **App Store Connect** for TestFlight/App Store distribution). Choose **Export** rather than **Upload** when you need a local IPA file, then follow Xcode's signing and export prompts.
6. Save the exported `.ipa` to the location Xcode offers. Install or distribute it only to devices allowed by the selected provisioning profile.

Signing credentials stay on the Mac; do not put certificates or provisioning profiles in this source ZIP. The app's TMDB token is entered on-device and is not embedded in the build.

## Nederlands

My Library is een originele, lokaal opgeslagen SwiftUI-catalogus voor boeken en dvd's (iOS 17 en nieuwer). De interface is beschikbaar in het Engels en Nederlands en volgt de taal die je in iOS voor de app kiest.

### Functies

- Voeg boeken handmatig toe of zoek ze op titel, trefwoord of ISBN; scan een ISBN-barcode.
- Voeg dvd's handmatig toe of zoek filmgegevens op titel/trefwoord of dvd-barcode; scan een UPC/EAN-barcode.
- Start de scanner rechtstreeks via het toevoegmenu van de collectie of verlanglijst, kies of de code een boek-ISBN of dvd-UPC/EAN is en controleer de zoekresultaten voordat je opslaat.
- Eén providerresultaat dat exact overeenkomt met het gescande ISBN of de UPC/EAN kan automatisch worden toegevoegd, tenzij die identificatie al bestaat. Titel-/trefwoordzoekopdrachten, meerdere of niet-geverifieerde resultaten en mislukte zoekopdrachten blijven in het bewerkbare controle- en handmatige toevoegscherm.
- Een dvd-barcode wordt automatisch opgezocht als UPC/EAN-code; controleer en bewerk eventuele product- en filmgegevens voordat je opslaat.
- Het scherm Over toont de appnaam en versie uit de bundelmetadata, “Copyright 2027 by Rudi Timmermans” en de GPL-licentietekst met een aanklikbare URL.
- Het appicoon gebruikt de door de gebruiker geautoriseerde boekenillustratie, vierkant geplaatst op een ondoorzichtige achtergrond voor iOS.
- Filter collectie en verlanglijst op mediatype, zoek en sorteer items, houd gelezen boeken en bekeken dvd's bij en bekijk afzonderlijke statistieken.
- Importeer en exporteer een CSV met boek- en dvd-gegevens en voortgang. CSV-bestanden met alleen boeken uit een eerdere versie worden nog steeds als boeken geïmporteerd.

De opgeslagen catalogus blijft op het apparaat. ISBN-barcodezoekopdrachten voor boeken zoeken gelijktijdig in [Open Library](https://openlibrary.org/dev/docs/api/search), de [API van de Nationale Bibliotheek van Polen](https://data.bn.org.pl/docs/bibs) en, wanneer een sleutel is ingesteld, [Google Books](https://developers.google.com/books/docs/v1/using). Google Books vereist een API-sleutel voor openbare gegevens; voer deze in het boekzoekformulier in en de app bewaart de sleutel in de sleutelhanger van het apparaat. Maak een sleutel aan via [Google Cloud API-inloggegevens](https://console.cloud.google.com/apis/credentials) en schakel de Books API in. Voor deze door gebruikers gestarte zoekopdrachten hebben Open Library en de API van de Poolse Nationale Bibliotheek geen sleutel nodig. ISBN's worden genormaliseerd; resultaten met hetzelfde ISBN worden uit de catalogi samengevoegd. Automatisch toevoegen vereist één exacte ISBN-overeenkomst die door een editiebron is bevestigd, zonder tegenstrijdige titels, meerdere resultaten of bronfouten; bestaande ISBN's worden eerst gecontroleerd. Zoekresultaten van Open Library beschrijven werken in plaats van afzonderlijke edities en moeten op zichzelf altijd worden gecontroleerd. Als een catalogus niet bereikbaar is, blijven resultaten uit andere bronnen beschikbaar ter controle en vermeldt het formulier welke bron is mislukt. Zoeken op titel/trefwoord gebruikt Google Books en vereist een sleutel. Deze boekcatalogi ontvangen geen dvd UPC/EAN-codes.

Bij een dvd UPC/EAN-scan normaliseert de app de code en stuurt deze rechtstreeks naar [UPCitemdb](https://devs.upcitemdb.com/); automatisch toevoegen kan alleen als één gevonden product exact dezelfde UPC of EAN teruggeeft en de barcode nog niet bestaat. Andere barcode-resultaten moeten eerst worden gecontroleerd; titel-/trefwoordresultaten worden nooit automatisch opgeslagen. Bij een mislukte zoekopdracht blijft handmatig toevoegen mogelijk. Als een product wordt gevonden, kan de producttitel bij [TMDB](https://developer.themoviedb.org/) worden opgezocht voor filmgegevens. Veilige HTTPS-omslagafbeeldingen worden gecontroleerd en naar de app-opslag gedownload; een TMDB-filmposter heeft voorrang op de barcode-productafbeelding en de barcodeafbeelding blijft behouden als TMDB geen poster heeft. De gratis UPCitemdb-proefversie zonder registratie staat 100 gecombineerde verzoeken per dag toe; barcode-resultaten zijn afhankelijk van de catalogus. Een TMDB API Read Access-token is alleen nodig voor filmgegevens; voer deze in het formulier in en de app bewaart de token in de sleutelhanger van het apparaat. Vraag een token aan via [TMDB API-instellingen](https://www.themoviedb.org/settings/api). Als er geen product of filmovereenkomst is, blijft de gescande code in het bewerkbare dvd-formulier staan zodat je de gegevens handmatig kunt invullen en opslaan. Als Nederlands is geselecteerd vraagt de app Nederlandse TMDB-gegevens op; anders vraagt de app Engelse gegevens op. De beschikbaarheid is afhankelijk van TMDB. Het getoonde jaar is het jaar waarin de film is uitgebracht, niet de verschijningsdatum van de fysieke dvd.

De andere gevraagde catalogi zijn momenteel niet geïntegreerd: ondersteuning voor versie 1 van de [WorldCat Search API](https://www.oclc.org/developer/api/oclc-apis/worldcat-search-api.en.html) is in 2024 beëindigd; de gedocumenteerde toegang van OCLC vereist zowel een catalogiseringsabonnement als een FirstSearch/WorldCat Discovery-abonnement en een WSKey. [ISBNPlus](https://isbnplus.com/) verwijst momenteel door naar een domeinverkooppagina en heeft geen verifieerbare openbare API. Voor [Moly](https://moly.hu/) kon geen gezaghebbend openbaar API-contract of toegangsdocumentatie worden vastgesteld. De verouderde JSON-zoekfunctie van [Libris](https://libris.kb.se/xsearch) gaf geen resultaten voor geteste geldige ISBN's; actuele API-documentatie kon niet worden vastgesteld. De app schraapt deze websites niet en gebruikt geen institutionele inloggegevens. Geen van deze bronnen is ingesteld als dvd UPC/EAN-productcatalogus.

In het scherm Bronvermelding staat de TMDB-vermelding in het Nederlands en Engels. Dit product gebruikt de TMDB API, maar wordt niet onderschreven of gecertificeerd door TMDB. Controleer de actuele voorwaarden van TMDB voordat je de app commercieel verspreidt.

### Een ondertekende IPA exporteren op een Mac

Dit project is gemaakt op Windows. Het bron-ZIP bevat geen vooraf gebouwde IPA. De repositoryworkflow `.github/workflows/unsigned-ios-ipa.yml` bouwt een niet-ondertekende IPA op een gehoste macOS-runner en publiceert deze als GitHub Actions-artifact. **Deze IPA is niet ondertekend en kan pas worden geïnstalleerd nadat je deze zelf hebt ondertekend.** Open het tabblad Actions van de repository, selecteer de nieuwste geslaagde run “Build unsigned iOS IPA” en download het artifact `MyLibrary-unsigned-IPA`. Voor een ondertekende iOS-IPA zijn Apple's iOS SDK en ondertekeningshulpmiddelen op macOS nodig.

Benodigdheden:

- Een Mac met een macOS-versie die door Xcode 16 of nieuwer wordt ondersteund, met Xcode en de iOS SDK geïnstalleerd.
- Een Apple ID en een ondertekeningsteam. Voor een deelbare Ad Hoc- of App Store-IPA zijn normaal gesproken een Apple Developer Program-lidmaatschap en het bijbehorende ondertekeningscertificaat/profiel nodig. Een gratis Personal Team is bedoeld voor beperkte ontwikkelinstallaties, niet voor App Store-distributie.

Stappen:

1. Open `MyLibrary.xcodeproj` in Xcode en selecteer het app-doel `MyLibrary`.
2. Vervang bij **Signing & Capabilities** de tijdelijke bundle-ID `com.example.MyLibrary` door een ID die je beheert, selecteer je Apple-ontwikkelteam en schakel indien passend **Automatically manage signing** in.
3. Kies **Any iOS Device (arm64)** (of **Generic iOS Device**) als uitvoerbestemming. Los eventuele ondertekenings- of versienummermeldingen op voordat je archiveert.
4. Kies **Product > Archive**. Na het archiveren opent Xcode Organizer.
5. Selecteer in Organizer het archief en kies **Distribute App**. Kies een exportmethode die past bij je profiel en distributiedoel (bijvoorbeeld **Development** of **Ad Hoc** om apparaten te testen, of **App Store Connect** voor TestFlight/App Store). Kies **Export** in plaats van **Upload** als je een lokaal IPA-bestand nodig hebt en volg de ondertekenings- en exportstappen van Xcode.
6. Sla de geëxporteerde `.ipa` op waar Xcode dit aanbiedt. Installeer of verspreid het bestand alleen naar apparaten die door het gekozen provisioningprofiel zijn toegestaan.

Bewaar ondertekeningsgegevens op de Mac; plaats certificaten of provisioningprofielen niet in deze broncode-ZIP. De TMDB-token wordt op het apparaat ingevoerd en is niet in de app-build opgenomen.
