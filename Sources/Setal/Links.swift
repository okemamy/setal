import AppKit
import SetalCore

enum Links {
    /// Lien de don PayPal (par ex. "https://paypal.me/pseudo").
    /// Tant qu'il est vide, les boutons de don sont masqués.
    /// À garder identique à `.github/FUNDING.yml`.
    static let donateURLString = "https://paypal.me/sybirante"

    /// Masqué dans l'édition Mac App Store : Apple n'y accepte pas de lien de don.
    static var donate: URL? {
        donateURLString.isEmpty || Sandbox.isActive ? nil : URL(string: donateURLString)
    }

    static func openDonate() {
        if let donate { NSWorkspace.shared.open(donate) }
    }
}
