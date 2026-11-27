import Foundation

// Subscription accounts, such as ChatGPT, which answer with a plan rather than an API key.
extension Device {
    // A subscription account, such as ChatGPT, signed in or not.
    struct Account: Decodable {
        let provider: String
        let name: String
        let email: String?
        let problem: Word?
    }

    func account(_ provider: String) -> Account? {
        accounts.first { $0.provider == provider }
    }

    @MainActor
    func loadAccounts() async {
        if let xenon, let read: [Account] = try? await xenon.callInBackground("accounts", [:]) {
            accounts = read
        }
    }

    // Signs in to a subscription account in the browser, then thinks with the first of its models.
    @MainActor
    func useAccount(_ provider: String) async throws {
        guard let xenon else { return }
        let account: Account = try await xenon.callInBackground("account.signIn", ["provider": provider])
        if let problem = account.problem {
            throw NSError(domain: "xenon", code: 1, userInfo: [NSLocalizedDescriptionKey: problem.said])
        }
        knownModels = [] // the account's models join the list once it's signed in
        guard let first = await models().first(where: { $0.id == provider })?.models.first else {
            throw NSError(domain: "xenon", code: 1, userInfo: [NSLocalizedDescriptionKey: Words.Account.signInFailed(account.name)])
        }
        try await use(provider: provider, model: first.id, key: "")
    }

    // Signed out here even when the provider can't be reached, as the account event then says.
    @MainActor
    func signOut(of provider: String) async {
        try? await xenon?.runInBackground("account.signOut", ["provider": provider])
    }

    // The sign-in under way fails, as when the person closes its page.
    @MainActor
    func cancelSignIn() async {
        try? await xenon?.runInBackground("account.cancel", [:])
    }
}
