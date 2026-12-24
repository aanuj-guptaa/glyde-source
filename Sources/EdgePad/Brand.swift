import Foundation

/// The app's public name and where it lives online. Set in build.sh (APP_NAME, SITE_URL),
/// which writes them into Info.plist, so renaming the app is a one-line change there.
enum Brand {
    static let name = info("CFBundleDisplayName") ?? "Glyde"
    static let website = info("BrandWebsite").flatMap(URL.init(string:))
    static let version = info("CFBundleShortVersionString") ?? "–"

    private static func info(_ key: String) -> String? {
        guard let value = Bundle.main.object(forInfoDictionaryKey: key) as? String, !value.isEmpty else { return nil }
        return value
    }
}
