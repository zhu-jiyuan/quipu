import SwiftUI

struct CloudSettings: View {
    let cloud: Cloud
    @Environment(\.journal) private var journal

    var body: some View {
        Section(L("Account")) {
            if let account = cloud.account {
                LabeledContent(L("Signed in with GitHub"), value: "@\(account.login)")
                    .testID("account-login", value: account.login)
                if let syncedAt = cloud.syncedAt {
                    LabeledContent(L("Last synced"), value: syncedAt.formatted(date: .omitted, time: .shortened))
                }
                Button(L("Sign Out")) { cloud.signOut() }
                    .testID("account-sign-out")
            } else if cloud.isSigningIn {
                HStack {
                    ProgressView().controlSize(.small)
                    Text(L("Waiting for GitHub in your browser…"))
                    Spacer()
                    Button(L("Cancel")) { cloud.cancelSignIn() }
                }
            } else {
                Button(L("Sign In with GitHub…")) { cloud.signIn() }
                    .testID("account-sign-in")
            }
            if let failure = cloud.failure {
                Text(failure).font(.caption).foregroundStyle(journal.alert)
                    .testID("account-failure", value: failure)
            }
            Text(L("Signed in, your lists, tasks, steps and kept receipts are stored on %@ and kept the same on every Mac you sign in on. Attachments and settings stay on this Mac. Signing in is by invitation.", cloud.server.host ?? ""))
                .font(.caption)
                .foregroundStyle(journal.muted)
        }
    }
}
