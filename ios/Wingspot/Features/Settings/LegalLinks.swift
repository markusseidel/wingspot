import SwiftUI

/// Where the legal pages and the contact address live. The pages are published on wingspot.site.
enum LegalLinks {
    /// Set to `true` once the pages and the mailbox below are online. Until then the links stay out of the app,
    /// so nobody opens an empty page.
    static let pagesAreLive = false
    static let privacy = URL(string: "https://wingspot.site/privacy")!
    static let terms = URL(string: "https://wingspot.site/terms")!
    static let imprint = URL(string: "https://wingspot.site/imprint")!
    static let contactAddress = "support@wingspot.site"
    static var contact: URL { URL(string: "mailto:\(contactAddress)")! }

    /// The imprint (§ 5 DDG), shown in the app itself. It needs an address that can receive mail, for example a c/o or an imprint
    /// service, and a second quick way to reach the owner (#442). The imprint stays out of the app while the address is empty, so
    /// nobody sees an unfinished one. The Android app has the same values in `LegalLinks`.
    static let operatorName = "Markus Seidel"
    static let postalAddress = ""
    static let secondContact = ""
    static var imprintIsReady: Bool { !postalAddress.isEmpty }
}

/// Privacy policy, terms, imprint and contact, for Settings and the sign-in screen.
struct LegalLinksSection: View {
    var compact = false

    var body: some View {
        if LegalLinks.pagesAreLive || LegalLinks.imprintIsReady { links }
    }

    private var links: some View {
        Section {
            if LegalLinks.pagesAreLive {
                Link("Privacy policy", destination: LegalLinks.privacy)
                Link("Terms of use", destination: LegalLinks.terms)
            }
            if LegalLinks.imprintIsReady { NavigationLink("Imprint") { ImprintView() } }
            if LegalLinks.pagesAreLive, !compact {
                Link(destination: LegalLinks.contact) {
                    LabeledContent("Contact") { Text(verbatim: LegalLinks.contactAddress) }
                }
            }
        } header: {
            if !compact { Text("About") }
        } footer: {
            if compact, LegalLinks.pagesAreLive { Text("By signing in you accept the terms of use and the privacy policy.") }
        }
    }
}

/// The imprint: who runs the app and how to reach them (§ 5 DDG). The same text is on the website's imprint page.
struct ImprintView: View {
    var body: some View {
        List {
            Section {
                Text("Information under § 5 DDG (German Digital Services Act).")
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: LegalLinks.operatorName)
                    Text(verbatim: LegalLinks.postalAddress)
                }
            }
            Section("Contact") {
                Link(destination: LegalLinks.contact) { Text(verbatim: LegalLinks.contactAddress) }
                if !LegalLinks.secondContact.isEmpty { Text(verbatim: LegalLinks.secondContact) }
            }
        }
        .readableList()
        .navigationTitle("Imprint")
        .navigationBarTitleDisplayMode(.inline)
    }
}
