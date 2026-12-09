import Testing
import Foundation
@testable import Hydro

@Suite("WaterLog Data Model & Formatting Tests")
struct WaterLogModelTests {

    @Test("Custom initialization assigns properties accurately")
    func customInitialization() {
        let id = UUID()
        let timestamp = Date(timeIntervalSince1970: 1700000000)
        let log = WaterLog(id: id, timestamp: timestamp, amountMl: 500, containerType: "Bottle")

        #expect(log.id == id)
        #expect(log.timestamp == timestamp)
        #expect(log.amountMl == 500)
        #expect(log.containerType == "Bottle")
    }

    @Test("Default initialization assigns valid defaults")
    func defaultInitialization() {
        let before = Date()
        let log = WaterLog(amountMl: 250)
        let after = Date()

        #expect(!log.id.uuidString.isEmpty)
        #expect(log.timestamp >= before)
        #expect(log.timestamp <= after)
        #expect(log.amountMl == 250)
        #expect(log.containerType == "Glass")
    }

    @Test("Formatted amount handles milliliter and liter formatting correctly")
    func formattedAmountDisplay() {
        // Sub-liter values
        let glass = WaterLog(amountMl: 250)
        #expect(glass.formattedAmount == "250 ml")

        let mug = WaterLog(amountMl: 350)
        #expect(mug.formattedAmount == "350 ml")

        let largeFlask = WaterLog(amountMl: 750)
        #expect(largeFlask.formattedAmount == "750 ml")

        // Exact liters
        let exactOneLiter = WaterLog(amountMl: 1000)
        #expect(exactOneLiter.formattedAmount == "1 L")

        let exactTwoLiters = WaterLog(amountMl: 2000)
        #expect(exactTwoLiters.formattedAmount == "2 L")

        // Fractional liters
        let fractionalLiter = WaterLog(amountMl: 1500)
        #expect(fractionalLiter.formattedAmount == "1.5 L")
    }

    @Test("Container icon mapping resolves correct SF Symbols")
    func containerIconMapping() {
        #expect(WaterLog(amountMl: 250, containerType: "Glass").containerIcon == "drop.fill")
        #expect(WaterLog(amountMl: 500, containerType: "Bottle").containerIcon == "waterbottle.fill")
        #expect(WaterLog(amountMl: 750, containerType: "Flask").containerIcon == "flask.fill")
        #expect(WaterLog(amountMl: 350, containerType: "Mug").containerIcon == "mug.fill")
        #expect(WaterLog(amountMl: 400, containerType: "Tumbler").containerIcon == "cup.and.saucer.fill")
        #expect(WaterLog(amountMl: 200, containerType: "Custom").containerIcon == "water.waves")
        #expect(WaterLog(amountMl: 200, containerType: "UnknownContainer").containerIcon == "water.waves")
    }

    @Test("ContainerPreset values and defaults are properly configured")
    func containerPresets() {
        #expect(ContainerPreset.allCases.count == 6)
        #expect(ContainerPreset.glass.defaultAmountMl == 250.0)
        #expect(ContainerPreset.bottle.defaultAmountMl == 500.0)
        #expect(ContainerPreset.flask.defaultAmountMl == 750.0)
        #expect(ContainerPreset.mug.defaultAmountMl == 350.0)
        #expect(ContainerPreset.tumbler.defaultAmountMl == 400.0)
        #expect(ContainerPreset.custom.defaultAmountMl == 250.0)

        #expect(!ContainerPreset.glass.icon.isEmpty)
        #expect(!ContainerPreset.bottle.icon.isEmpty)
        #expect(!ContainerPreset.flask.icon.isEmpty)
        #expect(!ContainerPreset.mug.icon.isEmpty)
        #expect(!ContainerPreset.tumbler.icon.isEmpty)
        #expect(!ContainerPreset.custom.icon.isEmpty)
    }
}
