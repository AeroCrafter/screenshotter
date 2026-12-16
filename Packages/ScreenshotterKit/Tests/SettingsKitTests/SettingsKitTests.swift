import AnnotationKit
import ExportKit
import Foundation
import Testing

@testable import SettingsKit

@MainActor
@Suite("App settings", .serialized)
struct AppSettingsTests {
    func makeDefaults() -> UserDefaults {
        let name = "ScreenshotterTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    @Test func persistsChanges() {
        let defaults = makeDefaults()
        let settings = AppSettings(defaults: defaults)
        settings.saveFormat = .jpeg
        settings.playSounds = false
        settings.setStyle(AnnotationStyle(color: .blue, lineWidth: 9), for: .arrow)
        let reloaded = AppSettings(defaults: defaults)
        #expect(reloaded.saveFormat == .jpeg)
        #expect(reloaded.playSounds == false)
        #expect(reloaded.values.style(for: .arrow).lineWidth == 9)
        #expect(reloaded.values.style(for: .pen) == AnnotationTool.pen.defaultStyle)
    }

    @Test func missingKeysFallBackToDefaults() throws {
        let partial = #"{"saveFormat":"heic","playSounds":false}"#.data(using: .utf8)!
        let snapshot = try JSONDecoder().decode(SettingsSnapshot.self, from: partial)
        #expect(snapshot.saveFormat == .heic)
        #expect(snapshot.playSounds == false)
        #expect(snapshot.showQuickAccess == true)
        #expect(snapshot.toolbar.count == AnnotationTool.defaultToolbar.count)
    }

    @Test func invalidValuesDoNotBreakDecoding() throws {
        let data = #"{"saveFormat":"bmp","historyLimit":"many"}"#.data(using: .utf8)!
        let snapshot = try JSONDecoder().decode(SettingsSnapshot.self, from: data)
        #expect(snapshot.saveFormat == .png)
        #expect(snapshot.historyLimit == 500)
    }

    @Test func toolbarNormalizationAddsMissingTools() {
        let normalized = SettingsSnapshot.normalizedToolbar([ToolbarEntry(tool: .text, isVisible: false), ToolbarEntry(tool: .text)])
        #expect(normalized.first == ToolbarEntry(tool: .text, isVisible: false))
        #expect(normalized.count == AnnotationTool.allCases.count)
        #expect(Set(normalized.map(\.tool)).count == normalized.count)
    }

    @Test func exportImportAndReset() throws {
        let settings = AppSettings(defaults: makeDefaults())
        settings.filenameTemplate = "{app} {counter}"
        settings.hasCompletedOnboarding = true
        let data = try settings.exportJSON()
        let other = AppSettings(defaults: makeDefaults())
        try other.importJSON(data)
        #expect(other.filenameTemplate == "{app} {counter}")
        other.resetToDefaults()
        #expect(other.filenameTemplate == FilenameTemplate.defaultTemplate)
        #expect(other.hasCompletedOnboarding == true)
    }

    @Test func saveCounterIncrements() {
        let settings = AppSettings(defaults: makeDefaults())
        #expect(settings.nextSaveCounter() == 1)
        #expect(settings.nextSaveCounter() == 2)
        #expect(settings.saveCounter == 3)
    }

    @Test func toolStylesEncodeAsDictionary() throws {
        var snapshot = SettingsSnapshot()
        snapshot.toolStyles[.text] = AnnotationStyle(fontSize: 40)
        let json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(snapshot)) as? [String: Any]
        let styles = json?["toolStyles"] as? [String: Any]
        #expect(styles?["text"] != nil)
    }
}

@Suite("URL commands")
struct URLCommandTests {
    @Test func parsesCaptureCommands() {
        #expect(URLCommand(url: URL(string: "screenshotter://capture")!) == .capture(mode: .area, delay: 0, actions: nil, rect: nil))
        #expect(
            URLCommand(url: URL(string: "screenshotter://capture?mode=window&delay=3&action=copy,save")!)
                == .capture(mode: .window, delay: 3, actions: [.copy, .save], rect: nil))
        #expect(
            URLCommand(url: URL(string: "screenshotter://capture?rect=10,20,300,200&action=editor")!)
                == .capture(mode: .area, delay: 0, actions: [.openEditor], rect: CGRect(x: 10, y: 20, width: 300, height: 200)))
        #expect(URLCommand(url: URL(string: "screenshotter://capture?delay=500")!) == .capture(mode: .area, delay: 60, actions: nil, rect: nil))
    }

    @Test func parsesScriptedScrollingCapture() {
        #expect(
            URLCommand(url: URL(string: "screenshotter://capture?mode=scrolling&rect=0,0,800,600&duration=5&action=save")!)
                == .scrollingCapture(rect: CGRect(x: 0, y: 0, width: 800, height: 600), duration: 5, actions: [.save]))
        #expect(
            URLCommand(url: URL(string: "screenshotter://capture?mode=scrolling&rect=0,0,800,600")!)
                == .scrollingCapture(rect: CGRect(x: 0, y: 0, width: 800, height: 600), duration: 10, actions: nil))
        #expect(URLCommand(url: URL(string: "screenshotter://capture?mode=scrolling")!) == .capture(mode: .scrolling, delay: 0, actions: nil, rect: nil))
    }

    @Test func rejectsInvalidInput() {
        #expect(URLCommand(url: URL(string: "https://capture")!) == nil)
        #expect(URLCommand(url: URL(string: "screenshotter://capture?rect=1,2,3")!) == nil)
        #expect(URLCommand(url: URL(string: "screenshotter://unknown")!) == nil)
        #expect(URLCommand(url: URL(string: "screenshotter://open")!) == nil)
    }

    @Test func parsesOtherCommands() {
        #expect(URLCommand(url: URL(string: "screenshotter://history")!) == .history)
        #expect(URLCommand(url: URL(string: "screenshotter://settings")!) == .settings)
        #expect(URLCommand(url: URL(string: "screenshotter://all-in-one")!) == .allInOne)
        #expect(URLCommand(url: URL(string: "screenshotter://repeat?action=pin")!) == .repeatLast(actions: [.pin]))
        #expect(URLCommand(url: URL(string: "screenshotter://open?path=/tmp/a.png")!) == .open(URL(fileURLWithPath: "/tmp/a.png")))
    }
}
