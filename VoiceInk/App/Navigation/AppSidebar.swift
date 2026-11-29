import SwiftUI

struct AppSidebar: View {
    @Binding var selectedView: ViewType

    var body: some View {
        ZStack(alignment: .trailing) {
            sidebarBackground
            sidebarDivider
            sidebarContent
        }
        .frame(width: 220)
        .frame(maxHeight: .infinity)
        .onAppear {
            ViewType.assertSidebarItemsCoverAllCases()
        }
    }

    private var sidebarContent: some View {
        VStack(spacing: 0) {
            sidebarSection(ViewType.primaryItems)
                .padding(.top, 10)

            Spacer(minLength: 16)

            TerminalRule(color: AppTheme.Sidebar.rule, accent: AppTheme.Sidebar.selectedFill)
                .padding(.horizontal, 20)
                .padding(.bottom, 10)

            sidebarSection(ViewType.secondaryItems)
                .padding(.bottom, 14)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var sidebarBackground: some View {
        AppTheme.Sidebar.background
            .ignoresSafeArea(.container, edges: .top)
    }

    private var sidebarDivider: some View {
        Rectangle()
            .fill(AppTheme.Sidebar.rule)
            .frame(width: 1)
            .ignoresSafeArea(.container, edges: .top)
    }

    private func sidebarSection(_ items: [ViewType]) -> some View {
        VStack(spacing: 3) {
            ForEach(items) { viewType in
                SidebarItemButton(
                    viewType: viewType,
                    isSelected: selectedView == viewType
                ) {
                    selectedView = viewType
                }
            }
        }
        .padding(.horizontal, 10)
    }
}

private extension ViewType {
    var title: LocalizedStringKey {
        switch self {
        case .transcribeAudio:
            return "Transcribe"
        case .history:
            return "History"
        default:
            return LocalizedStringKey(rawValue)
        }
    }

    static let primaryItems: [ViewType] = [
        .dashboard,
        .modes,
        .transcribeAudio,
        .history,
        .dictionary,
        .models,
        .audio,
    ]

    static let secondaryItems: [ViewType] = [
        .settings,
        .license,
    ]

    static func assertSidebarItemsCoverAllCases() {
        #if DEBUG
            let sidebarItems = primaryItems + secondaryItems
            assert(Set(sidebarItems) == Set(allCases) && sidebarItems.count == allCases.count)
        #endif
    }

    var icon: String {
        switch self {
        case .dashboard: return "gauge.medium"
        case .transcribeAudio: return "waveform.path"
        case .history: return "doc.text"
        case .models: return "cpu"
        case .modes: return "square.on.square"
        case .audio: return "mic"
        case .dictionary: return "text.book.closed"
        case .settings: return "gearshape"
        case .license: return "checkmark.seal"
        }
    }
}

private struct SidebarItemButton: View {
    let viewType: ViewType
    let isSelected: Bool
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: viewType.icon)
                    .font(.system(size: 13, weight: .medium))
                    .frame(width: 20)

                Text(viewType.title)
                    .font(.system(size: 13.5, weight: isSelected ? .semibold : .medium))
                    .lineLimit(1)

                Spacer(minLength: 0)

                if isSelected {
                    Rectangle()
                        .fill(AppTheme.Sidebar.selectedText)
                        .frame(width: 5, height: 5)
                        .rotationEffect(.degrees(45))
                }
            }
            .foregroundStyle(foreground)
            .padding(.leading, 12)
            .padding(.trailing, 14)
            .frame(height: 34)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Capsule(style: .continuous).fill(rowBackgroundColor))
            .contentShape(Capsule(style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help(viewType.title)
        .accessibilityLabel(viewType.title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .animation(.easeInOut(duration: 0.12), value: isSelected)
    }

    private var foreground: Color {
        if isSelected { return AppTheme.Sidebar.selectedText }
        return isHovered ? AppTheme.Sidebar.text : AppTheme.Sidebar.textMuted
    }

    private var rowBackgroundColor: Color {
        if isSelected { return AppTheme.Sidebar.selectedFill }
        return isHovered ? AppTheme.Sidebar.text.opacity(0.08) : .clear
    }
}
