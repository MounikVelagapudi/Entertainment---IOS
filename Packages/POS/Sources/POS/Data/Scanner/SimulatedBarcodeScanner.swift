/// Lets Sync Lab pin what the next scans return -- random makes the hot dog conflict demo a coin flip otherwise.
/// ≈ Android's `@Singleton class ScanSimulatorSettings`.
final class ScanSimulatorSettings: Sendable {
    static let unknownBarcode = "000000000000"

    let forcedBarcode = StateStream<String?>(nil)

    func force(_ barcode: String?) { forcedBarcode.set(barcode) }
}

/// Random catalog item after a short "aim" delay, occasionally a code we don't stock. ≈ `SimulatedBarcodeScanner`.
struct SimulatedBarcodeScanner: BarcodeScanner {
    static let scanDelayMs: Int64 = 700
    static let unknownRatePercent = 10

    let catalog: ProductCatalog
    let settings: ScanSimulatorSettings
    var sleep: @Sendable (Int64) async -> Void = { try? await Task.sleep(for: .milliseconds($0)) } // ≈ `delay(ms)`
    var randomPercent: @Sendable () -> Int = { Int.random(in: 0..<100) }

    func scan() async -> String {
        await sleep(Self.scanDelayMs)
        if let forced = settings.forcedBarcode.value { return forced }
        return randomPercent() < Self.unknownRatePercent
            ? ScanSimulatorSettings.unknownBarcode
            : catalog.products.randomElement()!.barcode
    }
}
