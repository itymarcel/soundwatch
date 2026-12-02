import AppKit
import SwiftUI

/// "What's new" overlay (data in `Changelog`): opens once after an update and from soundwatch ▸ What's New….
/// The releases of the last update are shown; earlier ones sit behind "Show earlier versions". Covers the canvas
/// like the intro; a click on the dimmed backdrop, Esc or ✕ closes it.
struct ChangelogOverlay: View {
    let dismiss: () -> Void
    /// Starts with the earlier versions open (debug snapshots).
    var startExpanded = false
    /// Overrides the recorded previous version (debug snapshots).
    var fromOverride: String? = nil

    @State private var expanded: Bool?
    @State private var headerH: CGFloat = 100
    @State private var listH: CGFloat = 300

    var body: some View {
        let parts = Changelog.split(from: fromOverride ?? Changelog.updatedFrom)
        let showEarlier = expanded ?? startExpanded
        GeometryReader { geo in
            ZStack {
                Color.black.opacity(0.55)
                    .contentShape(Rectangle())
                    .onTapGesture(perform: dismiss)
                    .ignoresSafeArea()

                VStack(alignment: .leading, spacing: 0) {
                    header.padding(20)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { headerH = $0 }
                    // as tall as the list, up to the window's height; scrolls beyond that
                    ScrollView {
                        list(parts, showEarlier)
                            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { listH = $0 }
                    }
                    .frame(height: max(60, min(listH, geo.size.height - 60 - headerH)))
                }
                .frame(width: min(560, geo.size.width - 32))
                .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Color(white: 0.105)))
                .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Color.white.opacity(0.08)))
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                .shadow(color: .black.opacity(0.5), radius: 30, y: 10)
                .environment(\.colorScheme, .dark)
                .frame(width: geo.size.width, height: geo.size.height)
            }
        }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 1) {
                Text("What's new in soundwatch").font(.system(size: 17, weight: .semibold)).foregroundStyle(.white)
                Text(subtitle)
                    .font(.system(size: 13)).foregroundStyle(Color(white: 0.62))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Button(action: dismiss) {
                Image(systemName: "xmark").font(.system(size: 13, weight: .bold)).foregroundStyle(.white)
                    .frame(width: 26, height: 26).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.cancelAction)
            .help("Close")
        }
    }

    /// "Updated to 1.50 on 1 Dec 2026 at 14:32" when this version came in by an update, else the version only.
    private var subtitle: String {
        let cur = Changelog.currentVersion
        guard let at = Changelog.updatedAt, Changelog.updatedFrom != nil else { return "You're on version \(cur)." }
        let from = Changelog.updatedFrom.flatMap { $0.isEmpty ? nil : " from \($0)" } ?? ""
        return "Updated to \(cur)\(from) on \(at.formatted(.dateTime.day().month(.abbreviated).year())) at \(at.formatted(date: .omitted, time: .shortened))."
    }

    private func list(_ parts: (new: [Changelog.Release], earlier: [Changelog.Release]), _ showEarlier: Bool) -> some View {
        VStack(alignment: .leading, spacing: 22) {
            ForEach(parts.new) { ReleaseGroup(release: $0) }
            if !parts.earlier.isEmpty {
                Button {
                    withAnimation(.easeOut(duration: 0.2)) { expanded = !showEarlier }
                } label: {
                    HStack(spacing: 6) {
                        Text(showEarlier ? "Hide earlier versions" : "Show earlier versions (\(parts.earlier.count))")
                        Image(systemName: "chevron.down").rotationEffect(.degrees(showEarlier ? 180 : 0))
                    }
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Color(white: 0.85))
                    .padding(.horizontal, 12).padding(.vertical, 7)
                    .background(Capsule().fill(Color.white.opacity(0.07)))
                    .overlay(Capsule().strokeBorder(Color.white.opacity(0.08)))
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .frame(maxWidth: .infinity)
                if showEarlier { ForEach(parts.earlier) { ReleaseGroup(release: $0) } }
            }
        }
        .padding(.horizontal, 20).padding(.bottom, 20)
    }
}

/// One release: version and date / time, then its items as cards.
private struct ReleaseGroup: View {
    let release: Changelog.Release

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("Version \(release.version)").font(.system(size: 12, weight: .semibold)).foregroundStyle(Color(white: 0.85))
                Spacer()
                if let date = Changelog.releaseDate(release) {
                    Text("\(date.formatted(.dateTime.day().month(.abbreviated).year())), \(date.formatted(date: .omitted, time: .shortened))")
                        .font(.system(size: 11).monospacedDigit()).foregroundStyle(Color(white: 0.5))
                }
            }
            .padding(.horizontal, 2)
            ForEach(release.items) { ItemCard(item: $0) }
        }
    }
}

private struct ItemCard: View {
    let item: Changelog.Item

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(item.title)
                .font(.system(size: 15, weight: .medium)).foregroundStyle(Color(white: 0.93))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16).padding(.vertical, 13)
            Rectangle().fill(Color.white.opacity(0.07)).frame(height: 1)
            VStack(alignment: .leading, spacing: 12) {
                Text(item.text)
                    .font(.system(size: 13)).foregroundStyle(Color(white: 0.6))
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 6) {
                    Tag(text: item.kind.label, color: item.kind.color)
                    if let area = item.area { Tag(text: area, color: nil) }
                }
            }
            .padding(16)
        }
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color(white: 0.135)))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.white.opacity(0.07)))
    }
}

private struct Tag: View {
    let text: String
    /// nil = neutral grey
    let color: Color?

    var body: some View {
        Text(text)
            .font(.system(size: 10, weight: .semibold)).kerning(0.4)
            .foregroundStyle(color ?? Color(white: 0.7))
            .padding(.horizontal, 6).padding(.vertical, 3)
            .background(RoundedRectangle(cornerRadius: 4).fill((color ?? .white).opacity(color == nil ? 0.08 : 0.16)))
    }
}

extension Changelog.Kind {
    var color: Color {
        switch self {
        case .new: Color(red: 0.36, green: 0.82, blue: 0.48)
        case .improved: Color(red: 0.42, green: 0.66, blue: 1.0)
        case .fixed: Color(red: 1.0, green: 0.68, blue: 0.3)
        case .removed: Color(red: 1.0, green: 0.45, blue: 0.45)
        }
    }
}
