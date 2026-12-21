import Foundation

/// Only these two canonical URLs navigate. Routes never carry drink data or perform writes.
nonisolated enum WidgetRoute: String, CaseIterable {
    case today
    case addDrink = "add-drink"

    var url: URL { URL(string: "watered://widget/\(rawValue)")! }

    init?(url: URL) {
        guard let route = Self.allCases.first(where: { $0.url.absoluteString == url.absoluteString }) else {
            return nil
        }
        self = route
    }
}
