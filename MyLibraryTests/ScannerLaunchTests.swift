@main
struct ScannerLaunchTests {
    static func main() async {
        precondition(AddDVDEntry.manual.scanner == nil)
        precondition(AddDVDEntry.barcode.scanner == .barcode)
        precondition(AddDVDEntry.title.scanner == .title)

        var permissionRequests = 0
        var availabilityChecks = 0
        func check(_ supported: Bool, _ granted: Bool, _ available: Bool) async -> ScannerReadiness {
            await ScannerReadiness.check(
                supported: supported,
                requestAccess: {
                    permissionRequests += 1
                    return granted
                },
                available: {
                    availabilityChecks += 1
                    return available
                }
            )
        }

        let unsupported = await check(false, true, true)
        precondition(unsupported == .unsupported && permissionRequests == 0 && availabilityChecks == 0)
        let denied = await check(true, false, true)
        precondition(denied == .denied && permissionRequests == 1 && availabilityChecks == 0)
        let unavailable = await check(true, true, false)
        precondition(unavailable == .unavailable && permissionRequests == 2 && availabilityChecks == 1)
        let ready = await check(true, true, true)
        precondition(ready == .ready && permissionRequests == 3 && availabilityChecks == 2)
    }
}
