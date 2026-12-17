import AuthenticationServices

#if os(macOS)
    import AppKit
#else
    import UIKit
#endif

// SignInPage shows a sign-in page in xenon's own sheet, because an iPhone
// suspends an app in the back and Go in xenon must hear the browser come back.
@MainActor
final class SignInPage: NSObject, ASWebAuthenticationPresentationContextProviding {
    private var session: ASWebAuthenticationSession?

    // open shows url, and calls cancelled if the person closes the sheet first.
    func open(_ url: URL, cancelled: @escaping () -> Void) {
        close()
        // The browser comes back to Go on 127.0.0.1, never to this scheme, so only the
        // person or close ends the sheet.
        let opened = ASWebAuthenticationSession(url: url, callbackURLScheme: "xenon") { [weak self] _, _ in
            Task { @MainActor in
                guard let self, self.session != nil else { return }  // close ended it
                self.session = nil
                cancelled()
            }
        }
        opened.presentationContextProvider = self
        session = opened
        if !opened.start() {
            session = nil
            cancelled()
        }
    }

    func close() {
        let open = session
        session = nil
        open?.cancel()
    }

    nonisolated func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        MainActor.assumeIsolated {
            #if os(macOS)
                NSApp.keyWindow ?? NSApp.windows.first ?? ASPresentationAnchor()
            #else
                UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first ?? ASPresentationAnchor()
            #endif
        }
    }
}
