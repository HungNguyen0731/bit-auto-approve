import AppKit
import SwiftUI

// MARK: - Page structure

/// Scrolling page body with one readable width and one set of margins.
struct PageBody<Content: View>: View {
    var maxWidth: CGFloat = 1320
    var spacing: CGFloat = Space.xl
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: spacing) { content }
                .frame(maxWidth: maxWidth, alignment: .leading)
                .padding(.horizontal, Space.xl).padding(.top, Space.l).padding(.bottom, Space.xl)
                .frame(maxWidth: .infinity)
        }
    }
}

/// Unboxed heading, its explanation below it, then the content. `inset` puts the
/// content on a surface, for things people edit or inspect.
struct SectionGroup<Content: View, Trailing: View>: View {
    let title: String
    var detail: String?
    var inset = false
    @ViewBuilder let content: Content
    @ViewBuilder let trailing: Trailing

    init(_ title: String, detail: String? = nil, inset: Bool = false,
         @ViewBuilder content: () -> Content, @ViewBuilder trailing: () -> Trailing) {
        self.title = title
        self.detail = detail
        self.inset = inset
        self.content = content()
        self.trailing = trailing()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: Space.m) {
                VStack(alignment: .leading, spacing: Space.xxs) {
                    Text(title).font(GPType.section).accessibilityAddTraits(.isHeader)
                    if let detail {
                        Text(detail).font(GPType.meta).foregroundStyle(AppPalette.inkMuted).fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: Space.s)
                trailing.controlSize(.small)
            }
            .frame(minHeight: 28)
            if inset {
                VStack(alignment: .leading, spacing: 0) { content }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .insetSurface()
            } else {
                VStack(alignment: .leading, spacing: 0) { content }.frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

extension SectionGroup where Trailing == EmptyView {
    init(_ title: String, detail: String? = nil, inset: Bool = false, @ViewBuilder content: () -> Content) {
        self.init(title, detail: detail, inset: inset, content: content, trailing: { EmptyView() })
    }
}

/// Filters on the left, search and pickers on the right; two lines when narrow.
struct FilterBar<Filters: View, Tools: View>: View {
    @ViewBuilder let filters: Filters
    @ViewBuilder let tools: Tools

    var body: some View {
        FitLine {
            HStack(spacing: Space.s) { filters }
            HStack(spacing: Space.s) { tools }
        }
        .padding(.horizontal, Space.xl)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Subject of the inspector with its status and actions.
struct InspectorHeader<Status: View, Actions: View>: View {
    let title: String
    @ViewBuilder let status: Status
    @ViewBuilder let actions: Actions

    var body: some View {
        FitLine(minLeading: 220) {
            VStack(alignment: .leading, spacing: 6) {
                Text(title).font(GPType.inspector).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                HStack(spacing: Space.m) { status }
            }
            HStack(spacing: Space.s) { actions }
        }
    }
}

struct Hairline: View {
    var body: some View { Rectangle().fill(AppPalette.hairline).frame(height: 1).accessibilityHidden(true) }
}

struct RowDivider: View {
    var inset: CGFloat = 40
    var body: some View { Hairline().padding(.leading, inset) }
}
