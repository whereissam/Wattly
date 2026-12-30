import XCTest
@testable import WattlyKit

final class HardwareDetectorTests: XCTestCase {

    func testClassifiesKnownAppleSiliconGenerations() {
        XCTAssertEqual(HardwareDetector.classifyChip(cpuBrand: "Apple M1", model: "MacBookAir10,1"), .m1)
        XCTAssertEqual(HardwareDetector.classifyChip(cpuBrand: "Apple M2 Max", model: "Mac14,6"), .m2)
        XCTAssertEqual(HardwareDetector.classifyChip(cpuBrand: "Apple M3 Pro", model: "Mac15,6"), .m3)
        XCTAssertEqual(HardwareDetector.classifyChip(cpuBrand: "Apple M4 Pro", model: "Mac16,8"), .m4)
    }

    func testNewerAppleSiliconIsNotTreatedAsM1() {
        // Unknown future chips must get the cautious (partial-support) family,
        // never the fully-supported M1 path.
        XCTAssertEqual(HardwareDetector.classifyChip(cpuBrand: "Apple M5", model: "Mac17,1"), .m4)
        XCTAssertEqual(HardwareDetector.classifyChip(cpuBrand: "Apple M10 Ultra", model: "Mac30,1"), .m4)
        XCTAssertEqual(HardwareDetector.classifyChip(cpuBrand: "Apple processor", model: "Mac17,1"), .m4)
    }

    func testIntelAndModelFallback() {
        XCTAssertEqual(
            HardwareDetector.classifyChip(cpuBrand: "Intel(R) Core(TM) i9-9880H CPU @ 2.30GHz", model: "MacBookPro16,1"),
            .intel
        )
        XCTAssertEqual(HardwareDetector.classifyChip(cpuBrand: "", model: "Mac15,3"), .m3)
        XCTAssertEqual(HardwareDetector.classifyChip(cpuBrand: "", model: "Unknown"), .unknown)
    }

    func testGenerationParsing() {
        XCTAssertEqual(HardwareDetector.appleSiliconGeneration("Apple M4 Pro"), 4)
        XCTAssertEqual(HardwareDetector.appleSiliconGeneration("Apple M12"), 12)
        XCTAssertNil(HardwareDetector.appleSiliconGeneration("Apple processor"))
    }

    func testDisplayChipNameKeepsTierSuffix() {
        XCTAssertEqual(HardwareDetector.displayChipName(cpuBrand: "Apple M4 Pro", family: .m4), "Apple M4 Pro")
        XCTAssertEqual(HardwareDetector.displayChipName(cpuBrand: "Intel(R) Core(TM) i7", family: .intel), "Intel")
        XCTAssertEqual(HardwareDetector.displayChipName(cpuBrand: "", family: .unknown), "Unknown")
    }

    func testHardwareInfoChipNameDefaultsToFamily() {
        let keys = SMCKeySet(chargeLimitKey: nil, inhibitChargingKey: nil, inhibitChargingFallbackKey: nil,
                             forceDischargeKey: nil, magSafeLEDKey: nil)
        let info = HardwareInfo(modelIdentifier: "Mac16,8", chipFamily: .m4, support: .partial, smcKeys: keys)
        XCTAssertEqual(info.chipName, "Apple M4")
    }
}
