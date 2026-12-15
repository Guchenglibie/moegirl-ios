import SwiftUI

struct ContentView: View {
    @State private var path: [String] = []
    @State private var keyword = ""
    @State private var results: [SearchResult] = []
    @State private var searching = false
    @State private var discovery: [SearchResult] = []
    @State private var searchTask: Task<Void, Never>?

    var body: some View {
        NavigationStack(path: $path) {
            ZStack {
                background
                ScrollView {
                    VStack(spacing: 18) {
                        header
                        searchBar
                        if !keyword.isEmpty {
                            resultSection
                        } else {
                            actionRow
                            discoverySection
                        }
                    }
                    .padding(.horizontal, 18)
                    .padding(.top, 12)
                    .padding(.bottom, 32)
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: String.self) { title in
                ArticleView(title: title, path: $path)
            }
            .task { await loadDiscovery() }
        }
    }

    private var background: some View {
        LinearGradient(colors: [Color(red: 1.0, green: 0.85, blue: 0.90),
                                Color(red: 0.92, green: 0.95, blue: 1.0),
                                Color(red: 0.88, green: 0.97, blue: 0.92)],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
            .ignoresSafeArea()
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("萌娘百科")
                .font(.system(size: 34, weight: .bold, design: .rounded))
            Text("万物皆可萌 · 纯净阅读")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 24)
    }

    private var searchBar: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
            TextField("搜索条目", text: $keyword)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .onSubmit { runSearch() }
                .onChange(of: keyword) { _, _ in scheduleSearch() }
            if searching {
                ProgressView().controlSize(.small)
            } else if !keyword.isEmpty {
                Button {
                    keyword = ""
                    results = []
                } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
        .glassEffect(.regular, in: .capsule)
    }

    private var actionRow: some View {
        HStack(spacing: 14) {
            Button {
                Task {
                    if let titles = try? await MoegirlAPI.random(limit: 1),
                       let first = titles.first {
                        path.append(first)
                    }
                }
            } label: {
                Label("随机条目", systemImage: "shuffle")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
            }
            .glassEffect(.regular.tint(.pink.opacity(0.35)), in: .rect(cornerRadius: 22))

            Button {
                Task { await loadDiscovery(force: true) }
            } label: {
                Label("换一批", systemImage: "arrow.clockwise")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
            }
            .glassEffect(.regular, in: .rect(cornerRadius: 22))
        }
        .buttonStyle(.plain)
    }

    private var discoverySection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("随便看看")
                .font(.title3.bold())
            ForEach(discovery) { item in
                resultCard(item)
            }
            if discovery.isEmpty {
                Text("加载中…")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 24)
            }
        }
    }

    private var resultSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(results) { item in
                resultCard(item)
            }
            if results.isEmpty && !searching {
                Text("没有找到相关条目")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 24)
            }
        }
    }

    private func resultCard(_ item: SearchResult) -> some View {
        Button {
            path.append(item.title)
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                Text(item.title)
                    .font(.headline)
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.leading)
                if !item.extract.isEmpty {
                    Text(item.extract)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular, in: .rect(cornerRadius: 22))
    }

    private func scheduleSearch() {
        searchTask?.cancel()
        let kw = keyword.trimmingCharacters(in: .whitespaces)
        guard !kw.isEmpty else { results = []; return }
        searchTask = Task {
            try? await Task.sleep(nanoseconds: 350_000_000)
            if Task.isCancelled { return }
            await doSearch(kw)
        }
    }

    private func runSearch() {
        let kw = keyword.trimmingCharacters(in: .whitespaces)
        guard !kw.isEmpty else { return }
        searchTask?.cancel()
        searchTask = Task { await doSearch(kw) }
    }

    private func doSearch(_ kw: String) async {
        searching = true
        defer { searching = false }
        guard let titles = try? await MoegirlAPI.search(kw) else { return }
        if Task.isCancelled { return }
        results = titles.map { SearchResult(title: $0) }
        let extracts = await MoegirlAPI.extracts(for: Array(titles.prefix(20)))
        if Task.isCancelled { return }
        results = results.map { SearchResult(title: $0.title, extract: extracts[$0.title] ?? "") }
    }

    private func loadDiscovery(force: Bool = false) async {
        // 从条目页返回时 .task 会重跑，已有列表就不刷新，只有换一批才强制
        guard force || discovery.isEmpty else { return }
        guard let titles = try? await MoegirlAPI.random(limit: 10) else { return }
        discovery = titles.map { SearchResult(title: $0) }
        let extracts = await MoegirlAPI.extracts(for: titles)
        discovery = discovery.map { SearchResult(title: $0.title, extract: extracts[$0.title] ?? "") }
    }
}
