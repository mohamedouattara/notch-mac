import Foundation

/// The terms of a conversation and how they relate: a glossary the user can browse as a graph, and that the agent
/// receives when it takes a conversation over without its context (other agent, new session, reopened chat).
///
/// Built in the background by a small model call every few messages, never past 85 % of a usage window. Each term
/// is drawn from the conversation and may be imperfect: the user can correct or delete it, and the agent is told
/// that the conversation prevails.
struct KnowledgeTerm: Codable, Equatable, Identifiable {
    var name: String
    var definition: String
    /// Corrected by the user: later extractions keep it as it is.
    var edited: Bool? = nil
    var id: String { name.lowercased() }
}

struct KnowledgeRelation: Codable, Hashable {
    var from: String
    var to: String
    var label: String
}

struct KnowledgeGraph: Codable, Equatable {
    var terms: [KnowledgeTerm] = []
    var relations: [KnowledgeRelation] = []
    /// Messages already read by the extraction.
    var covered = 0
    var isEmpty: Bool { terms.isEmpty }
}

@MainActor
enum Knowledge {
    static let enabledKey = "knowledgeGraph"
    static var enabled: Bool { UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true }
    /// The first message of a conversation brings passages of past conversations about the same subject.
    static let memoryKey = "conversationMemory"
    static var memoryEnabled: Bool { UserDefaults.standard.object(forKey: memoryKey) as? Bool ?? true }
    /// Once per `every` new messages, and only in a substantial conversation: a short exchange gains nothing from
    /// a glossary (the agent has it all in view) and would cost a model call for nothing.
    static let every = 6
    static let longMessages = 10, denseMessages = 4, denseCharacters = 3000
    static let maxTerms = 80

    private static var folder: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Notch/knowledge", isDirectory: true)
    }
    private static func file(_ conversation: UUID) -> URL { folder.appendingPathComponent(conversation.uuidString + ".json") }

    static func load(_ conversation: UUID) -> KnowledgeGraph {
        if NotchStore.shared.available { return NotchStore.shared.loadKnowledge(conversation) ?? KnowledgeGraph() }
        return (try? Data(contentsOf: file(conversation))).flatMap { try? JSONDecoder().decode(KnowledgeGraph.self, from: $0) } ?? KnowledgeGraph()
    }

    static func save(_ graph: KnowledgeGraph, _ conversation: UUID) {
        if NotchStore.shared.available { return NotchStore.shared.saveKnowledge(graph, conversation) }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? JSONEncoder().encode(graph).write(to: file(conversation), options: .atomic)
    }

    static func remove(_ conversation: UUID) {
        if NotchStore.shared.available { return NotchStore.shared.removeKnowledge(conversation) }
        try? FileManager.default.removeItem(at: file(conversation))
    }

    /// Substantial: 10 messages or more, or 4 or more with about two pages of text (a pasted document, long answers).
    static func isSubstantial(_ messages: [ChatMessage]) -> Bool {
        messages.count >= longMessages
            || (messages.count >= denseMessages && messages.reduce(0) { $0 + content($1).count } >= denseCharacters)
    }

    /// What a message says, with the document or clipboard attached to it (a long paste becomes a document).
    static func content(_ m: ChatMessage) -> String {
        [m.text, m.document?.text, m.clipboard].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "\n\n")
    }

    /// The extraction reads at most this many of the latest messages (an old, long conversation stays cheap).
    static let window = 30

    static func needsUpdate(_ graph: KnowledgeGraph, messages: [ChatMessage]) -> Bool {
        guard isSubstantial(messages) else { return false }
        return graph.covered == 0 || messages.count - graph.covered >= every
    }

    /// The request to the small model: the new part of the conversation, and the terms already known (to extend
    /// them rather than repeat them).
    static func prompt(messages: [ChatMessage], from start: Int, known: KnowledgeGraph) -> String {
        let from = min(max(start, messages.count - window), messages.count)
        let part = messages[from...].map {
            ($0.role == .user ? "User: " : "Assistant: ") + String(content($0).prefix(2500))
        }.joined(separator: "\n\n")
        let names = known.terms.map(\.name).joined(separator: ", ")
        return """
        Build a glossary of the domain terms of this conversation: names of systems, tools, products, concepts, \
        acronyms, identifiers and decisions that a newcomer would need to follow it. Skip common words. Each \
        definition: one sentence, in the language of the conversation, saying what it is here (not a general \
        encyclopedia definition). Add the relations between these terms (short verb phrase: "runs on", "feeds", \
        "is part of", "replaces"…). Known terms (refine their definition only if the new part changes it): \(names.isEmpty ? "none" : names).
        Answer with JSON only: {"terms":[{"name":"…","definition":"…"}],"relations":[{"from":"…","to":"…","label":"…"}]}

        <conversation>
        \(part)
        </conversation>
        """
    }

    /// Adds the model's answer to the graph: new terms, refined definitions (not those the user corrected), links.
    static func merge(_ json: [String: Any], into graph: inout KnowledgeGraph) {
        for item in json["terms"] as? [[String: Any]] ?? [] {
            guard let name = (item["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty, name.count <= 60,
                  let definition = (item["definition"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !definition.isEmpty
            else { continue }
            if let i = graph.terms.firstIndex(where: { $0.id == name.lowercased() }) {
                if graph.terms[i].edited != true { graph.terms[i].definition = String(definition.prefix(400)) }
            } else if graph.terms.count < maxTerms {
                graph.terms.append(KnowledgeTerm(name: name, definition: String(definition.prefix(400))))
            }
        }
        let known = Set(graph.terms.map(\.id))
        for item in json["relations"] as? [[String: Any]] ?? [] {
            guard let from = item["from"] as? String, let to = item["to"] as? String,
                  known.contains(from.lowercased()), known.contains(to.lowercased()), from.lowercased() != to.lowercased() else { continue }
            let relation = KnowledgeRelation(from: from, to: to, label: String((item["label"] as? String ?? "").prefix(40)))
            if !graph.relations.contains(where: { $0.from.lowercased() == from.lowercased() && $0.to.lowercased() == to.lowercased() }) {
                graph.relations.append(relation)
            }
        }
    }

    /// For the agent taking the conversation over: the glossary, then the same project's terms from other chats.
    static func briefing(_ graph: KnowledgeGraph, project: [KnowledgeTerm] = []) -> String? {
        guard !graph.isEmpty || !project.isEmpty else { return nil }
        var lines = graph.terms.prefix(40).map { "- \($0.name): \($0.definition)" }
        lines += graph.relations.prefix(30).map { "- \($0.from) → \($0.label) → \($0.to)" }
        let own = Set(graph.terms.map(\.id))
        let others = project.filter { !own.contains($0.id) }.prefix(20).map { "- \($0.name): \($0.definition)" }
        var text = "Glossary of this conversation (drawn from it automatically; if it disagrees with the conversation, the conversation prevails):\n" + lines.joined(separator: "\n")
        if !others.isEmpty { text += "\n\nTerms from the same project's other conversations:\n" + others.joined(separator: "\n") }
        return text
    }

    /// The terms of several conversations (a project, or all of them), the most recent definition first.
    static func combined(_ conversations: [SavedConversation]) -> [(term: KnowledgeTerm, sources: [String], group: String, relations: [KnowledgeRelation])] {
        var merged: [String: (term: KnowledgeTerm, sources: [String], group: String, relations: [KnowledgeRelation])] = [:]
        for c in conversations.sorted(by: { $0.date > $1.date }) {
            let g = load(c.id)
            for t in g.terms {
                if merged[t.id] == nil { merged[t.id] = (t, [c.title], c.project ?? L("No project"), []) }
                else if !merged[t.id]!.sources.contains(c.title) { merged[t.id]!.sources.append(c.title) }
            }
            for r in g.relations { merged[r.from.lowercased()]?.relations.append(r) }
        }
        return Array(merged.values)
    }

    /// The interactive page (graph, glossary, search), filled with these terms.
    static func page(title: String, subtitle: String? = nil, terms: [[String: Any]], relations: [KnowledgeRelation]) -> String? {
        guard let url = Bundle.main.url(forResource: "knowledge-graph", withExtension: "html"),
              let template = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        var data: [String: Any] = ["title": title, "terms": terms,
                                   "relations": relations.map { ["from": $0.from, "to": $0.to, "label": $0.label] }]
        if let subtitle { data["subtitle"] = subtitle }
        guard let json = try? JSONSerialization.data(withJSONObject: data),
              var text = String(data: json, encoding: .utf8) else { return nil }
        text = text.replacingOccurrences(of: "</", with: "<\\/")   // never closes the page's script early
        return template.replacingOccurrences(of: "/*KG_DATA*/null", with: text)
    }

    static func page(for graph: KnowledgeGraph, title: String) -> String? {
        page(title: title, terms: graph.terms.map { ["name": $0.name, "definition": $0.definition] }, relations: graph.relations)
    }

    static func page(for conversations: [SavedConversation], title: String) -> String? {
        let all = combined(conversations)
        let terms = all.map { ["name": $0.term.name, "definition": $0.term.definition, "group": $0.group, "sources": $0.sources] as [String: Any] }
        return page(title: title, subtitle: String(format: L("%d terms from %d conversations"), all.count, conversations.count),
                    terms: terms, relations: all.flatMap(\.relations))
    }
}

import SwiftUI

/// The conversation's glossary, from the header: the terms with their definitions (correct or delete them), and
/// the graph in Notch's viewer.
struct KnowledgePanel: View {
    @ObservedObject var chat: ChatSession
    let title: String
    @State private var editing: String?
    @State private var text = ""
    @State private var query = ""

    var body: some View {
        let terms = chat.knowledge.terms
            .filter { query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) || $0.definition.localizedCaseInsensitiveContains(query) }
            .sorted { $0.name.localizedCompare($1.name) == .orderedAscending }
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label(L("Knowledge of this conversation"), systemImage: "point.3.connected.trianglepath.dotted")
                    .font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
                Spacer()
                Button {
                    if let page = Knowledge.page(for: chat.knowledge, title: title) {
                        ArtifactViewer.show(kind: .html, code: page, title: title)
                    }
                } label: { Label(L("Open the graph"), systemImage: "arrow.up.left.and.arrow.down.right") }
                    .buttonStyle(.notch)
            }
            if chat.knowledgeUpdating {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.mini)
                    Text(L("Updating with the latest messages…")).font(.system(size: 11)).foregroundStyle(.secondary)
                }
            }
            TextField(L("Search a term…"), text: $query).textFieldStyle(.roundedBorder)
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(terms) { term in row(term) }
                }
            }
            .frame(maxHeight: 380)
            Text(L("Drawn from the conversation every few messages. Correct a definition with a double-click; the agent receives this glossary when it takes the conversation over."))
                .font(.system(size: 10.5)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .frame(width: 400)
    }

    private func row(_ term: KnowledgeTerm) -> some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(term.name).font(.system(size: 12.5, weight: .semibold))
                    if term.edited == true {
                        Image(systemName: "checkmark.seal.fill").font(.system(size: 10)).foregroundStyle(Color.notchSuccess)
                            .help(L("Corrected by you"))
                    }
                }
                if editing == term.id {
                    TextField("", text: $text, axis: .vertical).textFieldStyle(.roundedBorder).lineLimit(2...5)
                        .onSubmit { chat.updateTerm(term, definition: text); editing = nil }
                        .onExitCommand { editing = nil }
                } else {
                    Text(term.definition).font(.system(size: 12)).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .onTapGesture(count: 2) { text = term.definition; editing = term.id }
                }
            }
            Spacer(minLength: 4)
            Button { chat.updateTerm(term, definition: nil) } label: { Image(systemName: "trash") }
                .buttonStyle(.notchIcon).foregroundStyle(.secondary).help(L("Delete this term"))
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(.ink.opacity(0.05)))
    }
}

/// On the chats' home: the graph of all conversations, or of one project.
struct KnowledgeHomeMenu: View {
    @ObservedObject var chat: ChatSession

    var body: some View {
        let projects = Array(Set(chat.saved.compactMap(\.project))).sorted()
        Menu {
            Button(L("All conversations")) { open(chat.saved, title: L("All conversations")) }
            if !projects.isEmpty {
                Divider()
                ForEach(projects, id: \.self) { project in
                    Button(project) { open(chat.saved.filter { $0.project == project }, title: project) }
                }
            }
        } label: {
            Label(L("Knowledge graph"), systemImage: "point.3.connected.trianglepath.dotted")
                .font(.system(size: 11, weight: .semibold))
        }
        .menuStyle(.borderlessButton).fixedSize()
        .help(L("The terms of your conversations and how they relate"))
    }

    private func open(_ conversations: [SavedConversation], title: String) {
        guard let page = Knowledge.page(for: conversations, title: title) else { return }
        ArtifactViewer.show(kind: .html, code: page, title: title)
    }
}
