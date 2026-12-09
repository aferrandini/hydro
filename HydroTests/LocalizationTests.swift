import Testing
import Foundation
@testable import Hydro

@Suite("Localization & Spanish Translation Tests")
struct LocalizationTests {
    private let spanish = Locale(identifier: "es")
    private let english = Locale(identifier: "en")

    @Test("Bundle includes English and Spanish localizations")
    func bundleIncludesEnglishAndSpanish() {
        #expect(L10n.localizedBundle(for: english) != nil)
        #expect(L10n.localizedBundle(for: spanish) != nil)
    }

    @Test("ContainerPreset preserves stable English rawValue and translates display names")
    func containerPresetsLocalizeToSpanish() {
        #expect(ContainerPreset.glass.rawValue == "Glass")
        #expect(ContainerPreset.bottle.rawValue == "Bottle")
        #expect(ContainerPreset.flask.rawValue == "Flask")
        #expect(ContainerPreset.mug.rawValue == "Mug")
        #expect(ContainerPreset.tumbler.rawValue == "Tumbler")
        #expect(ContainerPreset.custom.rawValue == "Custom")

        #expect(ContainerPreset.glass.localizedName(locale: spanish) == "Vaso")
        #expect(ContainerPreset.bottle.localizedName(locale: spanish) == "Botella")
        #expect(ContainerPreset.flask.localizedName(locale: spanish) == "Termo")
        #expect(ContainerPreset.mug.localizedName(locale: spanish) == "Taza")
        #expect(ContainerPreset.tumbler.localizedName(locale: spanish) == "Vaso térmico")
        #expect(ContainerPreset.custom.localizedName(locale: spanish) == "Personalizado")
    }

    @Test("WaterLog localizedContainerName translates persisted English container types")
    func waterLogLocalizedContainerName() {
        let glassLog = WaterLog(amountMl: 250, containerType: "Glass")
        let lowerBottleLog = WaterLog(amountMl: 500, containerType: "bottle")
        let customNamedLog = WaterLog(amountMl: 300, containerType: "Pitcher")

        #expect(glassLog.containerType == "Glass")
        #expect(glassLog.containerIcon == "drop.fill")
        #expect(glassLog.localizedContainerName(locale: spanish) == "Vaso")

        #expect(lowerBottleLog.containerIcon == "waterbottle.fill")
        #expect(lowerBottleLog.localizedContainerName(locale: spanish) == "Botella")

        #expect(customNamedLog.containerIcon == "water.waves")
        #expect(customNamedLog.localizedContainerName(locale: spanish) == "Pitcher")
    }

    @Test("Primary tab, navigation, and action strings localize cleanly to Spanish")
    func coreStringsTranslateToSpanish() {
        #expect(L10n.string("Today", locale: spanish) == "Hoy")
        #expect(L10n.string("History", locale: spanish) == "Historial")
        #expect(L10n.string("Settings", locale: spanish) == "Ajustes")
        #expect(L10n.string("Log Water", locale: spanish) == "Registrar agua")
        #expect(L10n.string("Save", locale: spanish) == "Guardar")
        #expect(L10n.string("Cancel", locale: spanish) == "Cancelar")
        #expect(L10n.string("Goal Reached!", locale: spanish) == "¡Objetivo cumplido!")
        #expect(L10n.string("Quick Log", locale: spanish) == "Registro rápido")
        #expect(L10n.string("Today's Logs", locale: spanish) == "Registros de hoy")
        #expect(L10n.string("Past Logs", locale: spanish) == "Registros anteriores")
        #expect(L10n.string("Clear All Data", locale: spanish) == "Borrar todos los datos")
        #expect(L10n.string("Delete All", locale: spanish) == "Eliminar todo")
        #expect(L10n.string("Daily Hydration", locale: spanish) == "Hidratación diaria")
        #expect(L10n.string("Track your daily water intake with a filling glass.", locale: spanish) == "Sigue tu consumo diario de agua con un vaso que se llena.")
        #expect(L10n.string("Reminders", locale: spanish) == "Recordatorios")
        #expect(L10n.string("Hourly Reminders", locale: spanish) == "Recordatorios cada hora")
        #expect(L10n.string("Start Time", locale: spanish) == "Hora de inicio")
        #expect(L10n.string("End Time", locale: spanish) == "Hora de fin")
        #expect(L10n.string("Manage Containers", locale: spanish) == "Administrar recipientes")
        #expect(L10n.string("Edit Log", locale: spanish) == "Editar registro")
        #expect(L10n.string("Undo", locale: spanish) == "Deshacer")
        #expect(L10n.string("Delete Hydration Log?", locale: spanish) == "¿Eliminar registro de hidratación?")

        // Phase 4 UX/UI strings
        #expect(HistoryTimeRange.sevenDays.localizedShortTitle(locale: spanish) == "7D")
        #expect(HistoryTimeRange.thirtyDays.localizedTitle(locale: spanish) == "30 días")
        #expect(HistoryTimeRange.twelveMonths.localizedTitle(locale: spanish) == "12 meses")
        #expect(L10n.string("Monthly Calendar", locale: spanish) == "Calendario mensual")
        #expect(L10n.string("Hourly Distribution", locale: spanish) == "Distribución horaria")
        #expect(L10n.string("Schedules", locale: spanish) == "Horarios")
        #expect(L10n.string("Intelligence", locale: spanish) == "Inteligencia")
        #expect(L10n.string("Integrations", locale: spanish) == "Integraciones")
        #expect(L10n.string("Smart Hydration Insights", locale: spanish) == "Recomendaciones inteligentes")
        #expect(L10n.string("Collecting data (\(3)/\(5) days)", locale: spanish) == "Recopilando datos (3/5 días)")
        #expect(L10n.string("\(4)/30 Days Met", locale: spanish) == "4/30 días cumplidos")
        #expect(L10n.string("\(2)/12 Months Met", locale: spanish) == "2/12 meses cumplidos")
    }

    @Test("Interpolated and pluralized Spanish strings format accurately")
    func interpolatedAndPluralizedStrings() {
        #expect(L10n.string("\(500) ml left", locale: spanish) == "Quedan 500 ml")
        #expect(L10n.string("Goal \(2000) ml", locale: spanish) == "Objetivo 2000 ml")
        #expect(L10n.string("Goal: \(2000) ml / day", locale: spanish) == "Objetivo: 2000 ml / día")
        #expect(L10n.string("\(5)/7 Days Met", locale: spanish) == "5/7 días cumplidos")
        #expect(L10n.string("\(75)% of your daily goal achieved", locale: spanish) == "75% de tu objetivo diario completado")
        #expect(L10n.string("Add \(250) milliliters, \("Vaso")", locale: spanish) == "Añadir 250 mililitros, Vaso")
        #expect(L10n.string("Delete log of \(250) milliliters", locale: spanish) == "Eliminar registro de 250 mililitros")

        let singular = L10n.string("\(1) entries", locale: spanish)
        let plural = L10n.string("\(3) entries", locale: spanish)
        #expect(singular == "1 registro")
        #expect(plural == "3 registros")

        let oneReminder = L10n.string("\(1) reminders", locale: spanish)
        let manyReminders = L10n.string("\(15) reminders", locale: spanish)
        #expect(oneReminder == "1 recordatorio")
        #expect(manyReminders == "15 recordatorios")
        #expect(L10n.string("You will receive \(manyReminders) between \("08:00") and \("22:00").", locale: spanish) == "Recibirás 15 recordatorios entre las 08:00 y las 22:00.")
    }

    @Test("Localizable.xcstrings contains valid Spanish translations for every key")
    func stringCatalogCompleteness() throws {
        let testFileURL = URL(fileURLWithPath: #filePath)
        let repoRoot = testFileURL.deletingLastPathComponent().deletingLastPathComponent()
        let catalogURL = repoRoot.appendingPathComponent("Hydro/Localizable.xcstrings")
        let data = try Data(contentsOf: catalogURL)

        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        #expect(json?["sourceLanguage"] as? String == "en")

        let strings = try #require(json?["strings"] as? [String: [String: Any]])
        #expect(!strings.isEmpty)

        for (key, entry) in strings {
            let localizations = try #require(entry["localizations"] as? [String: Any], "Missing localizations for key: \(key)")
            #expect(localizations["en"] != nil, "Missing English localization for key: \(key)")
            #expect(localizations["es"] != nil, "Missing Spanish localization for key: \(key)")
        }
    }
}
