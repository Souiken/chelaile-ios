import SwiftUI
import SwiftData

struct Detail: View {
    @EnvironmentObject private var store: Store
    @Environment(\.scenePhase) private var phase
    @Environment(\.modelContext) private var context
    @Query private var saved: [Saved]
    @AppStorage("refresh") private var interval = 15
    @State private var trip: Trip
    @State private var route: Route?
    @State private var buses = [Int]()
    @State private var routeError = ""
    @State private var liveError = ""
    @State private var updated: Date?
    @State private var retry = UUID()
    @State private var horizontal = false
    @State private var visible = false
    @State private var options = [Line]()
    @State private var showingOptions = false
    @State private var saveFailed = false
    @State private var reversing = false
    @State private var reverseNote = ""
    @State private var previousName: String?

    init(trip: Trip) { _trip = State(initialValue:trip) }

    var body: some View {
        List {
            Demo()
            Section {
                LabeledContent("开往",value:trip.line.to)
                if let route {
                    Text(route.info.joined(separator:" · ")).font(.subheadline).foregroundStyle(.secondary)
                }
                Button { reverse() } label: { Label("换向",systemImage:"arrow.left.arrow.right") }.disabled(reversing)
                if !reverseNote.isEmpty { Text(reverseNote).font(.footnote) }
                NavigationLink { Timetable(trip:trip) } label: { Label("首站发车时间",systemImage:"clock") }
            }
            Section("候车") {
                if let stop = trip.stop { Label(stop.name,systemImage:"mappin.circle.fill") }
                if !liveError.isEmpty {
                    Button("实时不可用 · " + liveError + " · 重试") { retry = UUID() }
                } else if let updated {
                    Text(route?.arrival(buses,at:trip.stop) ?? "在途车辆 \(buses.count) 辆")
                        .font(.title2.bold()).foregroundStyle(Color.accentColor)
                    HStack { Text("更新于"); Text(updated,style:.time) }.font(.caption).foregroundStyle(.secondary)
                } else { ProgressView("获取车辆位置") }
            }
            if let route {
                Section {
                    Picker("站序", selection:$horizontal) {
                        Text("列表").tag(false)
                        Text("横向").tag(true)
                    }.pickerStyle(.segmented)
                    Timeline(stops:route.stops, buses:buses, selected:$trip.stop, horizontal:horizontal)
                        .id("\(trip.line.id)-\(horizontal)")
                } header: { Text("沿途 \(route.stops.count) 站 · 点选候车站") }
            } else if !routeError.isEmpty {
                Button(routeError + " · 重试") { retry = UUID() }
            } else { ProgressView("加载站序") }
        }
        .navigationTitle(trip.line.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { favorite }
        .alert("无法保存收藏更改", isPresented: $saveFailed) {
            Button("好", role: .cancel) {}
        }
        .confirmationDialog("选择方向",isPresented:$showingOptions) {
            ForEach(options) { line in Button(line.from + " → " + line.to) { change(line) } }
        }
        .onAppear { visible = true }
        .onDisappear { visible = false }
        .onChange(of: trip.stop) { buses = []; updated = nil; liveError = "" }
        .task(id:"\(trip.line.id)-\(retry)") {
            guard route == nil else { return }
            routeError = ""
            do {
                let result = try await store.source.route(trip)
                try Task.checkCancellation()
                if let previousName {
                    let matches = result.stops.filter { $0.name == previousName }
                    trip.stop = matches.count == 1 ? matches.first : nil
                    self.previousName = nil
                } else { trip.stop = trip.stop?.match(in:result.stops) }
                route = result
            } catch { if !Task.isCancelled { routeError = error.localizedDescription } }
        }
        .task(id:"\(trip.id)-\(retry)-\(phase)-\(interval)-\(visible)") {
            guard visible, phase == .active else { return }
            let snapshot = trip
            await poll(interval:interval) {
                let result = try await store.source.buses(snapshot)
                try Task.checkCancellation()
                guard snapshot == trip else { throw CancellationError() }
                buses = result
                liveError = ""
                updated = Date()
            } fail: { buses = []; liveError = $0 }
        }
    }

    private var favorite: some View {
        let namespace = store.source.namespace
        let item = saved.first { $0.key == namespace + ":" + trip.id }
        return Button {
            if let item { context.delete(item) }
            else { context.insert(Saved(trip,namespace:namespace)) }
            do { try context.save() }
            catch {
                context.rollback()
                saveFailed = true
            }
        } label: {
            Label(item == nil ? "添加收藏" : "取消收藏",systemImage:item == nil ? "star" : "star.fill")
        }
    }
    private func reverse() {
        reversing = true
        reverseNote = ""
        Task {
            defer { reversing = false }
            do {
                let all = try await Catalog.shared.load(store.source,trip.city)
                options = trip.line.reverse(in:all)
                if options.isEmpty { reverseNote = "未找到反向线路" }
                else if options.count == 1, let line = options.first { change(line) }
                else { showingOptions = true }
            } catch { reverseNote = error.localizedDescription }
        }
    }
    private func change(_ line: Line) {
        previousName = trip.stop?.name
        route = nil
        buses = []
        updated = nil
        liveError = ""
        trip = Trip(city:trip.city,line:line)
    }
}

struct Timeline: View {
    let stops: [Stop]
    let buses: [Int]
    @Binding var selected: Stop?
    let horizontal: Bool

    var body: some View {
        ScrollViewReader { reader in
            ScrollView(horizontal ? .horizontal : .vertical) {
                let layout = horizontal ? AnyLayout(HStackLayout(alignment:.top,spacing:0)) : AnyLayout(VStackLayout(spacing:0))
                layout {
                    ForEach(stops) { stop in
                        Button { selected = stop } label: { row(stop) }
                            .buttonStyle(.plain).id(stop.id)
                    }
                }
            }
            .frame(height:horizontal ? 175 : 360)
            .onAppear { if let selected { reader.scrollTo(selected.id,anchor:.center) } }
        }
    }
    private func row(_ stop: Stop) -> some View {
        let chosen = selected == stop
        let count = buses.filter { $0 == stop.id }.count
        let layout = horizontal ? AnyLayout(VStackLayout()) : AnyLayout(HStackLayout())
        return layout {
            ZStack {
                Rectangle().fill(Color.accentColor.opacity(0.28)).frame(width:horizontal ? nil : 3,height:horizontal ? 3 : nil)
                Image(systemName:chosen ? "largecircle.fill.circle" : "circle.fill")
                    .foregroundStyle(Color.accentColor).background(.background,in:Circle())
            }.frame(width:horizontal ? 112 : 28,height:horizontal ? 30 : 56)
            Text(stop.name).fontWeight(chosen ? .bold : .regular)
            if !horizontal { Spacer() }
            if chosen { Text("候车").font(.caption.bold()).foregroundStyle(Color.accentColor) }
            if count > 0 { Label("\(count)",systemImage:"bus.fill").foregroundStyle(.green).accessibilityLabel("下一站为本站的车辆 \(count) 辆") }
        }
        .frame(width:horizontal ? 112 : nil)
        .contentShape(Rectangle())
        .accessibilityElement(children:.combine)
    }
}

struct Timetable: View {
    @EnvironmentObject var store: Store
    let trip: Trip
    @State private var groups: [Schedule]?
    @State private var message = ""
    @State private var retry = UUID()
    var body: some View {
        List {
            Demo()
            Section("从" + trip.line.from + "发车") {
                Text("以下为首站发车时间，中途站请查看车辆位置。").font(.footnote)
            }
            if let groups {
                if groups.isEmpty { ContentUnavailableView("暂无班次",systemImage:"clock") }
                ForEach(groups.indices,id:\.self) { i in
                    Section(groups[i].title) {
                        LazyVGrid(columns:[GridItem(.adaptive(minimum:84))],spacing:16) {
                            ForEach(groups[i].times.indices,id:\.self) { j in Text(groups[i].times[j]).monospacedDigit() }
                        }
                    }
                }
            } else if message.isEmpty { ProgressView() }
            else { Button(message + " · 重试") { retry = UUID() } }
        }.navigationTitle("首站发车时间")
        .task(id:retry) {
            message = ""
            do { groups = try await store.source.schedule(trip) }
            catch { message = error.localizedDescription }
        }
    }
}
