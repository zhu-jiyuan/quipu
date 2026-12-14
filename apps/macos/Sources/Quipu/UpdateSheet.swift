import SwiftUI
import TodoCore

struct UpdateSheet: View {
    let updater: Updater
    @State private var notesHeight: CGFloat = 0
    @Environment(\.journal) private var journal
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            switch updater.notice {
            case .checking?:
                HStack(spacing: 12) {
                    ProgressView().controlSize(.small)
                    Text(L("Checking for updates…")).font(journal.title(18))
                }
                buttons { Button(L("Cancel"), action: updater.dismiss).keyboardShortcut(.cancelAction) }
            case .upToDate?:
                header("checkmark", .sage, L("You’re up to date"))
                Text(L("Quipu %@ is the latest version.", updater.version.description))
                    .foregroundStyle(journal.muted)
                    .testID("update-latest")
                buttons {
                    Button(L("OK"), action: updater.dismiss)
                        .buttonStyle(.borderedProminent)
                        .tint(journal.inkBlue)
                        .keyboardShortcut(.defaultAction)
                }
            case .available(let release)?:
                available(release)
            case .downloading(let release, let fraction)?:
                header("arrow.down", .blue, L("Updating to Quipu %@", release.version.description))
                Capsule()
                    .fill(journal.muted.opacity(0.2))
                    .overlay(alignment: .leading) {
                        GeometryReader { Capsule().fill(journal.inkBlue).frame(width: $0.size.width * fraction) }
                    }
                    .frame(height: 6)
                    .animation(.easeOut(duration: 0.2), value: fraction)
                    .testID("update-progress")
                Text(fraction < 1 ? L("Downloading… %d%%", Int(fraction * 100)) : L("Checking and installing…"))
                    .font(journal.small)
                    .foregroundStyle(journal.muted)
                buttons { Button(L("Cancel"), action: updater.dismiss).keyboardShortcut(.cancelAction) }
            case .failed(let message, let release)?:
                header("exclamationmark", .coral, release == nil ? L("Couldn’t check for updates") : L("Couldn’t update"))
                Text(message)
                    .foregroundStyle(journal.alert)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .testID("update-failure", value: message)
                buttons {
                    if let release { pageButton(release) }
                    Button(L("Close"), action: updater.dismiss).keyboardShortcut(.cancelAction)
                }
            case nil:
                EmptyView()
            }
        }
        .padding(24)
        .frame(width: 460, alignment: .leading)
        .background(PaperBackground())
    }

    @ViewBuilder private func available(_ release: Release) -> some View {
        let versions = L("Version %@ is out; you have %@.", release.version.description, updater.version.description)
        header("arrow.down", .blue, L("A new Quipu is out"))
        Text(versions).foregroundStyle(journal.muted).testID("update-versions", value: versions)
        if !release.notes.isEmpty {
            ScrollView {
                Text((try? AttributedString(markdown: release.notes, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
                    ?? AttributedString(release.notes))
                    .font(journal.small)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { notesHeight = $0 }
            }
            .frame(height: min(notesHeight, 240))
            .labelSticker(cornerRadius: 12)
            .testID("update-notes")
        }
        let installable = updater.canInstall(release)
        if !installable {
            Text(L("Quipu can’t replace itself where it is. Move it to Applications, or download the new version from its release page."))
                .font(journal.small)
                .foregroundStyle(journal.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        buttons {
            Button(L("Not Now"), action: updater.dismiss).keyboardShortcut(.cancelAction).testID("update-later")
            if installable {
                Button(L("Update and Relaunch")) { updater.install(release) }
                    .buttonStyle(.borderedProminent)
                    .tint(journal.inkBlue)
                    .keyboardShortcut(.defaultAction)
                    .testID("update-install")
            } else {
                pageButton(release)
            }
        }
    }

    private func header(_ symbol: String, _ color: Sticker.Color, _ title: String) -> some View {
        HStack(spacing: 12) {
            IconSticker(symbol: symbol, color: color, size: 34)
            Text(title).font(journal.title(20))
        }
    }

    private func pageButton(_ release: Release) -> some View {
        Button(L("Open the Release Page")) { openURL(release.page) }
            .buttonStyle(.borderedProminent)
            .tint(journal.inkBlue)
            .testID("update-page")
    }

    private func buttons(@ViewBuilder _ content: () -> some View) -> some View {
        HStack(spacing: 16) {
            Spacer()
            content()
        }
        .buttonStyle(.plain)
        .padding(.top, 4)
    }
}
