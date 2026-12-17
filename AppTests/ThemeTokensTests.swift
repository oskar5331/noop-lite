import XCTest
@testable import NoopLite

/// The generated theme (tools/gen-theme → ThemeTokens.swift) matches the bundled tokens.json, so an
/// edit to the tokens without regenerating fails here.
final class ThemeTokensTests: XCTestCase {

    private func tokens() throws -> [String: Any] {
        let url = try XCTUnwrap(Bundle.main.url(forResource: "tokens", withExtension: "json")
            ?? Bundle.allBundles.lazy.compactMap { $0.url(forResource: "tokens", withExtension: "json") }.first,
            "tokens.json is bundled from App/Resources/Theme")
        let object = try JSONSerialization.jsonObject(with: Data(contentsOf: url))
        return try XCTUnwrap(object as? [String: Any])
    }

    private func hex(_ value: String, in raw: [String: [String: String]], theme: String) throws -> UInt32 {
        if value.hasPrefix("{"), value.hasSuffix("}") {
            let target = String(value.dropFirst().dropLast())
            return try hex(XCTUnwrap(raw[target]?[theme]), in: raw, theme: theme)
        }
        return try XCTUnwrap(UInt32(value.dropFirst(), radix: 16), value)
    }

    func testEveryColourRoleMatchesTokensJson() throws {
        let color = try XCTUnwrap(tokens()["color"] as? [String: Any])
        let themes = try XCTUnwrap(color["themes"] as? [[String: Any]]).compactMap { $0["id"] as? String }
        let list = try XCTUnwrap(color["tokens"] as? [[String: Any]])
        var raw: [String: [String: String]] = [:]
        for t in list {
            raw[try XCTUnwrap(t["name"] as? String)] = try XCTUnwrap(t["value"] as? [String: String])
        }
        XCTAssertEqual(raw.count, 25)
        XCTAssertEqual(themes, ThemePalette.all.map(\.id))
        for theme in themes {
            let palette = try XCTUnwrap(ThemePalette.all.first { $0.id == theme })
            XCTAssertEqual(Set(palette.byTokenName.keys), Set(raw.keys), "roles in \(theme)")
            for (name, values) in raw {
                let expected = try hex(XCTUnwrap(values[theme]), in: raw, theme: theme)
                XCTAssertEqual(palette.byTokenName[name], expected, "\(name) in \(theme)")
            }
        }
        XCTAssertEqual(ThemePalette.dark.success, ThemePalette.dark.accent, "alias resolved")
    }

    func testScalesMatchTokensJson() throws {
        let root = try tokens()
        func values(_ key: String) throws -> [String: String] {
            let list = try XCTUnwrap((root[key] as? [String: Any])?["tokens"] as? [[String: Any]])
            return Dictionary(uniqueKeysWithValues: list.compactMap { t in
                (t["name"] as? String).flatMap { n in (t["value"] as? String).map { (n, $0) } }
            })
        }
        let space = try values("spacing"), radius = try values("radius"), size = try values("size")
        XCTAssertEqual(space["space-1"], "4px")
        XCTAssertEqual(ThemeSpace.s1, 4)
        XCTAssertEqual(space["space-12"], "52px")
        XCTAssertEqual(ThemeSpace.s12, 52)
        XCTAssertEqual(radius["radius-sm"], "\(Int(ThemeRadius.sm))px")
        XCTAssertEqual(radius["radius-xl"], "\(Int(ThemeRadius.xl))px")
        XCTAssertEqual(size["touch-min"], "\(Int(ThemeSize.touchMin))px")
        XCTAssertEqual(size["ring-size"], "\(Int(ThemeSize.ringSize))px")
        XCTAssertEqual(size["ring-stroke"], "\(Int(ThemeSize.ringStroke))px")
        XCTAssertEqual(ThemeType.displayHero.size, 120)
        XCTAssertEqual(ThemeType.displayHero.tracking, -6)
        XCTAssertTrue(ThemeType.log.monospaced)
        XCTAssertEqual(ThemeType.all.count, 13)
    }

    func testThemeChoiceResolvesPalette() {
        XCTAssertEqual(ThemeChoice.dark.palette(systemIsDark: false), .dark)
        XCTAssertEqual(ThemeChoice.light.palette(systemIsDark: true), .light)
        XCTAssertEqual(ThemeChoice.system.palette(systemIsDark: true), .dark)
        XCTAssertEqual(ThemeChoice.system.palette(systemIsDark: false), .light)
        XCTAssertNil(ThemeChoice.system.forcesDark)
        XCTAssertEqual(ThemeChoice.dark.forcesDark, true)
    }
}
