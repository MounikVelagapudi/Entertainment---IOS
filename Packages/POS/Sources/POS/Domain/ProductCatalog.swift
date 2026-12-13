/// Hardcoded stand-in for a synced product catalog. ≈ Android's `@Singleton class ProductCatalog`.
struct ProductCatalog: Sendable {

    let products: [Product] = [
        Product(barcode: "012345678905", name: "Popcorn (L)", priceCents: 899),
        Product(barcode: "036000291452", name: "Nachos", priceCents: 749),
        Product(barcode: "042100005264", name: "Soda (M)", priceCents: 499),
        Product(barcode: "070847811169", name: "Candy Bar", priceCents: 325),
        Product(barcode: "490000000016", name: "Hot Dog", priceCents: 599),
        Product(barcode: "885909950805", name: "Movie Ticket", priceCents: 1499),
    ]

    /// `Dictionary(uniqueKeysWithValues:)` ≈ `products.associateBy { it.barcode }`.
    private var byBarcode: [String: Product] {
        Dictionary(uniqueKeysWithValues: products.map { ($0.barcode, $0) })
    }

    func lookup(_ barcode: String) -> Product? { byBarcode[barcode] }
}
