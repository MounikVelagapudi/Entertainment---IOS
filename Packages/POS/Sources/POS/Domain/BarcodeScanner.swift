/// Hardware seam. The real thing would wrap **VisionKit**'s `DataScannerViewController` (≈ CameraX + ML Kit).
/// ≈ Android's `interface BarcodeScanner { suspend fun scan(): String }`.
protocol BarcodeScanner: Sendable {
    func scan() async -> String
}
