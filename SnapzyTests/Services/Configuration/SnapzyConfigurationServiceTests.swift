//
//  SnapzyConfigurationServiceTests.swift
//  SnapzyTests
//
//  Tests for configuration file materialization.
//

import XCTest
@testable import Snapzy

@MainActor
final class SnapzyConfigurationServiceTests: XCTestCase {
  func testConfigFileURLAppendsConfigTomlToSelectedDirectory() {
    let directory = URL(fileURLWithPath: "/Users/example/.config/snapzy", isDirectory: true)

    let url = SnapzyConfigurationService.shared.configFileURL(inDirectory: directory)

    XCTAssertEqual(url.path, "/Users/example/.config/snapzy/config.toml")
  }

  func testSuggestedConfigDirectoryMatchingUsesCanonicalPath() {
    let expectedDirectory = SnapzyConfigurationPaths.suggestedConfigDirectoryURL

    XCTAssertTrue(SnapzyConfigurationService.shared.isSuggestedConfigDirectory(expectedDirectory))
    XCTAssertFalse(
      SnapzyConfigurationService.shared.isSuggestedConfigDirectory(
        expectedDirectory.deletingLastPathComponent()
      )
    )
  }

  func testSuggestedConfigParentDirectoryMatchingUsesCanonicalPath() {
    let expectedParentDirectory = SnapzyConfigurationPaths.suggestedConfigDirectoryURL
      .deletingLastPathComponent()

    XCTAssertTrue(SnapzyConfigurationService.shared.isSuggestedConfigParentDirectory(expectedParentDirectory))
    XCTAssertFalse(
      SnapzyConfigurationService.shared.isSuggestedConfigParentDirectory(
        expectedParentDirectory.appendingPathComponent("snapzy")
      )
    )
  }

  func testSuggestedConfigRootDirectoryMatchingUsesCanonicalPath() {
    let expectedRootDirectory = SnapzyConfigurationPaths.userHomeDirectory

    XCTAssertTrue(SnapzyConfigurationService.shared.isSuggestedConfigRootDirectory(expectedRootDirectory))
    XCTAssertFalse(
      SnapzyConfigurationService.shared.isSuggestedConfigRootDirectory(
        expectedRootDirectory.appendingPathComponent(".config", isDirectory: true)
      )
    )
  }

  func testEnsureConfigExistsCreatesParentDirectoryAndFile() throws {
    let homeDirectory = temporaryHomeDirectory()
    defer { try? FileManager.default.removeItem(at: homeDirectory) }
    let url = SnapzyConfigurationPaths.suggestedConfigURL(homeDirectory: homeDirectory)
    let manager = QuickAccessManager.shared
    let originalTwoFingerSwipe = manager.twoFingerSwipeToDismissEnabled
    manager.twoFingerSwipeToDismissEnabled = true
    defer { manager.twoFingerSwipeToDismissEnabled = originalTwoFingerSwipe }

    let returnedURL = try SnapzyConfigurationService.shared.ensureConfigExists(at: url)

    XCTAssertEqual(returnedURL.path, url.path)
    XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))

    let source = try String(contentsOf: url, encoding: .utf8)
    let document = try SimpleTOMLParser.parse(source)
    XCTAssertEqual(document.value(at: "schema_version")?.intValue, 1)
    XCTAssertEqual(document.value(at: "quick_access", "two_finger_swipe_to_dismiss")?.boolValue, true)
  }

  func testExportIncludesQuickAccessTwoFingerSwipeSetting() throws {
    let manager = QuickAccessManager.shared
    let original = manager.twoFingerSwipeToDismissEnabled
    manager.twoFingerSwipeToDismissEnabled = false
    defer { manager.twoFingerSwipeToDismissEnabled = original }

    let source = SnapzyConfigurationExporter.exportTOML(defaults: UserDefaultsFactory.make())
    let document = try SimpleTOMLParser.parse(source)

    XCTAssertEqual(document.value(at: "quick_access", "two_finger_swipe_to_dismiss")?.boolValue, false)
  }

  func testDefaultDocumentUsesDescriptiveShareLinks() throws {
    let document = try SimpleTOMLParser.parse(SnapzyConfigurationDefaultDocument.toml())

    XCTAssertEqual(document.value(at: "cloud", "share_link_style")?.stringValue, "descriptive")
  }

  func testExportIncludesShareLinkStyleForObjectStorageOnly() throws {
    let defaults = UserDefaultsFactory.make()
    defaults.set(CloudProviderType.cloudflareR2.rawValue, forKey: PreferencesKeys.cloudProviderType)
    defaults.set(CloudShareLinkStyle.short.rawValue, forKey: PreferencesKeys.cloudShareLinkStyle)

    let objectStorage = try SimpleTOMLParser.parse(SnapzyConfigurationExporter.exportTOML(defaults: defaults))
    XCTAssertEqual(objectStorage.value(at: "cloud", "share_link_style")?.stringValue, "short")

    defaults.set(CloudProviderType.googleDrive.rawValue, forKey: PreferencesKeys.cloudProviderType)
    let googleDrive = try SimpleTOMLParser.parse(SnapzyConfigurationExporter.exportTOML(defaults: defaults))
    XCTAssertNil(googleDrive.value(at: "cloud", "share_link_style"))
  }

  func testExportForImgbbKeepsAPIKeyOut() throws {
    let defaults = UserDefaultsFactory.make()
    defaults.set(CloudProviderType.imgbb.rawValue, forKey: PreferencesKeys.cloudProviderType)
    defaults.set(CloudExpireTime.day3.rawValue, forKey: PreferencesKeys.cloudExpireTime)

    let source = SnapzyConfigurationExporter.exportTOML(defaults: defaults)
    let document = try SimpleTOMLParser.parse(source)

    XCTAssertEqual(document.value(at: "cloud", "provider")?.stringValue, "imgbb")
    XCTAssertEqual(document.value(at: "cloud", "expire_time")?.stringValue, "3d")
    XCTAssertNil(document.value(at: "cloud", "share_link_style"))
    XCTAssertNil(document.value(at: "cloud", "bucket"))
    XCTAssertFalse(source.lowercased().contains("api_key"))
  }

  func testDefaultDocumentIncludesQuickAccessSoundSetting() throws {
    let document = try SimpleTOMLParser.parse(SnapzyConfigurationDefaultDocument.toml())

    XCTAssertEqual(document.value(at: "quick_access", "play_sounds")?.boolValue, true)
    XCTAssertEqual(
      document.value(at: "quick_access", "pin_zoom_mode")?.stringValue,
      QuickAccessPinZoomMode.defaultMode.rawValue
    )
  }

  func testDefaultDocumentIncludesMagnifierSettings() throws {
    let document = try SimpleTOMLParser.parse(SnapzyConfigurationDefaultDocument.toml())

    XCTAssertEqual(document.value(at: "capture", "screenshot", "show_magnifier_by_default")?.boolValue, false)
    XCTAssertEqual(document.value(at: "capture", "screenshot", "show_magnifier_color_panel")?.boolValue, true)
    XCTAssertEqual(
      document.value(at: "capture", "screenshot", "magnifier_size")?.stringValue,
      MagnifierSizeOption.defaultValue.rawValue
    )
  }

  func testExportIncludesMagnifierSize() throws {
    let defaults = UserDefaultsFactory.make()
    XCTAssertEqual(
      try SimpleTOMLParser.parse(SnapzyConfigurationExporter.exportTOML(defaults: defaults))
        .value(at: "capture", "screenshot", "magnifier_size")?.stringValue,
      "medium"
    )

    defaults.set(MagnifierSizeOption.small.rawValue, forKey: PreferencesKeys.screenshotMagnifierSize)
    let document = try SimpleTOMLParser.parse(SnapzyConfigurationExporter.exportTOML(defaults: defaults))

    XCTAssertEqual(document.value(at: "capture", "screenshot", "magnifier_size")?.stringValue, "small")
  }

  func testExportIncludesQuickAccessSoundSetting() throws {
    let defaults = UserDefaultsFactory.make()
    defaults.set(false, forKey: PreferencesKeys.quickAccessPlaySounds)

    let source = SnapzyConfigurationExporter.exportTOML(defaults: defaults)
    let document = try SimpleTOMLParser.parse(source)

    XCTAssertEqual(document.value(at: "quick_access", "play_sounds")?.boolValue, false)
  }

  func testDefaultDocumentIncludesQuickAccessOpenInFinderSetting() throws {
    let document = try SimpleTOMLParser.parse(SnapzyConfigurationDefaultDocument.toml())

    XCTAssertEqual(document.value(at: "quick_access", "open_in_finder_after_save")?.boolValue, true)
  }

  func testExportIncludesQuickAccessOpenInFinderSetting() throws {
    let defaults = UserDefaultsFactory.make()
    defaults.set(false, forKey: PreferencesKeys.quickAccessOpenInFinderAfterSave)

    let source = SnapzyConfigurationExporter.exportTOML(defaults: defaults)
    let document = try SimpleTOMLParser.parse(source)

    XCTAssertEqual(document.value(at: "quick_access", "open_in_finder_after_save")?.boolValue, false)
  }

  func testEnsureConfigExistsDoesNotOverwriteExistingFile() throws {
    let homeDirectory = temporaryHomeDirectory()
    defer { try? FileManager.default.removeItem(at: homeDirectory) }
    let url = SnapzyConfigurationPaths.suggestedConfigURL(homeDirectory: homeDirectory)
    let existingSource = """
    schema_version = 1

    [general]
    language = "system"
    """

    try FileManager.default.createDirectory(
      at: url.deletingLastPathComponent(),
      withIntermediateDirectories: true
    )
    try existingSource.write(to: url, atomically: true, encoding: .utf8)

    try SnapzyConfigurationService.shared.ensureConfigExists(at: url)

    XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), existingSource)
  }

  func testImportBackupReplacingManagedConfigWritesSelectedTomlToManagedFile() throws {
    let directory = temporaryHomeDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let backupURL = directory.appendingPathComponent("backup.toml")
    let managedURL = directory
      .appendingPathComponent(".config", isDirectory: true)
      .appendingPathComponent("snapzy", isDirectory: true)
      .appendingPathComponent("config.toml")
    let source = "schema_version = 1\n"

    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    try source.write(to: backupURL, atomically: true, encoding: .utf8)

    let result = try SnapzyConfigurationService.shared.importBackupReplacingManagedConfig(
      from: backupURL,
      managedConfigURL: managedURL
    )

    XCTAssertFalse(result.hasErrors)
    XCTAssertEqual(try String(contentsOf: managedURL, encoding: .utf8), source)
  }

  func testImportBackupReplacingManagedConfigDoesNotOverwriteWhenInvalid() throws {
    let directory = temporaryHomeDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let backupURL = directory.appendingPathComponent("invalid.toml")
    let managedURL = directory
      .appendingPathComponent(".config", isDirectory: true)
      .appendingPathComponent("snapzy", isDirectory: true)
      .appendingPathComponent("config.toml")
    let existingSource = "schema_version = 1\n"
    let invalidSource = """
    schema_version = 99

    [capture.screenshot]
    format = "webp"
    """

    try FileManager.default.createDirectory(at: managedURL.deletingLastPathComponent(), withIntermediateDirectories: true)
    try existingSource.write(to: managedURL, atomically: true, encoding: .utf8)
    try invalidSource.write(to: backupURL, atomically: true, encoding: .utf8)

    let result = try SnapzyConfigurationService.shared.importBackupReplacingManagedConfig(
      from: backupURL,
      managedConfigURL: managedURL
    )

    XCTAssertTrue(result.hasErrors)
    XCTAssertEqual(try String(contentsOf: managedURL, encoding: .utf8), existingSource)
  }

  func testSyncDecisionAlreadyCurrentWhenSourcesMatch() {
    let defaults = UserDefaultsFactory.make()
    let source = "schema_version = 1\n"

    let decision = SnapzyConfigurationService.syncDecision(
      fileSource: source,
      currentSource: source,
      defaults: defaults
    )

    XCTAssertEqual(decision, .alreadyCurrent)
  }

  func testSyncDecisionAutoSyncsWhenFileMatchesLastAppliedSignature() {
    let defaults = UserDefaultsFactory.make()
    let fileSource = "schema_version = 1\n"
    let currentSource = "schema_version = 1\n\n[general]\nplay_sounds = false\n"
    SnapzyConfigurationAutoImporter.markCurrentFileApplied(fileSource, defaults: defaults)

    let decision = SnapzyConfigurationService.syncDecision(
      fileSource: fileSource,
      currentSource: currentSource,
      defaults: defaults
    )

    XCTAssertEqual(decision, .syncAutomatically)
  }

  func testSyncDecisionAsksBeforeReplacingExternallyChangedFile() {
    let defaults = UserDefaultsFactory.make()
    let fileSource = "schema_version = 1\n\n[general]\nplay_sounds = true\n"
    let currentSource = "schema_version = 1\n\n[general]\nplay_sounds = false\n"

    let decision = SnapzyConfigurationService.syncDecision(
      fileSource: fileSource,
      currentSource: currentSource,
      defaults: defaults
    )

    XCTAssertEqual(decision, .askBeforeReplacing)
  }

  func testPrepareManagedConfigForOpeningCreatesMissingFileFromCurrentSettings() throws {
    try withRestoredLastAppliedSignature {
      let directory = temporaryHomeDirectory()
      defer { try? FileManager.default.removeItem(at: directory) }
      let managedURL = directory.appendingPathComponent("config.toml")

      let result = try SnapzyConfigurationService.shared.prepareManagedConfigForOpening(at: managedURL)

      XCTAssertEqual(result.status, .synced)
      XCTAssertTrue(FileManager.default.fileExists(atPath: managedURL.path))
      let source = try String(contentsOf: managedURL, encoding: .utf8)
      XCTAssertTrue(SnapzyConfigurationAutoImporter.isCurrentFileApplied(source))
    }
  }

  func testPrepareManagedConfigForOpeningAutoSyncsStaleAppOwnedFile() throws {
    try withRestoredLastAppliedSignature {
      let directory = temporaryHomeDirectory()
      defer { try? FileManager.default.removeItem(at: directory) }
      let managedURL = directory.appendingPathComponent("config.toml")
      let staleSource = "schema_version = 1\n"

      try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
      try staleSource.write(to: managedURL, atomically: true, encoding: .utf8)
      SnapzyConfigurationAutoImporter.markCurrentFileApplied(staleSource)

      let result = try SnapzyConfigurationService.shared.prepareManagedConfigForOpening(at: managedURL)
      let syncedSource = try String(contentsOf: managedURL, encoding: .utf8)

      XCTAssertEqual(result.status, .synced)
      XCTAssertNotEqual(syncedSource, staleSource)
      XCTAssertTrue(SnapzyConfigurationAutoImporter.isCurrentFileApplied(syncedSource))
    }
  }

  func testPrepareManagedConfigForOpeningDoesNotOverwriteExternalChangesWithoutConfirmation() throws {
    try withRestoredLastAppliedSignature {
      let directory = temporaryHomeDirectory()
      defer { try? FileManager.default.removeItem(at: directory) }
      let managedURL = directory.appendingPathComponent("config.toml")
      let externalSource = "schema_version = 1\n\n[general]\nplay_sounds = false\n"

      try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
      try externalSource.write(to: managedURL, atomically: true, encoding: .utf8)

      let result = try SnapzyConfigurationService.shared.prepareManagedConfigForOpening(at: managedURL)

      XCTAssertEqual(result.status, .needsConfirmation)
      XCTAssertEqual(try String(contentsOf: managedURL, encoding: .utf8), externalSource)
    }
  }

  func testSyncManagedConfigToCurrentSettingsOverwritesAfterConfirmation() throws {
    try withRestoredLastAppliedSignature {
      let directory = temporaryHomeDirectory()
      defer { try? FileManager.default.removeItem(at: directory) }
      let managedURL = directory.appendingPathComponent("config.toml")
      let externalSource = "schema_version = 1\n\n[general]\nplay_sounds = false\n"

      try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
      try externalSource.write(to: managedURL, atomically: true, encoding: .utf8)

      try SnapzyConfigurationService.shared.syncManagedConfigToCurrentSettings(at: managedURL)
      let syncedSource = try String(contentsOf: managedURL, encoding: .utf8)

      XCTAssertNotEqual(syncedSource, externalSource)
      XCTAssertTrue(SnapzyConfigurationAutoImporter.isCurrentFileApplied(syncedSource))
    }
  }

  func testSyncManagedConfigToCurrentSettingsIfUnchangedOverwritesApprovedFile() throws {
    try withRestoredLastAppliedSignature {
      let directory = temporaryHomeDirectory()
      defer { try? FileManager.default.removeItem(at: directory) }
      let managedURL = directory.appendingPathComponent("config.toml")
      let externalSource = "schema_version = 1\n\n[general]\nplay_sounds = false\n"

      try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
      try externalSource.write(to: managedURL, atomically: true, encoding: .utf8)

      let result = try SnapzyConfigurationService.shared.prepareManagedConfigForOpening(at: managedURL)
      try SnapzyConfigurationService.shared.syncManagedConfigToCurrentSettingsIfUnchanged(
        at: managedURL,
        expectedFileSignature: result.observedFileSignature
      )

      let syncedSource = try String(contentsOf: managedURL, encoding: .utf8)
      XCTAssertNotEqual(syncedSource, externalSource)
      XCTAssertTrue(SnapzyConfigurationAutoImporter.isCurrentFileApplied(syncedSource))
    }
  }

  func testSyncManagedConfigToCurrentSettingsIfUnchangedDoesNotOverwriteChangedFile() throws {
    try withRestoredLastAppliedSignature {
      let directory = temporaryHomeDirectory()
      defer { try? FileManager.default.removeItem(at: directory) }
      let managedURL = directory.appendingPathComponent("config.toml")
      let approvedSource = "schema_version = 1\n\n[general]\nplay_sounds = false\n"
      let changedSource = "schema_version = 1\n\n[general]\nplay_sounds = true\n"

      try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
      try approvedSource.write(to: managedURL, atomically: true, encoding: .utf8)

      let result = try SnapzyConfigurationService.shared.prepareManagedConfigForOpening(at: managedURL)
      try changedSource.write(to: managedURL, atomically: true, encoding: .utf8)

      XCTAssertThrowsError(
        try SnapzyConfigurationService.shared.syncManagedConfigToCurrentSettingsIfUnchanged(
          at: managedURL,
          expectedFileSignature: result.observedFileSignature
        )
      ) { error in
        XCTAssertTrue(error is SnapzyConfigurationSyncError)
      }
      XCTAssertEqual(try String(contentsOf: managedURL, encoding: .utf8), changedSource)
    }
  }

  func testExportIncludesNewConfigurationFields() throws {
    let defaults = UserDefaultsFactory.make()
    defaults.set(false, forKey: PreferencesKeys.showMenuBarIcon)
    defaults.set(true, forKey: PreferencesKeys.screenshotFreezeArea)
    defaults.set(false, forKey: PreferencesKeys.screenshotShowSelectionAreaOverlay)
    defaults.set(true, forKey: PreferencesKeys.screenshotReverseMagnifierZoomDirection)
    defaults.set(true, forKey: PreferencesKeys.screenshotShowMagnifierByDefault)
    defaults.set(false, forKey: PreferencesKeys.captureIncludeWindowShadow)
    defaults.set(0.65, forKey: PreferencesKeys.videoEditorZoomTransitionDuration)
    defaults.set(false, forKey: PreferencesKeys.annotateCombineSaveAsEdit)
    defaults.set(AnnotationToolType.arrow.rawValue, forKey: PreferencesKeys.annotateDefaultTool)
    defaults.set(true, forKey: PreferencesKeys.annotateRememberLastTool)

    let manager = QuickAccessManager.shared
    let originalHide = manager.hideCardWhenWindowOpen
    let originalStyle = manager.animationStyle
    let originalLeftAction = QuickAccessSwipeActionStore.shared.swipeLeftAction
    let originalRightAction = QuickAccessSwipeActionStore.shared.swipeRightAction
    let originalTrackpadMode = QuickAccessTrackpadSwipeModeStore.shared.mode
    let pinZoomModeStore = QuickAccessPinZoomModeStore.shared
    let originalPinZoomMode = pinZoomModeStore.mode

    manager.hideCardWhenWindowOpen = false
    manager.animationStyle = .scale
    QuickAccessSwipeActionStore.shared.setAction(.left, action: .pinToScreen)
    QuickAccessSwipeActionStore.shared.setAction(.right, action: nil)
    QuickAccessTrackpadSwipeModeStore.shared.setMode(.natural)
    pinZoomModeStore.setMode(.windowFollowsImage)

    defer {
      manager.hideCardWhenWindowOpen = originalHide
      manager.animationStyle = originalStyle
      QuickAccessSwipeActionStore.shared.setAction(.left, action: originalLeftAction)
      QuickAccessSwipeActionStore.shared.setAction(.right, action: originalRightAction)
      QuickAccessTrackpadSwipeModeStore.shared.setMode(originalTrackpadMode)
      pinZoomModeStore.setMode(originalPinZoomMode)
    }

    let source = SnapzyConfigurationExporter.exportTOML(defaults: defaults)
    let document = try SimpleTOMLParser.parse(source)

    XCTAssertEqual(document.value(at: "general", "show_menu_bar_icon")?.boolValue, false)
    XCTAssertEqual(document.value(at: "capture", "screenshot", "freeze_area")?.boolValue, true)
    XCTAssertEqual(document.value(at: "capture", "screenshot", "show_selection_area_overlay")?.boolValue, false)
    XCTAssertEqual(document.value(at: "capture", "screenshot", "reverse_magnifier_zoom_direction")?.boolValue, true)
    XCTAssertEqual(document.value(at: "capture", "screenshot", "show_magnifier_by_default")?.boolValue, true)
    XCTAssertEqual(document.value(at: "capture", "screenshot", "include_window_shadow")?.boolValue, false)
    XCTAssertEqual(document.value(at: "recording", "video_editor_zoom_transition_duration")?.doubleValue, 0.65)
    XCTAssertEqual(document.value(at: "annotate", "combine_save_as_edit")?.boolValue, false)
    XCTAssertEqual(document.value(at: "annotate", "default_tool")?.stringValue, "arrow")
    XCTAssertEqual(document.value(at: "annotate", "remember_last_tool")?.boolValue, true)
    XCTAssertEqual(document.value(at: "quick_access", "trackpad_swipe_mode")?.stringValue, "natural")
    XCTAssertEqual(
      document.value(at: "quick_access", "pin_zoom_mode")?.stringValue,
      QuickAccessPinZoomMode.windowFollowsImage.rawValue
    )
    XCTAssertEqual(document.value(at: "quick_access", "swipe_left_action")?.stringValue, "pinToScreen")
    XCTAssertEqual(document.value(at: "quick_access", "swipe_right_action")?.stringValue, "none")
    XCTAssertEqual(document.value(at: "quick_access", "hide_card_when_window_open")?.boolValue, false)
    XCTAssertEqual(document.value(at: "quick_access", "animation_style")?.stringValue, "scale")
  }

  func testSyncManagedConfigPreservesRelativeSymlinkAndReturnsLogicalURL() throws {
    try withRestoredLastAppliedSignature {
      let root = temporaryHomeDirectory()
      defer { try? FileManager.default.removeItem(at: root) }

      let targetURL = root
        .appendingPathComponent("dotfiles/snapzy/.config/snapzy", isDirectory: true)
        .appendingPathComponent("config.toml")
      let symlinkDir = root.appendingPathComponent("home/.config/snapzy", isDirectory: true)
      let symlinkURL = symlinkDir.appendingPathComponent("config.toml")
      let staleSource = "schema_version = 1\n"

      try FileManager.default.createDirectory(at: targetURL.deletingLastPathComponent(), withIntermediateDirectories: true)
      try FileManager.default.createDirectory(at: symlinkDir, withIntermediateDirectories: true)
      try staleSource.write(to: targetURL, atomically: true, encoding: .utf8)
      try FileManager.default.createSymbolicLink(
        atPath: symlinkURL.path,
        withDestinationPath: "../../../dotfiles/snapzy/.config/snapzy/config.toml"
      )
      SnapzyConfigurationAutoImporter.markCurrentFileApplied(staleSource)

      let result = try SnapzyConfigurationService.shared.syncManagedConfigIfSafe(at: symlinkURL)

      XCTAssertEqual(result.status, .synced)
      XCTAssertEqual(result.fileURL.path, symlinkURL.path)
      XCTAssertTrue(isSymbolicLink(at: symlinkURL))
      XCTAssertEqual(
        try FileManager.default.destinationOfSymbolicLink(atPath: symlinkURL.path),
        "../../../dotfiles/snapzy/.config/snapzy/config.toml"
      )
      let updatedTarget = try String(contentsOf: targetURL, encoding: .utf8)
      XCTAssertNotEqual(updatedTarget, staleSource)
      XCTAssertEqual(try String(contentsOf: symlinkURL, encoding: .utf8), updatedTarget)
    }
  }

  func testAllWriteEntrypointsPreserveSymlinkAndReturnLogicalURL() throws {
    try withRestoredLastAppliedSignature {
      let root = temporaryHomeDirectory()
      defer { try? FileManager.default.removeItem(at: root) }

      let targetURL = root.appendingPathComponent("dotfiles/config.toml")
      let symlinkURL = root.appendingPathComponent("home/.config/snapzy/config.toml")
      let backupURL = root.appendingPathComponent("backup.toml")
      let initialSource = "schema_version = 1\n\n[general]\nplay_sounds = false\n"

      try FileManager.default.createDirectory(at: targetURL.deletingLastPathComponent(), withIntermediateDirectories: true)
      try FileManager.default.createDirectory(at: symlinkURL.deletingLastPathComponent(), withIntermediateDirectories: true)
      try initialSource.write(to: targetURL, atomically: true, encoding: .utf8)
      try "schema_version = 1\n".write(to: backupURL, atomically: true, encoding: .utf8)
      try FileManager.default.createSymbolicLink(at: symlinkURL, withDestinationURL: targetURL)

      // 1. Confirmed sync
      let preview = try SnapzyConfigurationService.shared.prepareManagedConfigForOpening(at: symlinkURL)
      XCTAssertEqual(preview.status, .needsConfirmation)
      let confirmedURL = try SnapzyConfigurationService.shared.syncManagedConfigToCurrentSettingsIfUnchanged(
        at: symlinkURL,
        expectedFileSignature: preview.observedFileSignature
      )
      XCTAssertEqual(confirmedURL.path, symlinkURL.path)
      XCTAssertTrue(isSymbolicLink(at: symlinkURL))

      // 2. replaceManagedConfig
      let replacedURL = try SnapzyConfigurationService.shared.replaceManagedConfig(
        with: initialSource,
        at: symlinkURL
      )
      XCTAssertEqual(replacedURL.path, symlinkURL.path)
      XCTAssertTrue(isSymbolicLink(at: symlinkURL))
      XCTAssertEqual(try String(contentsOf: targetURL, encoding: .utf8), initialSource)

      // 3. export(to:)
      try SnapzyConfigurationService.shared.export(to: symlinkURL)
      XCTAssertTrue(isSymbolicLink(at: symlinkURL))
      XCTAssertNotEqual(try String(contentsOf: targetURL, encoding: .utf8), initialSource)

      // 4. importBackupReplacingManagedConfig
      let importResult = try SnapzyConfigurationService.shared.importBackupReplacingManagedConfig(
        from: backupURL,
        managedConfigURL: symlinkURL
      )
      XCTAssertFalse(importResult.hasErrors)
      XCTAssertTrue(isSymbolicLink(at: symlinkURL))
      XCTAssertEqual(try String(contentsOf: targetURL, encoding: .utf8), "schema_version = 1\n")
    }
  }

  func testFileWriterPreservesMultiHopChainAndPosixPermissions() throws {
    let root = temporaryHomeDirectory()
    defer { try? FileManager.default.removeItem(at: root) }

    let targetURL = root.appendingPathComponent("real/config.toml")
    let hop2URL = root.appendingPathComponent("hop2/config.toml")
    let hop1URL = root.appendingPathComponent("hop1/config.toml")

    try FileManager.default.createDirectory(at: targetURL.deletingLastPathComponent(), withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: hop2URL.deletingLastPathComponent(), withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: hop1URL.deletingLastPathComponent(), withIntermediateDirectories: true)
    try "schema_version = 1\n".write(to: targetURL, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: targetURL.path)
    try FileManager.default.createSymbolicLink(at: hop2URL, withDestinationURL: targetURL)
    try FileManager.default.createSymbolicLink(at: hop1URL, withDestinationURL: hop2URL)

    let updated = "schema_version = 1\n\n[general]\nplay_sounds = false\n"
    try SnapzyConfigurationFileWriter.write(updated, to: hop1URL)

    XCTAssertTrue(isSymbolicLink(at: hop1URL))
    XCTAssertTrue(isSymbolicLink(at: hop2URL))
    XCTAssertEqual(try String(contentsOf: targetURL, encoding: .utf8), updated)
    let permissions = try FileManager.default.attributesOfItem(atPath: targetURL.path)[.posixPermissions] as? Int
    XCTAssertEqual(permissions, 0o600)
  }

  func testEnsureConfigExistsMaterializesDanglingSymlinkTargetWithoutClobberingLink() throws {
    let root = temporaryHomeDirectory()
    defer { try? FileManager.default.removeItem(at: root) }

    let targetDir = root.appendingPathComponent("dotfiles", isDirectory: true)
    let targetURL = targetDir.appendingPathComponent("config.toml")
    let symlinkDir = root.appendingPathComponent("home/.config/snapzy", isDirectory: true)
    let symlinkURL = symlinkDir.appendingPathComponent("config.toml")

    try FileManager.default.createDirectory(at: targetDir, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: symlinkDir, withIntermediateDirectories: true)
    try FileManager.default.createSymbolicLink(at: symlinkURL, withDestinationURL: targetURL)

    let returnedURL = try SnapzyConfigurationService.shared.ensureConfigExists(at: symlinkURL)

    XCTAssertEqual(returnedURL.path, symlinkURL.path)
    XCTAssertTrue(isSymbolicLink(at: symlinkURL))
    XCTAssertTrue(FileManager.default.fileExists(atPath: targetURL.path))
  }

  func testFileWriterRejectsDanglingSymlinkWithMissingParentWithoutClobberingLink() throws {
    let root = temporaryHomeDirectory()
    defer { try? FileManager.default.removeItem(at: root) }

    let missingDir = root.appendingPathComponent("unmounted/dotfiles", isDirectory: true)
    let targetURL = missingDir.appendingPathComponent("config.toml")
    let symlinkDir = root.appendingPathComponent("home/.config/snapzy", isDirectory: true)
    let symlinkURL = symlinkDir.appendingPathComponent("config.toml")

    try FileManager.default.createDirectory(at: symlinkDir, withIntermediateDirectories: true)
    try FileManager.default.createSymbolicLink(at: symlinkURL, withDestinationURL: targetURL)

    XCTAssertThrowsError(try SnapzyConfigurationFileWriter.write("schema_version = 1\n", to: symlinkURL))
    XCTAssertTrue(isSymbolicLink(at: symlinkURL))
    XCTAssertFalse(FileManager.default.fileExists(atPath: missingDir.path))
  }

  func testFileWriterRejectsSymlinkLoopAndDirectoryTargetWithoutClobberingLink() throws {
    let root = temporaryHomeDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)

    let loopA = root.appendingPathComponent("loop-a.toml")
    let loopB = root.appendingPathComponent("loop-b.toml")
    try FileManager.default.createSymbolicLink(at: loopA, withDestinationURL: loopB)
    try FileManager.default.createSymbolicLink(at: loopB, withDestinationURL: loopA)

    XCTAssertThrowsError(try SnapzyConfigurationFileWriter.write("schema_version = 1\n", to: loopA)) { error in
      XCTAssertEqual((error as? POSIXError)?.code, .ELOOP)
    }
    XCTAssertTrue(isSymbolicLink(at: loopA))

    let dirTarget = root.appendingPathComponent("real-dir", isDirectory: true)
    let dirSymlink = root.appendingPathComponent("dir-link.toml")
    try FileManager.default.createDirectory(at: dirTarget, withIntermediateDirectories: true)
    try FileManager.default.createSymbolicLink(at: dirSymlink, withDestinationURL: dirTarget)

    XCTAssertThrowsError(try SnapzyConfigurationFileWriter.write("schema_version = 1\n", to: dirSymlink)) { error in
      XCTAssertEqual((error as? POSIXError)?.code, .EISDIR)
    }
    XCTAssertTrue(isSymbolicLink(at: dirSymlink))
  }

  func testFileWriterPreservesSymlinkWhenTargetDirectoryIsReadOnly() throws {
    let root = temporaryHomeDirectory()
    defer {
      try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: root.appendingPathComponent("store").path)
      try? FileManager.default.removeItem(at: root)
    }

    let storeDir = root.appendingPathComponent("store", isDirectory: true)
    let targetURL = storeDir.appendingPathComponent("config.toml")
    let symlinkDir = root.appendingPathComponent("home/.config/snapzy", isDirectory: true)
    let symlinkURL = symlinkDir.appendingPathComponent("config.toml")
    let originalSource = "schema_version = 1\n"

    try FileManager.default.createDirectory(at: storeDir, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: symlinkDir, withIntermediateDirectories: true)
    try originalSource.write(to: targetURL, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o444], ofItemAtPath: targetURL.path)
    try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: storeDir.path)
    try FileManager.default.createSymbolicLink(at: symlinkURL, withDestinationURL: targetURL)

    XCTAssertThrowsError(try SnapzyConfigurationFileWriter.write("schema_version = 1\n\n[general]\nplay_sounds = false\n", to: symlinkURL))
    XCTAssertTrue(isSymbolicLink(at: symlinkURL))
    XCTAssertEqual(try String(contentsOf: targetURL, encoding: .utf8), originalSource)
  }

  private func isSymbolicLink(at url: URL) -> Bool {
    guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path) else {
      return false
    }
    return (attributes[.type] as? FileAttributeType) == .typeSymbolicLink
  }

  private func temporaryHomeDirectory() -> URL {
    FileManager.default.temporaryDirectory
      .appendingPathComponent("snapzy-config-service-\(UUID().uuidString)", isDirectory: true)
  }

  private func withRestoredLastAppliedSignature(_ body: () throws -> Void) rethrows {
    let defaults = UserDefaults.standard
    let key = PreferencesKeys.configurationLastAppliedSignature
    let previousValue = defaults.object(forKey: key)
    defer {
      if let previousValue {
        defaults.set(previousValue, forKey: key)
      } else {
        defaults.removeObject(forKey: key)
      }
    }
    try body()
  }
}
