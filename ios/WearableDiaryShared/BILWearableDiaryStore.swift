import Foundation

// Both targets store only bounded transport envelopes, never photos or owner IDs.
// Exclusion is applied before use and on every atomic replacement. A protection
// failure is a storage failure, not permission to acknowledge a lost operation.
final class BILWearableDiaryStore<State: Codable> {
  let url: URL
  private let manager = FileManager.default
  private let maximumBytes = 4 * 1024 * 1024

  init(directory: URL, name: String) throws {
    try manager.createDirectory(at: directory, withIntermediateDirectories: true,
                                attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
    var protectedDirectory = directory
    var values = URLResourceValues()
    values.isExcludedFromBackup = true
    try protectedDirectory.setResourceValues(values)
    try manager.setAttributes([.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication],
                              ofItemAtPath: directory.path)
    url = directory.appendingPathComponent(name, isDirectory: false)
    if manager.fileExists(atPath: url.path) { try protectFile() }
  }

  func load(or initial: @autoclosure () -> State) throws -> State {
    guard manager.fileExists(atPath: url.path) else { return initial() }
    let size = try manager.attributesOfItem(atPath: url.path)[.size] as? NSNumber
    guard let size, size.intValue <= maximumBytes else { throw BILWearableDiaryError.storage }
    return try JSONDecoder().decode(State.self, from: Data(contentsOf: url))
  }

  func save(_ value: State) throws {
    let data = try JSONEncoder().encode(value)
    guard data.count <= maximumBytes else { throw BILWearableDiaryError.storage }
    try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    try protectFile()
  }

  private func protectFile() throws {
    var file = url
    var values = URLResourceValues()
    values.isExcludedFromBackup = true
    try file.setResourceValues(values)
    try manager.setAttributes([.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication],
                              ofItemAtPath: file.path)
  }
}
