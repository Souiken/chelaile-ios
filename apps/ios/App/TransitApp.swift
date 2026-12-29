import SwiftUI
import SwiftData

@main struct TransitApp: App {
    @StateObject private var store = Store()
    @AppStorage("appearance") private var appearance = 0
    var body: some Scene {
        WindowGroup {
            TabView {
                NavigationStack { Nearby() }.tabItem { Label("附近", systemImage:"location.fill") }
                NavigationStack { Search() }.tabItem { Label("搜索", systemImage:"magnifyingglass") }
                NavigationStack { Favorites() }.tabItem { Label("收藏", systemImage:"star.fill") }
                NavigationStack { Preferences() }.tabItem { Label("设置", systemImage:"gearshape") }
            }
            .transitTabBar()
            .sheet(isPresented: $store.chooser) { Cities() }
            .environmentObject(store)
            .preferredColorScheme(appearance == 0 ? nil : appearance == 1 ? .light : .dark)
        }
        .modelContainer(for: Saved.self)
    }
}

private extension View {
    @ViewBuilder func transitTabBar() -> some View {
        if #available(iOS 26.0, *) {
            self.tabBarMinimizeBehavior(.onScrollDown)
        } else {
            self
        }
    }
}

struct Demo: View {
    @EnvironmentObject var store: Store
    var body: some View {
        if store.config == nil {
            Label("演示数据 · 非真实班次", systemImage:"info.circle")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }
}

struct Cities: View {
    @EnvironmentObject var store: Store
    @State private var query = ""
    @State private var loading = true
    var body: some View {
        NavigationStack {
            List {
                Demo()
                if loading { ProgressView() }
                if !store.note.isEmpty { Text(store.note) }
                ForEach(store.cities.filter { query.isEmpty || ($0.name + $0.spelling).localizedCaseInsensitiveContains(query) }) { city in
                    Button { store.select(city) } label: {
                        HStack {
                            Text(city.name)
                            if city.hot { Text("热门").font(.caption).foregroundStyle(.secondary) }
                            Spacer()
                            if city.id == store.city?.id { Image(systemName:"checkmark") }
                        }
                    }
                }
            }
            .searchable(text:$query, prompt:"城市名或拼音")
            .navigationTitle("选择城市")
            .toolbar { Button("关闭") { store.chooser = false } }
            .task { await store.directory(); loading = false }
            .refreshable { await store.directory() }
        }
    }
}

struct CityButton: View {
    @EnvironmentObject var store: Store
    var body: some View {
        Button { store.chooser = true } label: {
            HStack(spacing: 4) {
                Text(store.city?.name ?? "手动选城")
                Image(systemName:"chevron.down").font(.caption.bold())
            }
        }
    }
}

struct TripRow: View {
    let trip: Trip
    var eta: String? = nil
    @Environment(\.dynamicTypeSize) var type
    var body: some View {
        NavigationLink { Detail(trip: trip) } label: {
            let layout = type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment:.leading)) : AnyLayout(HStackLayout())
            layout {
                VStack(alignment:.leading, spacing:5) {
                    Text(trip.line.name).font(.headline)
                    Text("开往 " + trip.line.to).foregroundStyle(.secondary).font(.subheadline)
                    if eta == nil, let stop = trip.stop { Label(stop.name, systemImage:"mappin").font(.caption) }
                }
                if let eta {
                    if !type.isAccessibilitySize { Spacer() }
                    Text(eta).monospacedDigit().foregroundStyle(Color.accentColor)
                }
            }.padding(.vertical,4).accessibilityElement(children:.combine)
        }
    }
}

struct Nearby: View {
    @EnvironmentObject var store: Store
    @Environment(\.scenePhase) var phase
    @AppStorage("refresh") private var interval = 15
    @State private var boards = [Board]()
    @State private var message = ""
    @State private var updated: Date?
    @State private var retry = UUID()
    @State private var visible = false
    var body: some View {
        List {
            Demo()
            if store.config != nil {
                Section {
                    Button { store.locate() } label: {
                        Label(store.locating ? "定位中…" : store.point == nil ? "使用当前位置" : "重新定位", systemImage:"location")
                    }.disabled(store.locating)
                    if store.point == nil { CityButton() }
                    if store.approximate && store.point != nil { Text("正在使用大致位置") }
                    if !store.note.isEmpty { Text(store.note) }
                } footer: {
                    if store.point == nil { Text("使用定位会将坐标发送给车来了以匹配城市和附近站台。也可手动选城，在搜索页查线路。") }
                }
            }
            if !message.isEmpty { Button(message + " · 重试") { retry = UUID() } }
            if store.config == nil || store.point != nil {
                if let updated {
                    HStack { Text("更新于"); Text(updated, style:.time) }.font(.caption).foregroundStyle(.secondary)
                    if boards.isEmpty { ContentUnavailableView("附近没有线路", systemImage:"bus") }
                } else if message.isEmpty { ProgressView("查找附近站台") }
                ForEach(boards.indices, id: \.self) { index in
                    let board = boards[index]
                    Section {
                        ForEach(board.rows.indices, id: \.self) { i in
                            let trip = board.rows[i].0
                            TripRow(trip:trip, eta:message.isEmpty ? board.rows[i].1 : "实时不可用")
                                .accessibilityIdentifier("nearby.\(trip.id)")
                        }
                    } header: {
                        HStack {
                            Label(board.name, systemImage:"bus.fill")
                            Spacer()
                            if let m = board.metres { Text("\(m) 米") }
                        }
                    }
                }
            }
        }
        .navigationTitle("附近")
        .toolbar { CityButton() }
        .onAppear { visible = true }
        .onDisappear { visible = false }
        .onChange(of: store.generation) { boards = []; updated = nil; message = "" }
        .refreshable { retry = UUID() }
        .task(id:"\(store.generation)-\(retry)-\(phase)-\(interval)-\(visible)") {
            guard visible, phase == .active, let city = store.city, store.config == nil || store.point != nil else { return }
            let source = store.local
            await poll(interval:interval) {
                let result = try await source.nearby(city)
                try Task.checkCancellation()
                boards = result
                message = ""
                updated = Date()
            } fail: { message = $0 }
        }
    }
}

struct Search: View {
    @EnvironmentObject var store: Store
    @State private var query = ""
    @State private var lines = [Line]()
    @State private var message = ""
    @State private var loading = false
    @State private var retry = UUID()
    var body: some View {
        List {
            Demo()
            if let city = store.city {
                if loading { ProgressView("读取线路") }
                if !message.isEmpty { Button(message + " · 重试") { retry = UUID() } }
                let results = Line.search(query, in:lines)
                if results.isEmpty && !loading && message.isEmpty { ContentUnavailableView.search(text:query) }
                ForEach(results) { line in TripRow(trip:Trip(city:city,line:line)) }
            } else { CityButton() }
        }
        .navigationTitle("搜索")
        .toolbar { CityButton() }
        .searchable(text:$query, prompt:"线路号、起点或终点")
        .task(id:"\(store.generation)-\(retry)") {
            lines = []
            message = ""
            guard let city = store.city else { return }
            loading = true
            let source = store.source
            if let (old, fresh) = await Catalog.shared.cached(source.namespace + city.id), !fresh, !Task.isCancelled {
                lines = old
                message = "正在显示过期缓存"
            }
            do {
                let result = try await Catalog.shared.load(source,city)
                try Task.checkCancellation()
                lines = result
                message = ""
            } catch {
                guard !Task.isCancelled else { return }
                message = (lines.isEmpty ? "" : "正在显示过期缓存 · ") + error.localizedDescription
            }
            loading = false
        }
    }
}

struct Favorites: View {
    @Query private var saved: [Saved]
    @EnvironmentObject var store: Store
    @Environment(\.modelContext) var context
    @State private var removed: Trip?
    var body: some View {
        let namespace = store.source.namespace
        let items = saved.filter { $0.key.hasPrefix(namespace + ":") }.compactMap(\.trip)
        let groups = Dictionary(grouping:items, by: { $0.city.id })
        let keys = groups.keys.sorted { ($0 == store.city?.id ? 0 : 1, $0) < ($1 == store.city?.id ? 0 : 1, $1) }
        List {
            Demo()
            if let removed {
                Button("撤销移除 " + removed.line.name) {
                    context.insert(Saved(removed,namespace:namespace))
                    self.removed = nil
                }
            }
            if items.isEmpty {
                ContentUnavailableView("还没有收藏",systemImage:"star",description:Text("在线路详情中轻点星标"))
                NavigationLink("搜索线路") { Search() }
            }
            ForEach(keys,id:\.self) { key in
                Section(groups[key]?.first?.city.name ?? "") {
                    ForEach(groups[key] ?? []) { trip in
                        TripRow(trip:trip)
                            .accessibilityIdentifier("favorite.\(trip.id)")
                            .swipeActions {
                                Button("移除",role:.destructive) {
                                    if let item = saved.first(where: { $0.key == namespace + ":" + trip.id }) {
                                        removed = trip
                                        context.delete(item)
                                    }
                                }
                            }
                    }
                }
            }
        }.navigationTitle("收藏")
    }
}

struct Preferences: View {
    @EnvironmentObject var store: Store
    @AppStorage("refresh") private var interval = 15
    @AppStorage("appearance") private var appearance = 0
    @State private var cleared = false
    @State private var confirm = false
    @Query private var saved: [Saved]
    @Environment(\.modelContext) var context
    var body: some View {
        Form {
            Demo()
            Section("位置") {
                CityButton()
                if store.config != nil {
                    Link("系统定位设置",destination:URL(string:UIApplication.openSettingsURLString)!)
                    if store.point != nil { Button("停止使用当前位置") { store.point = nil; store.generation = UUID() } }
                }
            }
            Section {
                Picker("自动刷新",selection:$interval) {
                    ForEach([10,15,30,60],id:\.self) { Text("\($0) 秒").tag($0) }
                }
                Picker("外观",selection:$appearance) {
                    Text("跟随系统").tag(0)
                    Text("浅色").tag(1)
                    Text("深色").tag(2)
                }
                Button(cleared ? "线路缓存已清除" : "清除线路缓存") {
                    Task { await Catalog.shared.clear(); cleared = true }
                }
            }
            Section("数据与隐私") {
                Text(store.config == nil ? "天津合成样例，仅用于体验，未连接公交服务。" : "公交数据来自车来了服务。查询会发送匿名标识与线路参数。定位后，城市匹配和附近查询会发送坐标。")
                Text("收藏保存在此设备上。字号跟随系统设置。")
                Button("清除本地数据", role:.destructive) { confirm = true }
                    .confirmationDialog("清除所有收藏、缓存、城市和偏好设置？", isPresented:$confirm, titleVisibility:.visible) {
                        Button("全部清除",role:.destructive) {
                            saved.forEach { context.delete($0) }
                            interval = 15
                            appearance = 0
                            store.reset()
                            Task { await Catalog.shared.clear() }
                        }
                    }
            }
        }.navigationTitle("设置")
    }
}
