import AppKit
import ApplicationServices
import CoreGraphics
import Foundation

// MARK: - Data Models

struct IPhoneAppInfo: Codable {
    let bundleId: String
    let name: String
    let shortName: String?
    let searchNames: [String]
    let version: String
    let path: String
    let iconPath: String?
    let metadataAccessDenied: Bool
}

struct LaunchResult: Codable {
    let ok: Bool
    let error: String?
    let message: String
    let method: String?
}

// MARK: - Helpers

func sanitizeFilename(_ input: String) -> String {
    let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "._-"))
    return String(input.unicodeScalars.map { allowed.contains($0) ? Character($0) : "_" })
}

struct AppMetadata {
    let preferredName: String?
    let searchNames: [String]
    let version: String
    let accessDenied: Bool
}

func isMetadataPermissionError(_ error: NSError) -> Bool {
    switch error.domain {
    case NSCocoaErrorDomain:
        return error.code == NSFileReadNoPermissionError
    case NSPOSIXErrorDomain:
        return error.code == Int(EACCES) || error.code == Int(EPERM)
    default:
        return false
    }
}

func readAppMetadata(at bundleURL: URL, preferredLanguages: [String]) -> AppMetadata {
    var accessDenied = false
    var searchNames: [String] = []
    var namesByLocale: [String: String] = [:]

    func readPlist(_ url: URL) -> [String: Any] {
        do {
            let content = try Data(contentsOf: url)
            return try PropertyListSerialization.propertyList(from: content, options: [], format: nil) as? [String: Any] ?? [:]
        } catch {
            if isMetadataPermissionError(error as NSError) { accessDenied = true }
            return [:]
        }
    }

    func record(_ dict: [String: Any], locale: String? = nil) -> String? {
        let names = ["CFBundleDisplayName", "CFBundleName"].compactMap { key in
            (dict[key] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        }.filter { !$0.isEmpty }
        searchNames.append(contentsOf: names)
        if let locale, namesByLocale[locale] == nil { namesByLocale[locale] = names.first }
        return names.first
    }

    let info = readPlist(bundleURL.appendingPathComponent("Info.plist"))
    _ = record(info)
    let developmentRegion = info["CFBundleDevelopmentRegion"] as? String ?? "en"
    let languages = preferredLanguages + [developmentRegion]
    var searchableLanguageCodes = Set(languages.compactMap { Locale.Language(identifier: $0).languageCode?.identifier })
    searchableLanguageCodes.formUnion(["en", "zh"])

    func isSearchableLocale(_ locale: String) -> Bool {
        locale == "Base" || Locale.Language(identifier: locale).languageCode.map {
            searchableLanguageCodes.contains($0.identifier)
        } == true
    }

    let localizations = readPlist(bundleURL.appendingPathComponent("InfoPlist.loctable"))
    for locale in localizations.keys.sorted() where isSearchableLocale(locale) {
        if let localized = localizations[locale] as? [String: Any] {
            _ = record(localized, locale: locale)
        }
    }

    do {
        let entries = try FileManager.default.contentsOfDirectory(atPath: bundleURL.path)
        for entry in entries.sorted() where entry.hasSuffix(".lproj") {
            let locale = String(entry.dropLast(".lproj".count))
            if isSearchableLocale(locale) {
                let strings = bundleURL.appendingPathComponent(entry).appendingPathComponent("InfoPlist.strings")
                _ = record(readPlist(strings), locale: locale)
            }
        }
    } catch {
        if isMetadataPermissionError(error as NSError) { accessDenied = true }
    }

    let preferredLocale = Bundle.preferredLocalizations(from: namesByLocale.keys.sorted(), forPreferences: languages).first
    let localizedName = preferredLocale.flatMap { namesByLocale[$0] }
    let stem = bundleURL.deletingPathExtension().lastPathComponent
    if !stem.isEmpty { searchNames.append(stem) }

    let version = ["CFBundleShortVersionString", "CFBundleVersion"]
        .compactMap { info[$0] as? String }
        .first { !$0.isEmpty } ?? "1.0"
    return AppMetadata(
        preferredName: localizedName,
        searchNames: searchNames,
        version: version,
        accessDenied: accessDenied
    )
}

func writePNGIcon(appPath: String, to destURL: URL, size: Int) -> Bool {
    let image = NSWorkspace.shared.icon(forFile: appPath)
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: size,
        pixelsHigh: size,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else {
        return false
    }

    rep.size = NSSize(width: size, height: size)
    NSGraphicsContext.saveGraphicsState()
    if let ctx = NSGraphicsContext(bitmapImageRep: rep) {
        NSGraphicsContext.current = ctx
        ctx.imageInterpolation = .high
        image.draw(
            in: NSRect(x: 0, y: 0, width: size, height: size),
            from: .zero,
            operation: .copy,
            fraction: 1.0
        )
    }
    NSGraphicsContext.restoreGraphicsState()

    guard let pngData = rep.representation(using: .png, properties: [:]) else {
        return false
    }
    do {
        try pngData.write(to: destURL, options: .atomic)
        return true
    } catch {
        return false
    }
}

func renderIconIfNeeded(appPath: String, bundleId: String, version: String, iconDir: URL?) -> String? {
    guard let iconDir else { return nil }
    let fm = FileManager.default
    try? fm.createDirectory(at: iconDir, withIntermediateDirectories: true)

    let filename = sanitizeFilename("\(bundleId)-\(version)") + ".png"
    let destURL = iconDir.appendingPathComponent(filename)
    if fm.fileExists(atPath: destURL.path) {
        return destURL.path
    }
    return writePNGIcon(appPath: appPath, to: destURL, size: 128) ? destURL.path : nil
}

// The English source string is also the fallback for missing translations.
let interfaceStrings: [String: String] = {
    let file = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent()
        .appendingPathComponent("localizations.json")
    guard let data = try? Data(contentsOf: file),
          let catalog = try? JSONDecoder().decode([String: [String: String]].self, from: data) else { return [:] }
    let available = ["en"] + catalog.keys.sorted()
    let language = Bundle.preferredLocalizations(from: available, forPreferences: Locale.preferredLanguages + ["en"]).first
    return language.flatMap { catalog[$0] } ?? [:]
}()

func localized(_ english: String) -> String { interfaceStrings[english] ?? english }

// MARK: - User-selected mirror folder

func chooseMirrorFolder(appPath: String, bookmarkPath: String) throws {
    let bundle = URL(fileURLWithPath: appPath)
    let folder = bundle.deletingLastPathComponent().deletingLastPathComponent().standardizedFileURL
    guard folder.lastPathComponent.hasPrefix("Placeholders-"), folder.pathExtension == "noindex" else {
        throw CocoaError(.fileReadUnsupportedScheme)
    }
    let application = NSApplication.shared
    application.setActivationPolicy(.accessory)
    application.activate(ignoringOtherApps: true)
    let panel = NSOpenPanel()
    panel.canChooseFiles = false
    panel.canChooseDirectories = true
    panel.directoryURL = folder
    panel.prompt = localized("Choose Mirror Folder")
    panel.message = localized("Select {folder} to read mirrored app names.").replacingOccurrences(of: "{folder}", with: folder.lastPathComponent)
    guard panel.runModal() == .OK, let selected = panel.url else { return }
    guard selected.standardizedFileURL.path == folder.path else {
        throw NSError(domain: "MirrorFolder", code: 1, userInfo: [NSLocalizedDescriptionKey: panel.message ?? "Wrong folder"])
    }
    let active = selected.startAccessingSecurityScopedResource()
    defer { if active { selected.stopAccessingSecurityScopedResource() } }
    _ = try Data(contentsOf: bundle.appendingPathComponent("Info.plist"))
    let data = try selected.bookmarkData(options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess], includingResourceValuesForKeys: nil, relativeTo: nil)
    try data.write(to: URL(fileURLWithPath: bookmarkPath), options: .atomic)
    print("saved")
}

func listWithFolderAccess(iconDir: String?, bookmarkPath: String?) -> Int32 {
    var folder: URL?
    var status = "no bookmark"
    if let bookmarkPath, FileManager.default.fileExists(atPath: bookmarkPath) {
        do {
            let file = URL(fileURLWithPath: bookmarkPath)
            var stale = false
            let url = try URL(resolvingBookmarkData: Data(contentsOf: file), options: [.withSecurityScope, .withoutUI], relativeTo: nil, bookmarkDataIsStale: &stale)
            if url.startAccessingSecurityScopedResource() {
                folder = url
                status = "scope active"
                if stale {
                    let renewed = try url.bookmarkData(options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess], includingResourceValuesForKeys: nil, relativeTo: nil)
                    try renewed.write(to: file, options: .atomic)
                }
            } else { status = "scope inactive" }
        } catch {
            let e = error as NSError
            status = "bookmark error " + e.domain + " " + String(e.code)
        }
    }
    defer { folder?.stopAccessingSecurityScopedResource() }
    fputs(status + "\n", stderr)
    return listRemoteApps(iconDirPath: iconDir)
}

// MARK: - List Command

func listRemoteApps(iconDirPath: String?) -> Int32 {
    guard let lsAppRecordClass = NSClassFromString("LSApplicationRecord") as? NSObject.Type else {
        fputs(localized("Mirrored app records are unavailable") + "\n", stderr)
        return 1
    }

    let sel = NSSelectorFromString("remotePlaceholderEnumerator")
    guard lsAppRecordClass.responds(to: sel),
          let unmanagedEnum = lsAppRecordClass.perform(sel),
          let enumerator = unmanagedEnum.takeUnretainedValue() as? NSEnumerator else {
        fputs(localized("Mirrored app records are unavailable") + "\n", stderr)
        return 1
    }

    let iconDirURL = iconDirPath.map { URL(fileURLWithPath: $0, isDirectory: true) }
    let preferredLanguages = Locale.preferredLanguages
    let preferredNameSelector = NSSelectorFromString("localizedNameWithPreferredLocalizations:")
    var apps: [IPhoneAppInfo] = []
    var seenBundleIds = Set<String>()

    while let obj = enumerator.nextObject() as? NSObject {
        guard let bundleId = obj.value(forKey: "bundleIdentifier") as? String,
              let url = obj.value(forKey: "URL") as? URL else {
            continue
        }
        if !seenBundleIds.insert(bundleId).inserted {
            continue
        }

        let localizedName = obj.responds(to: preferredNameSelector)
            ? obj.perform(preferredNameSelector, with: preferredLanguages as NSArray)?.takeUnretainedValue() as? String
            : nil
        let registeredName = obj.value(forKey: "localizedName") as? String
        let localizedShortName = obj.value(forKey: "localizedShortName") as? String
        let metadata = readAppMetadata(at: url, preferredLanguages: preferredLanguages)
        let names = [metadata.preferredName, localizedName, registeredName, localizedShortName].compactMap { $0 }
        var seenNames = Set<String>()
        let searchNames = (names + metadata.searchNames)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && seenNames.insert($0).inserted }
        let iconPath = renderIconIfNeeded(appPath: url.path, bundleId: bundleId, version: metadata.version, iconDir: iconDirURL)

        apps.append(IPhoneAppInfo(
            bundleId: bundleId,
            name: searchNames.first ?? bundleId,
            shortName: localizedShortName,
            searchNames: searchNames,
            version: metadata.version,
            path: url.path,
            iconPath: iconPath,
            metadataAccessDenied: metadata.accessDenied
        ))
    }

    apps.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }

    let encoder = JSONEncoder()
    encoder.outputFormatting = [.withoutEscapingSlashes]
    if let data = try? encoder.encode(apps), let json = String(data: data, encoding: .utf8) {
        print(json)
        return 0
    }
    return 1
}

// MARK: - Accessibility & Spotlight Bridge

func axCopyAttribute(_ element: AXUIElement, _ attribute: String) -> CFTypeRef? {
    var value: CFTypeRef?
    let err = AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
    return err == .success ? value : nil
}

func axString(_ element: AXUIElement, _ attribute: String) -> String? {
    return axCopyAttribute(element, attribute) as? String
}

func axChildren(_ element: AXUIElement) -> [AXUIElement] {
    return (axCopyAttribute(element, kAXChildrenAttribute) as? [AXUIElement]) ?? []
}

func findSpotlightAppPID() -> pid_t? {
    let candidates = ["com.apple.campo", "com.apple.Spotlight"]
    for bundleId in candidates {
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundleId)
        if let app = running.first {
            // Prefer one that currently has at least one AX window
            let axApp = AXUIElementCreateApplication(app.processIdentifier)
            if let windows = axCopyAttribute(axApp, kAXWindowsAttribute) as? [AXUIElement], !windows.isEmpty {
                return app.processIdentifier
            }
        }
    }
    for bundleId in candidates {
        if let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleId).first {
            return app.processIdentifier
        }
    }
    return nil
}

func findFirstTextField(in root: AXUIElement, depth: Int = 0) -> AXUIElement? {
    if depth > 10 { return nil }
    let role = axString(root, kAXRoleAttribute)
    if role == kAXTextFieldRole {
        return root
    }
    for child in axChildren(root) {
        if let found = findFirstTextField(in: child, depth: depth + 1) {
            return found
        }
    }
    return nil
}

struct AXCandidate {
    let element: AXUIElement
    let score: Int
}

func collectText(in element: AXUIElement, depth: Int = 0) -> [String] {
    if depth > 4 { return [] }
    var texts: [String] = []
    for attr in [kAXTitleAttribute, kAXDescriptionAttribute, kAXValueAttribute, kAXHelpAttribute, kAXIdentifierAttribute, "AXLabel"] {
        if let s = axString(element, attr), !s.isEmpty {
            texts.append(s)
        }
    }
    for child in axChildren(element) {
        texts.append(contentsOf: collectText(in: child, depth: depth + 1))
    }
    return texts
}

func findBestAppResult(in root: AXUIElement, targetNames: [String], depth: Int = 0) -> AXCandidate? {
    if depth > 12 { return nil }
    let role = axString(root, kAXRoleAttribute) ?? ""
    let lowerTargets = targetNames.map { $0.lowercased() }

    if role == kAXButtonRole || role == kAXRowRole || role == kAXCellRole || role == "AXGroup" || role == kAXStaticTextRole {
        let ownTexts = [
            axString(root, kAXTitleAttribute),
            axString(root, kAXDescriptionAttribute),
            axString(root, kAXValueAttribute),
            axString(root, kAXHelpAttribute),
            axString(root, kAXIdentifierAttribute),
            axString(root, "AXLabel")
        ].compactMap { $0 }.filter { !$0.isEmpty }

        let allTexts = collectText(in: root)
        let joinedLower = allTexts.joined(separator: " | ").lowercased()
        let ownLower = ownTexts.map { $0.lowercased() }

        // Exclude "App Store" / web-search fallback rows unless the user actually picked App Store
        let targetingAppStore = lowerTargets.contains("app store")
        if !targetingAppStore && (joinedLower.contains("app store") || joinedLower.contains("search web") || joinedLower.contains("搜索网页")) {
            return nil
        }

        let exactMatch = lowerTargets.contains { target in
            ownLower.contains(target) || allTexts.contains(where: { $0.lowercased() == target })
        }
        let prefixMatch = !exactMatch && lowerTargets.contains { target in
            allTexts.contains(where: { $0.lowercased().hasPrefix(target) })
        }

        if exactMatch || prefixMatch {
            var score = exactMatch ? 100 : 50
            if joinedLower.contains("iphone") || joinedLower.contains("mirroring") || joinedLower.contains("镜像") {
                score += 200
            }
            if role == kAXButtonRole || role == kAXRowRole || role == kAXCellRole {
                score += 20
            }
            if role == "AXGroup" {
                score -= 10
            }
            if role == kAXStaticTextRole {
                score -= 20
            }
            return AXCandidate(element: root, score: score)
        }
    }

    var best: AXCandidate?
    for child in axChildren(root) {
        if let cand = findBestAppResult(in: child, targetNames: targetNames, depth: depth + 1) {
            if best == nil || cand.score > best!.score {
                best = cand
            }
        }
    }
    return best
}

func postKey(_ keyCode: CGKeyCode, flags: CGEventFlags = []) {
    let source = CGEventSource(stateID: .hidSystemState)
    if let down = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true) {
        down.flags = flags
        down.post(tap: .cghidEventTap)
    }
    if let up = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false) {
        up.flags = flags
        up.post(tap: .cghidEventTap)
    }
}

func emitLaunchResult(_ result: LaunchResult, exitCode: Int32) -> Int32 {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.withoutEscapingSlashes]
    if let data = try? encoder.encode(result), let json = String(data: data, encoding: .utf8) {
        print(json)
    }
    return exitCode
}

func resolveSpotlightAppURL() -> URL? {
    let runningCandidates: [(bundleId: String, fallbackPath: String)] = [
        ("com.apple.campo", "/System/Applications/Siri AI.app"),
        ("com.apple.Spotlight", "/System/Library/CoreServices/Spotlight.app"),
    ]
    for item in runningCandidates {
        if let app = NSRunningApplication.runningApplications(withBundleIdentifier: item.bundleId).first,
           let url = app.bundleURL {
            return url
        }
    }
    for item in runningCandidates {
        if FileManager.default.fileExists(atPath: item.fallbackPath) {
            return URL(fileURLWithPath: item.fallbackPath)
        }
    }
    return nil
}

func openSpotlightApps() -> (ok: Bool, errorMessage: String?) {
    guard let url = URL(string: "spotlight://apps") else {
        return (false, localized("Could not open Spotlight"))
    }
    guard let appURL = resolveSpotlightAppURL() else {
        return (false, localized("Could not open Spotlight"))
    }
    let sema = DispatchSemaphore(value: 0)
    let config = NSWorkspace.OpenConfiguration()
    config.activates = true
    var openError: Error?
    NSWorkspace.shared.open([url], withApplicationAt: appURL, configuration: config) { _, error in
        openError = error
        sema.signal()
    }
    _ = sema.wait(timeout: .now() + 3.0)
    if let openError {
        return (false, openError.localizedDescription)
    }
    return (true, nil)
}

func launchViaSpotlight(primaryName: String, altNames: [String], delayMs: Int) -> Int32 {
    let promptKey = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
    let options = [promptKey: true] as CFDictionary
    if !AXIsProcessTrustedWithOptions(options) {
        return emitLaunchResult(
            LaunchResult(
                ok: false,
                error: "ACCESSIBILITY_REQUIRED",
                message: localized("Enable Accessibility for Raycast so it can drive Spotlight."),
                method: nil
            ),
            exitCode: 2
        )
    }

    let openStatus = openSpotlightApps()
    if !openStatus.ok {
        return emitLaunchResult(
            LaunchResult(
                ok: false,
                error: "OPEN_SPOTLIGHT_FAILED",
                message: openStatus.errorMessage ?? localized("Could not open Spotlight"),
                method: nil
            ),
            exitCode: 1
        )
    }

    // Wait for Spotlight window & search field to appear
    var spotlightWindow: AXUIElement?
    var textField: AXUIElement?
    let waitDeadline = Date().addingTimeInterval(2.0)

    while Date() < waitDeadline {
        if let pid = findSpotlightAppPID() {
            let axApp = AXUIElementCreateApplication(pid)
            if let windows = axCopyAttribute(axApp, kAXWindowsAttribute) as? [AXUIElement], let win = windows.first {
                spotlightWindow = win
                if let tf = findFirstTextField(in: win) {
                    textField = tf
                    break
                }
            }
        }
        Thread.sleep(forTimeInterval: 0.025)
    }

    if let tf = textField {
        AXUIElementSetAttributeValue(tf, kAXFocusedAttribute as CFString, kCFBooleanTrue)
    } else {
        // Fallback: Cmd+F often focuses the search bar in Spotlight Apps view
        Thread.sleep(forTimeInterval: 0.15)
    }

    // Save previous clipboard string, paste query cleanly (supports Chinese & English), then restore
    let pb = NSPasteboard.general
    let previousString = pb.string(forType: .string)
    pb.clearContents()
    pb.setString(primaryName, forType: .string)
    let ourChangeCount = pb.changeCount

    // Cmd+A then Cmd+V
    postKey(0x00, flags: .maskCommand) // A
    Thread.sleep(forTimeInterval: 0.03)
    postKey(0x09, flags: .maskCommand) // V

    // Wait for Spotlight search results to settle
    let settleSeconds = max(0.18, Double(delayMs) / 1000.0)
    Thread.sleep(forTimeInterval: settleSeconds)

    // Restore clipboard if nothing else modified it
    if pb.changeCount == ourChangeCount, let previousString {
        pb.clearContents()
        pb.setString(previousString, forType: .string)
    }

    // Verify in Spotlight's AX tree before pressing Return so we never open App Store or the wrong app
    var candidateNames = [primaryName] + altNames
    var seen = Set<String>()
    candidateNames = candidateNames.filter { !$0.isEmpty && seen.insert($0).inserted }

    if let win = spotlightWindow {
        let matchDeadline = Date().addingTimeInterval(0.9)
        var bestMatch: AXCandidate?
        while Date() < matchDeadline {
            if let cand = findBestAppResult(in: win, targetNames: candidateNames) {
                bestMatch = cand
                if cand.score >= 250 {
                    break
                }
            }
            Thread.sleep(forTimeInterval: 0.05)
        }

        if let match = bestMatch {
            let pressErr = AXUIElementPerformAction(match.element, kAXPressAction as CFString)
            if pressErr == .success {
                return emitLaunchResult(
                    LaunchResult(ok: true, error: nil, message: "Launched via Spotlight AX match", method: "ax_press_match"),
                    exitCode: 0
                )
            }
            // Element matched in AX tree but doesn't support AXPress directly; safe to press Return
            postKey(0x24)
            return emitLaunchResult(
                LaunchResult(ok: true, error: nil, message: "Verified match and triggered Return", method: "ax_verified_return"),
                exitCode: 0
            )
        }
    }

    return emitLaunchResult(
        LaunchResult(
            ok: false,
            error: "MATCH_NOT_VERIFIED",
            message: localized("Spotlight could not match “{app}”. Launch canceled.").replacingOccurrences(of: "{app}", with: primaryName),
            method: "ax_verify_failed"
        ),
        exitCode: 1
    )
}

// MARK: - CLI Entrypoint

let args = CommandLine.arguments
guard args.count >= 2 else {
    fputs("Usage:\n  iphone-apps-helper list [--icon-dir <dir>]\n  iphone-apps-helper launch --name <name> [--alt-name <name>]... [--delay <ms>]\n", stderr)
    exit(1)
}

let command = args[1]
if command == "ui-strings" {
    FileHandle.standardOutput.write(try JSONEncoder().encode(interfaceStrings))
} else if command == "choose-folder", args.count == 4 {
    do { try chooseMirrorFolder(appPath: args[2], bookmarkPath: args[3]) }
    catch { fputs(error.localizedDescription + "\n", stderr); exit(1) }
} else if command == "check-ax" {
    let promptKey = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
    let options = [promptKey: true] as CFDictionary
    let trusted = AXIsProcessTrustedWithOptions(options)
    print("{\"trusted\":\(trusted ? "true" : "false")}")
    exit(0)
} else if command == "gen-ext-icon" {
    let target = args.count >= 3 ? args[2] : "assets/extension-icon.png"
    let ok = writePNGIcon(
        appPath: "/System/Applications/iPhone Mirroring.app",
        to: URL(fileURLWithPath: target),
        size: 512
    )
    exit(ok ? 0 : 1)
} else if command == "list" {
    var bookmarkPath: String?
    var iconDir: String?
    var i = 2
    while i < args.count {
        if args[i] == "--bookmark", i + 1 < args.count {
            bookmarkPath = args[i + 1]
            i += 2
        } else if args[i] == "--icon-dir", i + 1 < args.count {
            iconDir = args[i + 1]
            i += 2
        } else {
            i += 1
        }
    }
    exit(listWithFolderAccess(iconDir: iconDir, bookmarkPath: bookmarkPath))
} else if command == "launch" {
    var primaryName = ""
    var altNames: [String] = []
    var delayMs = 450
    var i = 2
    while i < args.count {
        switch args[i] {
        case "--name" where i + 1 < args.count:
            primaryName = args[i + 1]
            i += 2
        case "--alt-name" where i + 1 < args.count:
            altNames.append(args[i + 1])
            i += 2
        case "--delay" where i + 1 < args.count:
            delayMs = Int(args[i + 1]) ?? 450
            i += 2
        default:
            i += 1
        }
    }
    guard !primaryName.isEmpty else {
        exit(emitLaunchResult(
            LaunchResult(ok: false, error: "MISSING_NAME", message: "Missing --name argument", method: nil),
            exitCode: 1
        ))
    }
    exit(launchViaSpotlight(primaryName: primaryName, altNames: altNames, delayMs: delayMs))
} else {
    fputs("Unknown command: \(command)\n", stderr)
    exit(1)
}
