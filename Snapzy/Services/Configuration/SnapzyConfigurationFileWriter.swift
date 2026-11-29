//
//  SnapzyConfigurationFileWriter.swift
//  Snapzy
//
//  Atomic TOML configuration writes that preserve file symlinks.
//

import Darwin
import Foundation

nonisolated enum SnapzyConfigurationFileWriter {
  private static let maxSymlinkHops = 32

  struct ResolvedTarget: Sendable {
    let targetURL: URL
    let wasSymlink: Bool
  }

  /// Writes `content` atomically to `url`.
  ///
  /// When `url` is a symbolic link, resolves the link chain explicitly and writes
  /// atomically to the final target path so the symlink entry itself is preserved.
  static func write(
    _ content: String,
    to url: URL,
    fileManager: FileManager = .default
  ) throws {
    let resolved = try resolveWriteTarget(for: url, fileManager: fileManager)
    let targetURL = resolved.targetURL
    let parentDirectory = targetURL.deletingLastPathComponent()

    if resolved.wasSymlink {
      // Avoid creating missing directory trees outside the symlink's parent.
      var isDirectory: ObjCBool = false
      guard fileManager.fileExists(atPath: parentDirectory.path, isDirectory: &isDirectory),
            isDirectory.boolValue
      else {
        throw POSIXError(.ENOENT)
      }
    } else {
      try fileManager.createDirectory(at: parentDirectory, withIntermediateDirectories: true)
    }

    var targetIsDirectory: ObjCBool = false
    if fileManager.fileExists(atPath: targetURL.path, isDirectory: &targetIsDirectory),
       targetIsDirectory.boolValue
    {
      throw POSIXError(.EISDIR)
    }

    let existingPermissions = (try? fileManager.attributesOfItem(atPath: targetURL.path)[.posixPermissions]) as? NSNumber

    try content.write(to: targetURL, atomically: true, encoding: .utf8)

    if let existingPermissions {
      try? fileManager.setAttributes([.posixPermissions: existingPermissions], ofItemAtPath: targetURL.path)
    }
  }

  static func resolveWriteTarget(
    for url: URL,
    fileManager: FileManager = .default
  ) throws -> ResolvedTarget {
    var currentURL = url
    var wasSymlink = false

    for hop in 0...maxSymlinkHops {
      var st = stat()
      let result = lstat(currentURL.path, &st)
      if result != 0 {
        let code = errno
        if code == ENOENT {
          return ResolvedTarget(targetURL: currentURL, wasSymlink: wasSymlink)
        }
        throw POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO)
      }

      guard (st.st_mode & S_IFMT) == S_IFLNK else {
        return ResolvedTarget(targetURL: currentURL, wasSymlink: wasSymlink)
      }

      if hop == maxSymlinkHops {
        throw POSIXError(.ELOOP)
      }

      wasSymlink = true
      let destination = try fileManager.destinationOfSymbolicLink(atPath: currentURL.path)
      if destination.hasPrefix("/") {
        currentURL = URL(fileURLWithPath: destination).standardizedFileURL
      } else {
        let baseDirectory = currentURL.deletingLastPathComponent().resolvingSymlinksInPath()
        currentURL = URL(fileURLWithPath: destination, relativeTo: baseDirectory).standardizedFileURL
      }
    }

    throw POSIXError(.ELOOP)
  }
}
