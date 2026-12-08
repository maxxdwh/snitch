import SwiftUI

// NOTE: SwiftUI's `@State` is a macro in recent SDKs, and the macro plugin only ships with
// Xcode. To keep Snitch buildable with just the Command Line Tools, local view state lives
// in tiny ObservableObjects held with `@StateObject` (which is not a macro).
final class Flag: ObservableObject {
    @Published var on = false
}

/// Layout and fills modelled on System Settings' grouped lists. Everything uses semantic
/// colors, so it follows the system light/dark setting on top of the popover's material.
/// Per the HIG, Liquid Glass is kept to controls (the refresh button), not the content rows.
enum Style {
    static let groupShape = RoundedRectangle(cornerRadius: 12, style: .continuous)
    static let groupFill = Color.primary.opacity(0.045)
    static let rowPadding: CGFloat = 10
    static let iconSize: CGFloat = 26
    static let iconSpacing: CGFloat = 10
    /// Separators start under the text, not under the icon, like Settings.
    static let separatorInset: CGFloat = rowPadding + iconSize + iconSpacing
}

extension View {
    /// Glass button on macOS 26+, a bordered circle before that.
    @ViewBuilder func glassButtonChrome() -> some View {
        if #available(macOS 26, *) {
            self.buttonStyle(.glass).buttonBorderShape(.circle)
        } else {
            self.buttonStyle(.plain)
                .background(Color.primary.opacity(0.06), in: Circle())
                .overlay(Circle().strokeBorder(Color.primary.opacity(0.1)))
        }
    }
}

struct PopoverView: View {
    @ObservedObject var store: Store

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            if let message = store.message {
                Text(message).font(.system(size: 12)).foregroundStyle(.secondary)
                    .lineLimit(2).padding(.top, 8).padding(.horizontal, 4)
            }
            content.padding(.top, 12)
        }
        .padding(12)
        .frame(width: 375, alignment: .leading)
    }

    private var header: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 1) {
                Text("🐀 Snitch").font(.system(size: 15, weight: .semibold))
                Text("\(store.items.count) active \(store.items.count == 1 ? "command" : "commands")")
                    .font(.system(size: 12)).foregroundStyle(.secondary)
            }
            Spacer()
            RefreshButton(spinning: store.scanning) { store.refresh() }
        }
        .padding(.horizontal, 4)
    }

    @ViewBuilder private var content: some View {
        if !store.hasScanned {
            ProgressView().controlSize(.small).frame(maxWidth: .infinity, minHeight: 60)
        } else if store.items.isEmpty {
            Text("Nothing is running on localhost.")
                .font(.system(size: 13)).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity).padding(16)
                .background(Style.groupFill, in: Style.groupShape)
        } else {
            let projects = store.items.filter(\.isProject)
            let others = store.items.filter { !$0.isProject }
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if !projects.isEmpty {
                        GroupSection(title: "Your sites", note: "Click one to open it in your browser.", items: projects, store: store, collapsible: false)
                    }
                    if !others.isEmpty {
                        GroupSection(title: "Background helpers", note: "Used by apps like Claude Code. Closing one may quit that app.", items: others, store: store, collapsible: true)
                    }
                }
            }
            .frame(maxHeight: 520)
            .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// A titled, rounded group of rows with inset separators (System Settings style).
struct GroupSection: View {
    let title: String
    let note: String
    let items: [ServerItem]
    let store: Store
    let collapsible: Bool
    /// Collapsible groups start closed; the choice sticks while Snitch is running.
    @StateObject private var expanded = Flag()

    private var isOpen: Bool { !collapsible || expanded.on }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if collapsible {
                Button {
                    withAnimation(.snappy(duration: 0.2)) { expanded.on.toggle() }
                } label: { header.contentShape(Rectangle()) }
                .buttonStyle(.plain)
                .accessibilityLabel("\(title), \(items.count) items")
                .accessibilityValue(isOpen ? "Expanded" : "Collapsed")
            } else {
                header
            }
            if isOpen { rows.transition(.opacity) }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 4) {
                Text(title).font(.system(size: 12, weight: .semibold))
                if collapsible {
                    Text("\(items.count)").font(.system(size: 12)).monospacedDigit()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .bold))
                        .rotationEffect(.degrees(isOpen ? 90 : 0))
                }
                Spacer()
            }
            .foregroundStyle(.secondary)
            if isOpen { Text(note).font(.system(size: 11)).foregroundStyle(.tertiary) }
        }
        .padding(.leading, 4)
    }

    private var rows: some View {
        VStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                if index > 0 { Divider().padding(.leading, Style.separatorInset).padding(.trailing, Style.rowPadding) }
                RowView(item: item, store: store)
            }
        }
        .background(Style.groupFill, in: Style.groupShape)
        .clipShape(Style.groupShape)
    }
}

struct RefreshButton: View {
    let spinning: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "arrow.clockwise")
                .font(.system(size: 12, weight: .medium))
                .rotationEffect(.degrees(spinning ? 360 : 0))
                .animation(spinning ? .linear(duration: 0.85).repeatForever(autoreverses: false) : .default, value: spinning)
                .frame(width: 22, height: 22)
                .contentShape(Circle())
        }
        .glassButtonChrome()
        .help("Refresh")
        .accessibilityLabel("Refresh")
    }
}

struct RowView: View {
    let item: ServerItem
    let store: Store
    @StateObject private var hover = Flag()

    /// Like the original: any listening port opens, web ports first.
    private var openPort: Int? { item.webPorts.first ?? item.ports.first }
    private var stopping: Bool { store.stopping.contains(item.pid) }

    var body: some View {
        HStack(alignment: .center, spacing: Style.iconSpacing) {
            icon

            VStack(alignment: .leading, spacing: 2) {
                Text(item.folder ?? item.title)
                    .font(.system(size: 13))
                    .lineLimit(1).truncationMode(.middle)
                Text(subtitle).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                if let hint = item.hint {
                    Text(hint).font(.system(size: 11)).foregroundStyle(.secondary)
                        .lineLimit(3).fixedSize(horizontal: false, vertical: true)
                }
                if item.exposed {
                    Label("Visible to your Wi-Fi network", systemImage: "wifi")
                        .font(.system(size: 11)).foregroundStyle(.orange)
                        .help("Other devices on this network can reach this server. Fine for apps, worth a look for dev servers.")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            // Trailing value, like the detail text on a Settings row.
            Text(Format.bytes(item.memory))
                .font(.system(size: 12)).foregroundStyle(.secondary).monospacedDigit()

            if !item.isSystem { killButton }
        }
        .padding(.horizontal, Style.rowPadding).padding(.vertical, 8)
        .background(hover.on && openPort != nil ? Color.primary.opacity(0.05) : .clear)
        .contentShape(Rectangle())
        .onHover { inside in
            hover.on = inside
            if openPort != nil { (inside ? NSCursor.pointingHand : NSCursor.arrow).set() }
        }
        .onTapGesture { if let p = openPort { store.open(item, port: p) } }
        .help(tooltip)
        .opacity(stopping ? 0.5 : 1)
        .contextMenu { contextMenu }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(openPort != nil ? .isButton : [])
    }

    /// A white glyph on a rounded colored tile, like Settings' row icons.
    private var icon: some View {
        let (symbol, tint): (String, Color) = item.kind == .database ? ("cylinder.split.1x2", .green)
            : item.isProject ? ("globe", .blue)
            : ("gearshape.fill", .gray)
        return Image(systemName: symbol)
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(.white)
            .frame(width: Style.iconSize, height: Style.iconSize)
            .background(tint.gradient, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .shadow(color: .black.opacity(0.12), radius: 0.5, y: 0.5)
            .accessibilityHidden(true)
    }

    private var killButton: some View {
        Button { store.stop(item) } label: {
            Group {
                if stopping { ProgressView().controlSize(.mini) }
                else { Image(systemName: "xmark.circle.fill").font(.system(size: 15)) }
            }
            .foregroundStyle(.tertiary)
            .frame(width: 20, height: 20)
            .contentShape(Circle())
        }
        .buttonStyle(.borderless)
        .disabled(stopping)
        .help("Kill PID \(item.pid)")
        .accessibilityLabel("Kill \(item.folder ?? item.title)")
    }

    /// "Astro • Port 3000 • PID 4821" (port before PID so truncation hides the PID first)
    private var subtitle: String {
        var bits: [String] = []
        if item.folder != nil, let f = item.framework { bits.append(f) }
        if !item.ports.isEmpty { bits.append("Port \(item.ports.map(String.init).joined(separator: ", "))") }
        bits.append("PID \(item.pid)")
        if item.isForgotten { bits.append("running \(Format.uptime(item.uptime)) — forgotten?") }
        return bits.joined(separator: " • ")
    }

    private var tooltip: String {
        var lines: [String] = []
        if let cwd = item.cwd { lines.append(cwd) }
        lines.append(item.isForgotten ? "Running \(Format.uptime(item.uptime))" : "Up \(Format.uptime(item.uptime))")
        if let p = openPort { lines.append("Click to open http://localhost:\(p)") }
        return lines.joined(separator: "\n")
    }

    @ViewBuilder private var contextMenu: some View {
        if let p = openPort {
            Button("Open in Browser") { store.open(item, port: p) }
            Button("Copy URL") { store.copyURL(p) }
        }
        if item.cwd != nil, item.isProject {
            Divider()
            Button("Show Folder in Finder") { store.reveal(item) }
            ForEach(store.installedEditors, id: \.name) { e in
                Button("Open in \(e.name)") { store.openInEditor(item, app: e.url) }
            }
        }
        if !item.isSystem {
            Divider()
            Button("Kill", role: .destructive) { store.stop(item) }
        }
    }
}
