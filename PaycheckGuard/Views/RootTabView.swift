import SwiftUI

struct RootTabView: View {
    @EnvironmentObject private var model: AppViewModel
    @State private var selection = 0

    var body: some View {
        TabView(selection: $selection) {
            SummaryView()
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
        .environment(\.locale, model.locale)
        .environment(\.layoutDirection, layoutDirection)
        .onOpenURL { url in
            _ = model.handleImportURL(url)
        }
        .alert(
            model.notice?.kind == AppViewModel.Notice.Kind.error
                ? model.t("common.error")
                : model.t("common.notice"),
            isPresented: Binding(
                get: { model.notice != nil },
                set: { isPresented in
                    if !isPresented {
                        model.notice = nil
                    }
                }
            ),
            presenting: model.notice
        ) { _ in
            Button(model.t("common.ok"), role: .cancel) {}
        } message: { notice in
            Text(notice.message)
        }
    }

    /// RTL-first: Hebrew and Arabic mirror the whole app, not just the text.
    private var layoutDirection: LayoutDirection {
        model.locale.language.characterDirection == .rightToLeft ? .rightToLeft : .leftToRight
    }
}
