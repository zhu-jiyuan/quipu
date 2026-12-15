import SwiftUI
import TodoCore

struct ContentView: View {
    @Bindable var model: AppModel
    let services: QuipuApp.Services
    @Environment(\.journal) private var journal

    @State private var sidebarWidth: CGFloat = 270
    @State private var detailWidth: CGFloat = 330
    @State private var suggestionsWidth: CGFloat = 300

    private var showingSuggestions: Bool {
        model.showSuggestions && model.selection == .myDay && !model.isSearching
    }

    var body: some View {
        HStack(spacing: 0) {
            if model.showSidebar {
                SidebarView(model: model)
                    .frame(width: sidebarWidth)
                PaneDivider(width: $sidebarWidth, range: 200...420, growsToRight: true, margin: journal.theme.paperMarginColor)
            }
            TaskPaneView(model: model)
                .frame(minWidth: 320, maxWidth: .infinity)
            if let task = model.detailTask {
                PaneDivider(width: $detailWidth, range: 280...480, growsToRight: false)
                DetailView(model: model, task: task)
                    .id(task.id)
                    .frame(width: detailWidth)
            } else if showingSuggestions {
                PaneDivider(width: $suggestionsWidth, range: 260...460, growsToRight: false)
                SuggestionsView(model: model)
                    .frame(width: suggestionsWidth)
            }
        }
        .ignoresSafeArea()
        .background(PaperBackground())
        .overlay(alignment: .bottom) { errorBanner }
        .overlay(alignment: .bottom) { toast }
        .sheet(isPresented: $model.showMemories, onDismiss: model.store.markMemoriesSeen) { MemoriesSheet(model: model).journal(journal) }
        .sheet(isPresented: showsUpdate) { model.updater.map { UpdateSheet(updater: $0).journal(journal) } }
        .onChange(of: model.store.state) {
            services.sync()
            model.documentChanged()
        }
        .onChange(of: model.store.settings.badge) { services.sync() }
        .onChange(of: model.currentDay) {
            services.sync()
            model.updater?.checkIfDue()
        }
        .onAppear {
            services.sync()
            model.updater?.checkIfDue()
            #if DEBUG
            SelfTest.runIfRequested(model: model, quickAdd: services.quickAdd)
            #endif
        }
    }

    private var showsUpdate: Binding<Bool> {
        Binding(get: { model.updater?.notice != nil }, set: { if !$0 { model.updater?.dismiss() } })
    }

    private var toast: some View {
        ZStack {
            if let toast = model.toast {
                ToastView(message: toast.message, undo: model.undoFromToast, dismiss: model.dismissToast)
                    .id(toast.id)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .padding(.bottom, 78)
        .animation(.snappy(duration: 0.3), value: model.toast?.id)
    }

    @ViewBuilder private var errorBanner: some View {
        if let error = model.store.lastError {
            HStack {
                Image(systemName: "exclamationmark.triangle.fill")
                Text(L("An error stopped that change from being saved: %@", error)).lineLimit(2)
                Button {
                    model.store.lastError = nil
                } label: {
                    Image(systemName: "xmark")
                }
                .buttonStyle(.plain)
            }
            .padding(10)
            .background(.red, in: RoundedRectangle(cornerRadius: 8))
            .foregroundStyle(.white)
            .padding()
        }
    }
}

private struct ToastView: View {
    let message: String
    let undo: () -> Void
    let dismiss: () -> Void
    @Environment(\.journal) private var journal

    var body: some View {
        HStack(spacing: 14) {
            Text(message).lineLimit(1)
            Button(L("Undo"), action: undo)
                .buttonStyle(PressableStyle())
                .fontWeight(.semibold)
                .foregroundStyle(journal.inkBlue)
                .testID("toast-undo")
            Button(action: dismiss) {
                Image(systemName: "xmark").font(.system(size: 10, weight: .bold))
            }
            .buttonStyle(PressableStyle())
            .foregroundStyle(journal.muted)
            .help(L("Close"))
        }
        .padding(.horizontal, 16)
        .frame(height: 38)
        .labelSticker(cornerRadius: 19)
        .testID("toast")
    }
}

private struct PaneDivider: View {
    @Binding var width: CGFloat
    let range: ClosedRange<CGFloat>
    let growsToRight: Bool
    var margin: RGB?
    @State private var startWidth: CGFloat?
    @Environment(\.journal) private var journal

    var body: some View {
        line
            .overlay {
                Color.clear
                    .frame(width: 8)
                    .contentShape(Rectangle())
                    .onHover { inside in
                        if inside { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() }
                    }
                    .gesture(
                        DragGesture(coordinateSpace: .global)
                            .onChanged { value in
                                let start = startWidth ?? width
                                startWidth = start
                                let delta = growsToRight ? value.translation.width : -value.translation.width
                                width = min(max(start + delta, range.lowerBound), range.upperBound)
                            }
                            .onEnded { _ in startWidth = nil }
                    )
            }
    }

    @ViewBuilder private var line: some View {
        if let margin {
            Rectangle().fill(Color(margin)).frame(width: 1.5)
        } else {
            Rectangle()
                .fill(.clear)
                .frame(width: 1)
                .overlay {
                    Path { path in
                        path.move(to: CGPoint(x: 0.5, y: 0))
                        path.addLine(to: CGPoint(x: 0.5, y: 4000))
                    }
                    .stroke(journal.muted.opacity(0.5), style: StrokeStyle(lineWidth: 1, dash: [2, 4]))
                }
                .clipped()
        }
    }
}
