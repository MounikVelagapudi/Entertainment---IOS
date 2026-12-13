// DOMAIN: the product catalog (barcode → product, prices in cents) ≈ Android's `ProductCatalogTest`.

import Foundation
import Testing
@testable import POS

/// ≈ `ProductCatalogTest` + `PosModelsTest`. **`@Suite`** groups tests ≈ one test class; **`@Test`** ≈ `@Test fun`.
@Suite struct ProductCatalogTests {
    let catalog = ProductCatalog()

    @Test func `given the catalog then it matches the README table`() {
        #expect(catalog.products.map(\.name) == ["Popcorn (L)", "Nachos", "Soda (M)", "Candy Bar", "Hot Dog", "Movie Ticket"])
        #expect(catalog.products.map(\.priceCents) == [899, 749, 499, 325, 599, 1499])
    }

    @Test func `given the catalog then barcodes are unique 12-digit UPCs and prices are positive`() {
        #expect(Set(catalog.products.map(\.barcode)).count == catalog.products.count)
        #expect(catalog.products.allSatisfy { $0.barcode.count == 12 && $0.barcode.allSatisfy(\.isNumber) && $0.priceCents > 0 })
    }

    @Test func `given a known barcode when looked up then the product comes back`() {
        #expect(catalog.lookup("490000000016")?.name == "Hot Dog")
    }

    // **Parameterized test** ≈ JUnit's `@ParameterizedTest @ValueSource`.
    @Test(arguments: ["000000000000", "", "abc", "49000000001"])
    func `given an unknown or malformed barcode when looked up then it is null`(barcode: String) {
        #expect(catalog.lookup(barcode) == nil)
    }
}
