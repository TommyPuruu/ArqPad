#if os(macOS)
import Foundation
import SwiftData

extension Workspace {
    /// Unisce i doppioni che la sincronizzazione o un ripristino possono creare:
    /// stessi oggetti (stesso id) o la stessa chat del tutor creata su due dispositivi.
    /// Tiene la copia modificata per ultima e ci sposta quello che c'era solo nelle altre.
    @discardableResult
    func mergeDuplicates() -> Int {
        var removed = 0

        // Pagine: prima i figli e i blocchi passano alla copia tenuta, poi i doppioni spariscono.
        let pages = (try? context.fetch(FetchDescriptor<Page>())) ?? []
        for group in Dictionary(grouping: pages, by: \.id).values where group.count > 1 {
            let sorted = group.sorted { $0.updatedAt > $1.updatedAt }
            let keep = sorted[0]
            for extra in sorted.dropFirst() {
                let keptChildren = Set((keep.children ?? []).map(\.id))
                for child in extra.children ?? [] where !keptChildren.contains(child.id) { child.parent = keep }
                let keptBlocks = Set((keep.blocks ?? []).map(\.id))
                for block in extra.blocks ?? [] where !keptBlocks.contains(block.id) { block.page = keep }
                context.delete(extra)
                removed += 1
            }
        }

        // Blocchi con lo stesso id nella stessa pagina.
        let blocks = (try? context.fetch(FetchDescriptor<Block>())) ?? []
        for group in Dictionary(grouping: blocks, by: \.id).values where group.count > 1 {
            for extra in group.sorted(by: { $0.updatedAt > $1.updatedAt }).dropFirst() {
                context.delete(extra)
                removed += 1
            }
        }

        removed += deleteDuplicates((try? context.fetch(FetchDescriptor<Subject>())) ?? [], by: \.id) { $0.createdAt }
        removed += deleteDuplicates((try? context.fetch(FetchDescriptor<StudyItem>())) ?? [], by: \.id) { $0.updatedAt }
        removed += deleteDuplicates((try? context.fetch(FetchDescriptor<TutorChat>())) ?? [], by: \.key) { $0.updatedAt }

        if removed > 0 { try? context.save() }
        return removed
    }

    private func deleteDuplicates<T: PersistentModel, K: Hashable>(_ items: [T], by key: KeyPath<T, K>, newest: (T) -> Date) -> Int {
        var removed = 0
        for group in Dictionary(grouping: items, by: { $0[keyPath: key] }).values where group.count > 1 {
            for extra in group.sorted(by: { newest($0) > newest($1) }).dropFirst() {
                context.delete(extra)
                removed += 1
            }
        }
        return removed
    }
}
#endif
