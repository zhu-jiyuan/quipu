import SwiftUI
import TodoCore
import UniformTypeIdentifiers

struct ContentView: View {
    @Bindable var model: AppModel
    let services: QuipuApp.Services
    @Environment(\.journal) private var journal
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var width = CGFloat.infinity

    private var panes: PaneLayout { model.panes }

    var body: some View {
        let right = model.rightPane
        let sidebar = model.sidebarDocked && panes.sidebarFits(width, beside: right)
        let slide = reduceMotion ? nil : PaneLayout.animation
        HStack(spacing: 0) {
            if sidebar {
                Group {
                    SidebarView(model: model)
                        .frame(width: panes.sidebarWidth)
                    PaneDivider(
                        width: $model.panes.sidebarWidth, range: range(200...420, beside: panes.span(right) + 1.5),
                        growsToRight: true, margin: journal.theme.paperMarginColor
                    )
                }
                .transition(.move(edge: .leading))
            }
            TaskPaneView(model: model)
                .frame(minWidth: PaneLayout.listWidth, maxWidth: .infinity)
            Group {
                if let task = model.detailTask {
                    PaneDivider(width: $model.panes.detailWidth, range: range(280...480, beside: besideRight(sidebar)), growsToRight: false)
                    DetailView(model: model, task: task)
                        .id(task.id)
                        .frame(width: panes.detailWidth)
                } else if model.showsSuggestions {
                    PaneDivider(width: $model.panes.suggestionsWidth, range: range(260...460, beside: besideRight(sidebar)), growsToRight: false)
                    SuggestionsView(model: model)
                        .frame(width: panes.suggestionsWidth)
                }
            }
            .transition(.move(edge: .trailing))
        }
        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
        .clipped()
        .overlay(alignment: .topLeading) { if !sidebar { drawer } }
        .overlay(alignment: .topLeading) { if !sidebar { foldButton } }
        .animation(slide, value: sidebar)
        .animation(slide, value: right)
        .animation(slide, value: panes.drawerOpen)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .onChange(of: width) { old, new in model.contentResized(from: old, to: new) }
        .onChange(of: right) { old, new in model.rightPaneChanged(from: old, to: new) }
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

    private func besideRight(_ sidebar: Bool) -> CGFloat {
        (sidebar ? panes.sidebarSpan : 0) + 1
    }

    private func range(_ allowed: ClosedRange<CGFloat>, beside others: CGFloat) -> ClosedRange<CGFloat> {
        allowed.lowerBound...max(allowed.lowerBound, min(allowed.upperBound, width - PaneLayout.listWidth - others))
    }

    private var drawer: some View {
        ZStack(alignment: .leading) {
            if panes.drawerOpen {
                Button { model.panes.drawerOpen = false } label: {
                    journal.ink.opacity(0.12)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L("Hide sidebar"))
                .transition(.opacity)
                .testID("sidebar-scrim")
                SidebarView(model: model) { model.panes.drawerOpen = false }
                    .frame(width: min(panes.sidebarWidth, width - 40))
                    .frame(maxHeight: .infinity)
                    .background(PaperBackground())
                    .overlay(alignment: .trailing) { PaneLine(margin: journal.theme.paperMarginColor) }
                    .shadow(color: .black.opacity(0.24), radius: 14, x: 10)
                    .onExitCommand { model.panes.drawerOpen = false }
                    .transition(.move(edge: .leading))
                    .testID("sidebar-drawer")
            }
        }
    }

    private var foldButton: some View {
        Button(action: model.toggleSidebar) {
            IconSticker(symbol: "sidebar.left", color: .sage, size: 22, tilt: -6)
                .frame(width: 28, height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .help(L("Show sidebar (⌃⌘S)"))
        .accessibilityLabel(L("Show sidebar"))
        .onDrop(of: [.plainText], delegate: DrawerSpring(model: model))
        .testID("sidebar-fold")
        .padding(.leading, 74)
        .transition(.asymmetric(
            insertion: .scale(scale: 0.5).combined(with: .opacity).animation(.spring(response: 0.32, dampingFraction: 0.62)),
            removal: .opacity
        ))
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

    var body: some View {
        PaneLine(margin: margin)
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
                                width = min(max(start + delta, range.lowerBound), range.upperBound).rounded(.down)
                            }
                            .onEnded { _ in startWidth = nil }
                    )
            }
    }
}

private struct PaneLine: View {
    let margin: RGB?
    @Environment(\.journal) private var journal

    var body: some View {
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
