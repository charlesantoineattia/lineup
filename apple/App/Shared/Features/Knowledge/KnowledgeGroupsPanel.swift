import HubCore
import HubDesign
import SwiftUI

/// "Groupes" with its two readings (DESIGN §7.12.10): "Par sujet", the kb groups; "Par source",
/// one section per source with the groups its fiches fall in. The choice is remembered per device.
/// Sections of a `List` or a `Form`: the trailing pane, the Mac inspector, the iPhone filters.
struct KnowledgeGroupsPanel: View {
    let graph: KnowledgeGraph
    /// "304 fiches · 12 groupes" under the last section.
    var showsSummary = false
    var onPick: (() -> Void)?

    @Environment(KnowledgeStore.self) private var store

    var body: some View {
        @Bindable var store = store
        let bySource = store.groupsMode == .bySource && !graph.groups.isEmpty
        let sources = bySource ? graph.sourceGroups(store.filter) : []
        Section {
            if !graph.groups.isEmpty {
                Picker(KnowledgeCopy.key("knowledge.groups.mode"), selection: $store.groupsMode) {
                    ForEach(KBGroupsMode.allCases, id: \.self) { Text(KnowledgeCopy.groupsModeWord($0)).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }
            if !bySource {
                KnowledgeGroupsList(graph: graph, onPick: onPick)
            } else if sources.isEmpty {
                Text(KnowledgeCopy.key("knowledge.state.no_match"))
                    .font(.hub.footnote)
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text(KnowledgeCopy.key("knowledge.filter.groups"))
                .hubSectionHeaderStyle()
        } footer: {
            if showsSummary, sources.isEmpty { summary }
        }
        ForEach(sources) { source in
            KnowledgeSourceSection(
                graph: graph, source: source, showsSummary: showsSummary && source.id == sources.last?.id, onPick: onPick)
        }
    }

    private var summary: some View {
        Text(KnowledgeCopy.summary(notes: graph.count, groups: graph.groups.count))
            .font(.hub.meta)
            .foregroundStyle(.secondary)
    }
}

/// One source of "Par source": the source itself, which keeps only it on the map, then its
/// groups, each showing that group through this source. A long source shows three groups and
/// "Tout voir".
private struct KnowledgeSourceSection: View {
    let graph: KnowledgeGraph
    let source: KBSourceGroups
    let showsSummary: Bool
    var onPick: (() -> Void)?

    @Environment(KnowledgeStore.self) private var store
    @State private var showsAll = false

    private static let preview = 3

    var body: some View {
        let isLong = source.subGroups.count > Self.preview + 1
        let shown = isLong && !showsAll ? Array(source.subGroups.prefix(Self.preview)) : source.subGroups
        Section {
            sourceRow
            ForEach(shown) { subGroupRow($0) }
            if isLong {
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) { showsAll.toggle() }
                } label: {
                    Text(showsAll ? KnowledgeCopy.key("knowledge.groups.show_less") : KnowledgeCopy.string("knowledge.groups.show_all \(source.subGroups.count)"))
                        .font(.hub.rowContext)
                        .padding(.leading, indent)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .foregroundStyle(Color.hub.tint)
                .accessibilityLabel(showsAll ? KnowledgeCopy.key("knowledge.groups.show_less") : KnowledgeCopy.string("knowledge.groups.show_all.a11y \(source.subGroups.count)"))
            }
        } footer: {
            if showsSummary {
                Text(KnowledgeCopy.summary(notes: graph.count, groups: graph.groups.count))
                    .font(.hub.meta)
                    .foregroundStyle(.secondary)
            }
        }
    }

    /// The groups sit under the source's name, past its symbol.
    @ScaledMetric(relativeTo: .body) private var indent: CGFloat = 28

    private var isOn: Bool { store.filter.folders == [source.source] }

    private var sourceRow: some View {
        Button {
            store.focusSource(source)
            onPick?()
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: Spacing.m) {
                Image(systemName: isOn ? "checkmark.circle.fill" : KnowledgeSymbols.root(source.source.root))
                    .foregroundStyle(isOn ? AnyShapeStyle(Color.hub.tint) : AnyShapeStyle(.secondary))
                    .accessibilityHidden(true)
                Text(KnowledgeCopy.folderWord(source.source))
                    .font(.hub.rowTitleUnread)
                    .foregroundStyle(.primary)
                Spacer(minLength: Spacing.s)
                Text(source.count, format: .number)
                    .font(.hub.number(.subheadline))
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, Spacing.xs)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(KnowledgeCopy.sourceAccessibility(source.source, count: source.count, groups: source.subGroups.filter { $0.group != nil }.count))
        .accessibilityHint(KnowledgeCopy.key(isOn ? "knowledge.groups.source.hint.selected" : "knowledge.groups.source.hint"))
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private func subGroupRow(_ subGroup: KBSourceGroups.SubGroup) -> some View {
        let label = subGroup.group?.cluster.label ?? KnowledgeCopy.key("knowledge.section.ungrouped")
        return Button {
            store.focusSubGroup(subGroup, in: source)
            onPick?()
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: Spacing.m) {
                Text(label)
                    .font(.hub.rowContext)
                    .foregroundStyle(subGroup.group == nil ? HierarchicalShapeStyle.secondary : .primary)
                Spacer(minLength: Spacing.s)
                Text(subGroup.count, format: .number)
                    .font(.hub.number(.footnote))
                    .foregroundStyle(.secondary)
            }
            .padding(.leading, indent)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(KnowledgeCopy.groupAccessibility(label, count: subGroup.count))
        .accessibilityHint(KnowledgeCopy.key("knowledge.groups.subgroup.hint"))
    }
}
