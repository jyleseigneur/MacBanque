import Foundation

/// Web pages and contact of the project, opened in the browser or the mail app.
enum ProjectLinks {
    static let repository = URL(string: "https://github.com/jyleseigneur/MacBanque")!
    static let githubSponsors = URL(string: "https://github.com/sponsors/jyleseigneur")!
    static let buyMeACoffee = URL(string: "https://buymeacoffee.com/jyleseigneur")!
    static let contactEmail = "macbanque@leseigneur.eu"
    static let contact = URL(string: "mailto:\(contactEmail)?subject=MacBanque")!
}
