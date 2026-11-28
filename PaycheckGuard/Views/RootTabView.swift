import SwiftUI

struct RootTabView: View {
    @EnvironmentObject private var model: AppViewModel
    @State private var selection = 0

    var body: some View {
        TabView(selection: $selection) {
            SummaryView(onOpenSettings: { selection = 3 })
                .tabItem { Label(model.t("tab.summary"), systemImage: "chart.pie.fill") }
                .tag(0)

            CheckInView()
                .tabItem { Label(model.t("tab.checkin"), systemImage: "plus.circle.fill") }
                .tag(1)

            BillsView()
                .tabItem { Label(model.t("tab.bills"), systemImage: "bolt.fill") }
                .tag(2)

            SettingsView()
                .tabItem { Label(model.t("tab.settings"), systemImage: "gearshape.fill") }
                .tag(3)
        }
        .tint(Theme.accent)
        .environment(\.locale, model.locale)
        .environment(\.layoutDirection, layoutDirection)
        .overlay(alignment: .top) {
            if let notice = model.notice, notice.kind == .info {
                NoticeBanner(notice: notice)
                    .padding(.top, 6)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .task(id: notice.id) {
                        try? await Task.sleep(for: .seconds(4))
                        guard model.notice?.id == notice.id else { return }
                        model.notice = nil
                        model.clearUndo()
                    }
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: model.notice?.id)
        .onOpenURL { url in
            _ = model.handleImportURL(url)
        }
        .alert(
            model.t("common.error"),
            isPresented: errorAlertBinding,
            presenting: model.notice
        ) { _ in
            Button(model.t("common.ok"), role: .cancel) {
                model.notice = nil
            }
        } message: { notice in
            Text(notice.message)
        }
    }

    /// Only errors stop the flow with an alert; confirmations float in as a
    /// banner so logging an expense stays fast.
    private var errorAlertBinding: Binding<Bool> {
        Binding(
            get: { model.notice?.kind == AppViewModel.Notice.Kind.error },
            set: { isPresented in
                if !isPresented {
                    model.notice = nil
                }
            }
        )
    }

    /// RTL-first: Hebrew and Arabic mirror the whole app, not just the text.
    private var layoutDirection: LayoutDirection {
        model.locale.language.characterDirection == .rightToLeft
            ? .rightToLeft
            : .leftToRight
    }
}
