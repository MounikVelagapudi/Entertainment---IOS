// DATA › Scanner: the simulated barcode scanner ≈ Android's `SimulatedBarcodeScannerTest`.

import Foundation
import PaymentSDK
import Testing
@testable import POS

/// ≈ `SimulatedBarcodeScannerTest`.
@Suite struct SimulatedBarcodeScannerTests {
    @Test func `given a scan then it takes about 700ms of aim time`() async {
        let slept = StateStream<Int64>(0)
        let scanner = SimulatedBarcodeScanner(catalog: ProductCatalog(), settings: ScanSimulatorSettings(), sleep: { slept.set($0) })
        _ = await scanner.scan()
        #expect(slept.value == 700)
    }

    @Test func `given a forced barcode then every scan returns it until cleared`() async {
        let settings = ScanSimulatorSettings()
        let scanner = SimulatedBarcodeScanner(catalog: ProductCatalog(), settings: settings, sleep: { _ in }, randomPercent: { 0 })
        settings.force(ScanSimulatorSettings.unknownBarcode)
        #expect(await scanner.scan() == "000000000000")
        settings.force(Catalog.hotDog.barcode)
        #expect(await scanner.scan() == Catalog.hotDog.barcode)
        settings.force(nil)
        #expect(await scanner.scan() == ScanSimulatorSettings.unknownBarcode) // randomPercent 0 < 10 → unknown
    }

    @Test func `given random scans then results are catalog items or the unknown code`() async {
        let catalog = ProductCatalog()
        let scanner = SimulatedBarcodeScanner(catalog: catalog, settings: ScanSimulatorSettings(), sleep: { _ in })
        for _ in 0..<50 {
            let code = await scanner.scan()
            #expect(code == ScanSimulatorSettings.unknownBarcode || catalog.lookup(code) != nil)
        }
    }
}
