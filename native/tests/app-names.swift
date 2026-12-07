let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
defer { try? FileManager.default.removeItem(at: root) }

func writePlist(_ dict: [String: Any], to url: URL) throws {
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    let plist = try PropertyListSerialization.data(fromPropertyList: dict, format: .xml, options: 0)
    try plist.write(to: url)
}

let app = root.appendingPathComponent("Example.app")
try writePlist(["CFBundleName": "Example", "CFBundleShortVersionString": "2.1"], to: app.appendingPathComponent("Info.plist"))
try writePlist(
    ["CFBundleDisplayName": "简体名称"],
    to: app.appendingPathComponent("zh-Hans-SG.lproj/InfoPlist.strings")
)
try writePlist(
    ["zh_TW": ["CFBundleDisplayName": "繁體名稱"], "en": ["CFBundleDisplayName": "English Name"]],
    to: app.appendingPathComponent("InfoPlist.loctable")
)

for (languages, expected) in [
    (["zh-Hans-CN", "en"], "简体名称"),
    (["zh-Hant-TW", "en"], "繁體名稱"),
    (["en-GB", "zh-Hans"], "English Name"),
] {
    let metadata = readAppMetadata(at: app, preferredLanguages: languages)
    precondition(metadata.preferredName == expected, "Expected \(expected), got \(metadata.preferredName ?? "nil")")
    precondition(Set(metadata.searchNames) == ["简体名称", "繁體名稱", "English Name", "Example"])
    precondition(metadata.version == "2.1")
    precondition(!metadata.accessDenied)
}

let missing = readAppMetadata(at: root.appendingPathComponent("Missing.app"), preferredLanguages: ["zh-Hans"])
precondition(missing.preferredName == nil && missing.searchNames == ["Missing"] && !missing.accessDenied)
precondition(isMetadataPermissionError(NSError(domain: NSCocoaErrorDomain, code: NSFileReadNoPermissionError)))
precondition(isMetadataPermissionError(NSError(domain: NSPOSIXErrorDomain, code: Int(EPERM))))
precondition(!isMetadataPermissionError(NSError(domain: NSPOSIXErrorDomain, code: Int(ENOENT))))
print("App metadata checks passed")

precondition(resolveGridResults([["MiHome.app", "iPhone"]], names: ["MiHome", "米家"]) == .target(0))
precondition(resolveGridResults([["MiHome Pro.app", "iPhone"]], names: ["MiHome"]) == .absent)
precondition(resolveGridResults([["Search App Store"]], names: ["MiHome"]) == .absent)

let macMaps = ["地图.app"]
let phoneGoogle = ["Google Maps.app", "iPhone"]
let mapsNames = ["Maps", "地图"]
precondition(resolveGridResults([macMaps, phoneGoogle], names: mapsNames) == .unmarked)
precondition(resolveGridResults([macMaps, phoneGoogle], names: ["Google Maps"]) == .target(1))
precondition(resolveGridResults([phoneGoogle, phoneGoogle], names: ["Google Maps"]) == .ambiguous)
precondition(resolveGridResults([macMaps], names: ["Google Maps"]) == .absent)

let directory: Set<String> = ["com.apple.Maps", "remote:com.google.Maps", "remote:com.autonavi.amap", "remote:com.apple.example"]
precondition(spotlightMirrorBundleIDs(from: directory) == ["com.google.Maps", "com.autonavi.amap", "com.apple.example"])
precondition(spotlightMirrorBundleIDs(from: []).isEmpty)
