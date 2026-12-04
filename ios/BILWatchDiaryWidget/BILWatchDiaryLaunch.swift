import Foundation

// Navigation only. No query values, owner scope or diary command is accepted.
enum BILWatchDiaryLaunch: Equatable {
  case diary, water

  init?(url: URL) {
    switch url.absoluteString {
    case "bilwatch://diary": self = .diary
    case "bilwatch://water": self = .water
    default: return nil
    }
  }

  var url: URL {
    URL(string: self == .diary ? "bilwatch://diary" : "bilwatch://water")!
  }

  var anchor: String {
    self == .diary ? "watch-diary-top" : "watch-water-actions"
  }
}
