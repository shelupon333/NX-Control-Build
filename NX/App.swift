import Charts
import UIKit
import UniformTypeIdentifiers
import Combine
import SwiftUI
import CoreBluetooth

@main
struct LexusControl:App {
    @StateObject private var reader=Reader()
    @Environment(\.scenePhase) private var phase
    var body:some Scene {
        WindowGroup {
            Dashboard(r:reader).preferredColorScheme(.dark).tint(.cyan)
                .onChange(of:phase){ value in
                    if value == .background && reader.active {reader.stop("Отключено при сворачивании")}
                }
        }
    }
}

struct LinkPanel:View {
    @ObservedObject var r:Reader
    @AppStorage("channel02") private var channel=0
    @AppStorage("elmAddress") private var address="192.168.0.10"
    @AppStorage("elmPort") private var port="35000"
    @AppStorage("ip") private var relay=""
    @State private var pin=""
    @FocusState private var typing:Bool
    private func tap(){
        typing=false
        if r.active {r.stop();return}
        switch channel {
        case 1:r.scan()
        case 2:r.connect(host:relay,port:"35731",pin:pin);pin=""
        default:r.connect(host:address,port:port)
        }
    }
    var body:some View {
        VStack(alignment:.leading,spacing:14){
            HStack {
                Circle().fill(r.ready ? Color.mint : Color.orange).frame(width:9,height:9)
                Text(r.status).font(.subheadline)
            }
            if !r.active {
                Picker("Автомобиль",selection:$r.vehicleProfile){
                    ForEach(VehicleProfile.allCases,id:\.self){profile in Text(profile.title).tag(profile)}
                }
                Text("Профиль ограничивает допустимый протокол после его определения.").font(.caption).foregroundStyle(.secondary)
                Picker("Подключение",selection:$channel){
                    Text("Wi-Fi").tag(0)
                    Text("BLE").tag(1)
                    Text("Android").tag(2)
                }.pickerStyle(.segmented)
                if channel==0 {
                    Text("Выбери сеть ELM327 в настройках Wi-Fi iPhone. Доступ в интернет не требуется.").font(.subheadline)
                    HStack {
                        VStack(alignment:.leading){
                            Text("IP адаптера").font(.caption).foregroundStyle(.secondary)
                            TextField("IPv4",text:$address).keyboardType(.numbersAndPunctuation).focused($typing)
                        }
                        VStack(alignment:.leading){
                            Text("Порт").font(.caption).foregroundStyle(.secondary)
                            TextField("TCP",text:$port).keyboardType(.numberPad).focused($typing)
                        }.frame(width:96)
                    }.textFieldStyle(.roundedBorder)
                    Button("Вернуть адрес по умолчанию"){address="192.168.0.10";port="35000"}.font(.caption)
                } else if channel==1 {
                    Text("Включи Bluetooth. Выбери только свой адаптер. Сначала проверим канал BLE без команд ELM. Для Bluetooth Classic нужен мост Android.").font(.subheadline)
                } else {
                    Text("Открой NX Bridge на Android в той же доверенной сети Wi-Fi.").font(.subheadline)
                    TextField("IPv4 Samsung",text:$relay).keyboardType(.numbersAndPunctuation).textFieldStyle(.roundedBorder).focused($typing)
                    SecureField("Код из 8 цифр",text:$pin).keyboardType(.numberPad).textFieldStyle(.roundedBorder).focused($typing)
                }
            }
            Button(action:tap){
                Label(r.active ? "Отключиться" : channel==1 ? "Искать BLE" : "Подключиться",
                      systemImage:r.active ? "stop.circle" : channel==0 ? "wifi" : "antenna.radiowaves.left.and.right")
                .frame(maxWidth:.infinity)
            }.buttonStyle(.borderedProminent).controlSize(.large)
            if let profile=r.bleProfile {
                VStack(alignment:.leading,spacing:10) {
                    Text(profile).font(.headline)
                    Text("Проверь, что это твой ELM327. Найденный сервис не подтверждает модель адаптера. Для проверки только связи нажми «Отключиться».").font(.subheadline)
                    Button("Начать опрос ЭБУ на стоянке"){r.confirmBLE()}
                        .buttonStyle(.bordered)
                }
            }
            ForEach(r.devices,id:\.identifier){ p in
                Button(r.bleTitle(p)){r.pair(p)}
            }
        }
        .toolbar {ToolbarItemGroup(placement:.keyboard){Spacer();Button("Готово"){typing=false}}}
    }
}

private let ice = Color(red:0.31,green:0.85,blue:1)
private let ink = Color(red:0.045,green:0.076,blue:0.12)
private func number(_ n:Double,_ digits:Int=0)->String { String(format:"%.*f",digits,n) }

extension View {
    func panel()->some View {
        self.padding(15).frame(maxWidth:.infinity,alignment:.leading)
            .background(ink,in:RoundedRectangle(cornerRadius:21))
            .overlay(RoundedRectangle(cornerRadius:21).stroke(.white.opacity(0.08)))
    }
}

private struct SavedBatteryReading:Codable,Identifiable {
    let id:UUID
    let savedAt:Date
    let note:String
    let input:String

    var title:String {
        let stamp=savedAt.formatted(date:.abbreviated,time:.standard)
        return note.isEmpty ? stamp : stamp+" · "+note
    }
}

private extension BatterySnapshot {
    var canonicalInput:String {
        millivolts.map{String(format:"%d.%03d",$0/1000,$0%1000)}.joined(separator:" ")
    }
}

private struct BatteryCSV:FileDocument {
    static var readableContentTypes:[UTType] {[.commaSeparatedText]}
    static let columns=(1...17).map{"B\($0)"}
    let bytes:Data

    init(records:[SavedBatteryReading]){
        var lines=[Self.columns.joined(separator:";")]
        for record in records.reversed() {
            if let snapshot=try? BatterySnapshot(record.input) {
                lines.append(snapshot.canonicalInput.replacingOccurrences(of:" ",with:";"))
            }
        }
        bytes=Data((lines.joined(separator:"\r\n")+"\r\n").utf8)
    }
    init(configuration:ReadConfiguration)throws {
        guard let data=configuration.file.regularFileContents else{throw CocoaError(.fileReadCorruptFile)}
        bytes=data
    }
    func fileWrapper(configuration:WriteConfiguration)throws->FileWrapper {
        FileWrapper(regularFileWithContents:bytes)
    }

    struct Row:Identifiable {
        let id:Int
        let snapshot:BatterySnapshot
        let duplicate:Bool
    }
    struct Problem:LocalizedError {
        let message:String
        var errorDescription:String? {message}
        init(_ text:String){message=text}
    }
    static func read(_ url:URL,existing:Set<[Int]>)throws->[Row] {
        let access=url.startAccessingSecurityScopedResource()
        defer {if access {url.stopAccessingSecurityScopedResource()}}
        let handle=try FileHandle(forReadingFrom:url)
        defer {try? handle.close()}
        var data=Data()
        while let chunk=try handle.read(upToCount:8192),!chunk.isEmpty {
            data.append(chunk)
            guard data.count<=65536 else{throw Problem("Размер файла превышает 64 КБ.")}
        }
        guard var raw=String(data:data,encoding:.utf8) else{throw Problem("Сохрани таблицу в кодировке UTF-8.")}
        if raw.first=="\u{FEFF}" {raw.removeFirst()}
        let lines=raw.split(omittingEmptySubsequences:false,whereSeparator:{$0.isNewline})
        let header=String(lines.first ?? "")
        let delimiter:Character=header.contains(";") ? ";" : ","
        func fields(_ line:String)->[String] {
            line.components(separatedBy:String(delimiter)).map { token in
                var item=token.trimmingCharacters(in:.whitespaces)
                if item.count>=2,item.first=="\"",item.last=="\"" {item=String(item.dropFirst().dropLast())}
                return item
            }
        }
        let labels=fields(header).map{$0.uppercased()}
        let order=columns.compactMap{labels.firstIndex(of:$0)}
        guard labels.count==17,order.count==17 else {
            throw Problem("Первая строка должна содержать заголовки B1–B17 без повторов и дополнительных колонок.")
        }
        var seen=existing
        var result=[Row]()
        for (index,line) in lines.enumerated().dropFirst() {
            if line.allSatisfy({$0.isWhitespace}) {continue}
            guard result.count<50 else{throw Problem("В одном файле допускается до 50 замеров.")}
            let values=fields(String(line))
            guard values.count==17,values.allSatisfy({!$0.isEmpty && !$0.contains(where:{$0.isWhitespace})}) else {
                throw Problem("Строка \(index+1). Нужны 17 непустых ячеек с напряжениями.")
            }
            do {
                let snapshot=try BatterySnapshot(order.map{values[$0]}.joined(separator:" "))
                let duplicate = !seen.insert(snapshot.millivolts).inserted
                result.append(Row(id:index+1,snapshot:snapshot,duplicate:duplicate))
            } catch {throw Problem("Строка \(index+1). "+error.localizedDescription)}
        }
        guard !result.isEmpty else {throw Problem("В файле нет замеров.")}
        return result
    }
}

private final class BatteryArchive:ObservableObject {
    private static let key="NX.manualBattery.v1"
    static let limit=50
    @Published private(set) var records=[SavedBatteryReading]()
    @Published private(set) var issue:String?

    init(){
        guard let stored=UserDefaults.standard.object(forKey:Self.key) else{return}
        guard let data=stored as? Data,data.count<=262144,
              let rows=try? JSONDecoder().decode([SavedBatteryReading].self,from:data),
              rows.count<=Self.limit,Set(rows.map{$0.id}).count==rows.count,
              rows.allSatisfy({$0.note.utf8.count<=512 && (try? BatterySnapshot($0.input)) != nil})
        else {
            issue="Не удалось прочитать историю ВВБ. Сохранение отключено, чтобы не перезаписать данные."
            return
        }
        records=rows
    }

    private func persist(_ rows:[SavedBatteryReading])->Bool {
        guard issue==nil,rows.count<=Self.limit,
              let encoded=try? JSONEncoder().encode(rows),encoded.count<=262144 else{return false}
        UserDefaults.standard.set(encoded,forKey:Self.key)
        records=rows
        return true
    }

    func add(_ snapshot:BatterySnapshot,note:String)->UUID? {
        let label=note.trimmingCharacters(in:.whitespacesAndNewlines)
        guard label.utf8.count<=512 else{return nil}
        let input=snapshot.canonicalInput
        let row=SavedBatteryReading(id:UUID(),savedAt:Date(),note:label,input:input)
        return persist([row]+records) ? row.id : nil
    }

    func importReadings(_ rows:[BatteryCSV.Row])->Bool {
        guard !rows.isEmpty,records.count+rows.count<=Self.limit else{return false}
        let now=Date()
        let newRecords=rows.reversed().map{row in
            SavedBatteryReading(id:UUID(),savedAt:now,note:"CSV · строка \(row.id)",input:row.snapshot.canonicalInput)
        }
        return persist(newRecords+records)
    }

    func remove(_ id:UUID){
        if !persist(records.filter{$0.id != id}) {issue="Не удалось обновить историю ВВБ."}
    }
}

private struct BatteryTrends:View {
    private struct Reading:Identifiable {
        let record:SavedBatteryReading
        let snapshot:BatterySnapshot
        var id:UUID {record.id}
    }
    private enum Metric:Int {
        case spread,voltage,deviation
    }
    private let readings:[Reading]
    @State private var metric:Metric = .spread
    @State private var block=1
    @State private var limit=0
    @State private var selectedID:UUID?

    init(records:[SavedBatteryReading]) {
        // The archive inserts each saved measurement at the front.
        readings=records.reversed().compactMap { record -> Reading? in
            guard let snapshot=try? BatterySnapshot(record.input) else{return nil}
            return Reading(record:record,snapshot:snapshot)
        }
    }

    private var visible:[Reading] {
        limit==0 ? readings : Array(readings.suffix(limit))
    }
    private var heading:String {
        switch metric {
        case .spread:return "Разброс между блоками"
        case .voltage:return "Напряжение блока №\(block)"
        case .deviation:return "Блок №\(block) относительно среднего"
        }
    }
    private var unit:String {metric == .voltage ? "В" : "мВ"}
    private func value(_ sample:Reading)->Double {
        let mv=Double(sample.snapshot.millivolts[block-1])
        switch metric {
        case .spread:return Double(sample.snapshot.spread)
        case .voltage:return mv/1000
        case .deviation:return mv-sample.snapshot.mean
        }
    }
    private func formatted(_ amount:Double)->String {
        let digits=metric == .voltage ? 3 : (metric == .deviation ? 1 : 0)
        return number(amount,digits)+" "+unit
    }
    private var controls:some View {
        VStack(alignment:.leading,spacing:12) {
            Picker("Показатель",selection:$metric){
                Text("Разброс").tag(Metric.spread)
                Text("Напряжение").tag(Metric.voltage)
                Text("Отклонение").tag(Metric.deviation)
            }.pickerStyle(.segmented)
            if metric != .spread {
                Picker("Блок ВВБ",selection:$block){
                    ForEach(1...17,id:\.self){i in Text("№ \(i)").tag(i)}
                }.pickerStyle(.menu)
            }
            if readings.count>5 {
                Picker("Замеры",selection:$limit){
                    Text("Последние 5").tag(5)
                    if readings.count>10 {Text("Последние 10").tag(10)}
                    Text("Все").tag(0)
                }.pickerStyle(.segmented)
            }
        }
    }
    private func graph(_ rows:[Reading],index:Int)->some View {
        Chart {
            if metric == .deviation {
                RuleMark(y:.value("Среднее",0.0))
                    .foregroundStyle(Color.secondary).lineStyle(StrokeStyle(dash:[4,4]))
            }
            ForEach(rows.indices,id:\.self){i in
                LineMark(x:.value("Замер",i+1),y:.value(unit,value(rows[i])))
                    .foregroundStyle(ice)
                PointMark(x:.value("Замер",i+1),y:.value(unit,value(rows[i])))
                    .symbolSize(i==index ? 90 : 18)
                    .foregroundStyle(i==index ? Color.orange : ice)
            }
        }
        .chartXScale(domain:1...rows.count)
        .chartYScale(domain:.automatic(includesZero:metric != .voltage))
        .chartXAxis {
            AxisMarks(values:[1,rows.count]) { point in
                AxisValueLabel {Text(point.index==0 ? "Первый" : "Последний")}
            }
        }
        .frame(height:200)
    }
    private func summary(_ rows:[Reading])->String {
        var lines=["NX Control · ВВБ · ручной ввод",heading,"В порядке сохранения"]
        for (i,sample) in rows.enumerated(){
            lines.append("\(i+1). "+sample.record.title+" · "+formatted(value(sample)))
        }
        lines.append("Условия замеров могут различаться.")
        return lines.joined(separator:"\n")
    }
    private func content(_ rows:[Reading])->some View {
        let index=rows.firstIndex(where:{$0.id==selectedID}) ?? (rows.count-1)
        let chosen=rows[index]
        let selection=Binding<Int>(get:{index},set:{i in
            if rows.indices.contains(i) {selectedID=rows[i].id}
        })
        return VStack(alignment:.leading,spacing:14) {
            Text(heading).font(.headline)
            Text(formatted(value(chosen))).font(.largeTitle.bold().monospacedDigit()).foregroundStyle(.orange)
            graph(rows,index:index)
            Stepper("Замер \(index+1) из \(rows.count)",value:selection,in:0...(rows.count-1))
            Text(chosen.record.title).font(.footnote)
            if metric == .deviation {
                Text("Ноль соответствует среднему напряжению всех 17 блоков в этом замере.").font(.caption)
            }
            if index>0 {
                let diff=value(chosen)-value(rows[index-1])
                Text("К предыдущему замеру · "+(diff>0 ? "+" : "")+formatted(diff)).font(.subheadline)
            }
            Divider()
            ShareLink(item:summary(rows)){
                Label("Поделиться рядом замеров",systemImage:"square.and.arrow.up")
            }
        }.panel()
    }
    var body:some View {
        ScrollView {
            VStack(alignment:.leading,spacing:16){
                controls
                if visible.count>=2 {content(visible)}
                else {Text("Для графика нужны два сохранённых замера.")}
                Text("Точки идут в порядке сохранения с одинаковым шагом. Сравнивай замеры при близкой нагрузке, температуре и заряде.").font(.footnote).foregroundStyle(.secondary)
            }.padding()
        }.navigationTitle("Динамика ВВБ").navigationBarTitleDisplayMode(.inline)
    }
}

private struct BatteryHistory:View {
    @ObservedObject var archive:BatteryArchive
    private var records:[SavedBatteryReading] {archive.records}
    @State private var first:UUID?
    @State private var second:UUID?
    @State private var pendingRemoval:SavedBatteryReading?

    private func picker(_ label:String,selection:Binding<UUID?>,excluding:UUID?)->some View {
        Picker(label,selection:selection){
            Text("Выбрать").tag(nil as UUID?)
            ForEach(records.filter{$0.id != excluding}){ record in
                Text(record.title).tag(Optional(record.id))
            }
        }.pickerStyle(.menu)
    }

    private var comparison:some View {
        VStack(alignment:.leading,spacing:12){
            Text("Сравнение замеров").font(.headline)
            picker("Первый",selection:$first,excluding:second)
            picker("Второй",selection:$second,excluding:first)
            if let a=records.first(where:{$0.id==first}),
               let b=records.first(where:{$0.id==second}),
               let old=try? BatterySnapshot(a.input),let new=try? BatterySnapshot(b.input) {
                Button("Поменять местами"){
                    let saved=first
                    first=second
                    second=saved
                }
                Text("Разброс · \(old.spread) → \(new.spread) мВ").font(.headline)
                Text("Второй замер минус первый. Сравнивай при близкой нагрузке, температуре и заряде.").font(.footnote)
                HStack {
                    Text("Блок")
                    Spacer()
                    Text("Первый → второй, В")
                    Spacer()
                    Text("Δ, мВ")
                }.font(.caption).foregroundStyle(.secondary)
                ForEach(new.millivolts.indices,id:\.self){ i in
                    let v1=old.millivolts[i]
                    let v2=new.millivolts[i]
                    HStack {
                        Text(String(format:"%02d",i+1))
                        Spacer()
                        Text(number(Double(v1)/1000,3)+" → "+number(Double(v2)/1000,3))
                        Spacer()
                        Text(String(format:"%+d",v2-v1)).foregroundStyle(ice)
                    }.font(.footnote.monospacedDigit())
                }
                ShareLink(item:"Первый · "+a.title+"\nВторой · "+b.title+"\n"+new.report(previous:old)){
                    Label("Поделиться сравнением",systemImage:"square.and.arrow.up")
                }
            }
        }.panel()
    }

    private func row(_ record:SavedBatteryReading)->some View {
        VStack(alignment:.leading,spacing:8) {
            Text(record.title).font(.headline)
            if let snapshot=try? BatterySnapshot(record.input) {
                Text("Среднее "+number(snapshot.mean/1000,3)+" В · разброс \(snapshot.spread) мВ")
                DisclosureGroup("Все напряжения"){
                    Text(snapshot.report(previous:nil)).font(.footnote.monospacedDigit()).textSelection(.enabled)
                }
                HStack {
                    ShareLink(item:record.title+"\n"+snapshot.report(previous:nil)){
                        Label("Отчёт",systemImage:"square.and.arrow.up")
                    }
                    Spacer()
                    Button("Удалить",role:.destructive){pendingRemoval=record}
                }
            }
        }.panel()
    }

    var body:some View {
        ScrollView {
            LazyVStack(alignment:.leading,spacing:14){
                if let issue=archive.issue {Text(issue).foregroundStyle(.orange)}
                if records.count>=2 {
                    NavigationLink {
                        BatteryTrends(records:records)
                    } label: {
                        Label("Динамика ВВБ",systemImage:"chart.xyaxis.line")
                            .frame(maxWidth:.infinity)
                    }.buttonStyle(.bordered)
                    comparison
                }
                if records.isEmpty {Text("Сохранённых замеров пока нет.")}
                ForEach(records){record in row(record)}
            }.padding()
        }
        .navigationTitle("История ВВБ").navigationBarTitleDisplayMode(.inline)
        .alert(item:$pendingRemoval){record in
            Alert(title:Text("Удалить замер?"),message:Text(record.title),
                  primaryButton:.destructive(Text("Удалить")){
                      if first==record.id {first=nil}
                      if second==record.id {second=nil}
                      archive.remove(record.id)
                  },secondaryButton:.cancel(Text("Отмена")))
        }
    }
}

private struct BatteryTransfer:View {
    @ObservedObject var archive:BatteryArchive
    @State private var choosing=false
    @State private var exporting=false
    @State private var template=true
    @State private var loading=false
    @State private var rows=[BatteryCSV.Row]()
    @State private var selected=Set<Int>()
    @State private var message:String?
    @State private var failure:String?
    private var free:Int {BatteryArchive.limit-archive.records.count}

    private func open(_ result:Result<URL,Error>){
        guard case let .success(url)=result else {
            if case let .failure(error)=result,(error as? CocoaError)?.code != .userCancelled {failure=error.localizedDescription}
            return
        }
        loading=true
        rows=[]
        selected=[]
        message=nil
        failure=nil
        let existing=Set(archive.records.compactMap{(try? BatterySnapshot($0.input))?.millivolts})
        Task { @MainActor in
            defer {loading=false}
            do {
                let parsed=try await Task.detached(priority:.userInitiated){
                    try BatteryCSV.read(url,existing:existing)
                }.value
                rows=parsed
                selected=Set(parsed.filter{!$0.duplicate}.map{$0.id})
            } catch {failure=error.localizedDescription}
        }
    }

    private func save(){
        let batch=rows.filter{selected.contains($0.id)}
        guard archive.importReadings(batch) else {
            failure="Замеры не сохранены. Проверь свободное место в истории."
            return
        }
        message="Добавлено замеров в историю ВВБ: \(batch.count)."
        rows=[]
        selected=[]
        failure=nil
    }

    private func preview(_ row:BatteryCSV.Row)->some View {
        let checked=Binding<Bool>(get:{selected.contains(row.id)},set:{ enabled in
            if enabled {selected.insert(row.id)} else {selected.remove(row.id)}
        })
        return VStack(alignment:.leading,spacing:6){
            Toggle("Строка \(row.id) · разброс \(row.snapshot.spread) мВ",isOn:checked)
            if row.duplicate {
                Text("Такие напряжения уже есть в истории или выше в файле.").font(.caption).foregroundStyle(.orange)
            }
            DisclosureGroup("Показать 17 блоков"){
                Text(row.snapshot.report(previous:nil)).font(.footnote.monospacedDigit())
            }
        }
    }

    private var review:some View {
        Section("Проверка перед импортом"){
            Text("Выбрано \(selected.count) из \(rows.count). Свободных мест в истории — \(free).")
            Text("Совпадения изначально выключены. Можно включить их вручную. Время в истории будет соответствовать моменту импорта.").font(.footnote)
            ForEach(rows){row in preview(row)}
            Button("Добавить выбранные замеры"){save()}
                .disabled(selected.isEmpty || selected.count>free || archive.issue != nil)
            Button("Отменить импорт"){rows=[];selected=[];failure=nil}
        }
    }

    var body:some View {
        Form {
            Section("Таблица напряжений"){
                Text("CSV в UTF-8. Первая строка — B1–B17. Далее по одному замеру в вольтах на строку, от старого к новому. До 50 строк с данными, до 64 КБ.")
                Text("Разделитель — точка с запятой или запятая. Для десятичных запятых используй точку с запятой между столбцами.").font(.footnote)
                Button("Сохранить пустой шаблон"){template=true;exporting=true}
                Button("Выгрузить напряжения из истории"){template=false;exporting=true}
                    .disabled(archive.records.isEmpty)
                Text("Выгружаются только напряжения без дат и заметок.").font(.caption)
            }
            Section {
                Button("Выбрать CSV в Файлах"){choosing=true}
                    .disabled(loading || archive.issue != nil || free<=0)
                if free<=0 {Text("История заполнена. Для импорта нужно освободить место.")}
                if loading {ProgressView("Чтение таблицы…")}
                if let text=message {Text(text).foregroundStyle(.mint)}
                if let text=failure {Text(text).foregroundStyle(.orange)}
            }
            if !rows.isEmpty {review}
        }
        .navigationTitle("Перенос замеров").navigationBarTitleDisplayMode(.inline)
        .fileImporter(isPresented:$choosing,allowedContentTypes:[.commaSeparatedText,.plainText],onCompletion:open)
        .fileExporter(isPresented:$exporting,document:BatteryCSV(records:template ? [] : archive.records),
                      contentType:.commaSeparatedText,defaultFilename:template ? "NX-template" : "NX-voltages"){ result in
            if case let .failure(error)=result {failure=error.localizedDescription}
        }
    }
}

private struct BatteryWorksheet:View {
    @StateObject private var archive=BatteryArchive()
    @State private var note=""
    @State private var savedID:UUID?
    @State private var saveFailed=false

    private var saved:Bool {archive.records.contains{$0.id==savedID}}
    private func savePanel(_ snapshot:BatterySnapshot)->some View {
        VStack(alignment:.leading,spacing:10) {
            Text("Сохранить текущий замер").font(.headline)
            TextField("Заметка, например SOC 60%, стоянка",text:$note)
                .textFieldStyle(.roundedBorder).disabled(saved)
                .onChange(of:note){value in
                    if value.count>100 {note=String(value.prefix(100))}
                    saveFailed=false
                }
            if saved {
                Label("Сохранено в истории ВВБ",systemImage:"checkmark.circle").foregroundStyle(.mint)
            } else if archive.records.count>=BatteryArchive.limit {
                Text("Сохранено 50 замеров. Чтобы добавить новый, удали ненужную запись в истории.").font(.footnote)
            } else {
                Button("Сохранить на iPhone"){
                    editing=false
                    savedID=archive.add(snapshot,note:note)
                    saveFailed=savedID==nil
                }.buttonStyle(.bordered).disabled(archive.issue != nil)
                if saveFailed {Text("Не удалось сохранить замер. Сократи заметку.").foregroundStyle(.orange)}
            }
        }.panel()
    }

    @State private var input=""
    @State private var current:BatterySnapshot?
    @State private var previous:BatterySnapshot?
    @State private var issue:String?
    @FocusState private var editing:Bool

    private func calculate(){
        editing=false
        do {
            current=try BatterySnapshot(input)
            issue=nil
        } catch {
            current=nil
            issue=error.localizedDescription
        }
    }

    var body:some View {
        ScrollView {
            VStack(alignment:.leading,spacing:16) {
                NavigationLink {
                    BatteryHistory(archive:archive)
                } label: {
                    Label("История ВВБ · \(archive.records.count) из 50",systemImage:"clock.arrow.circlepath")
                }.buttonStyle(.bordered)
                NavigationLink {
                    BatteryTransfer(archive:archive)
                } label: {
                    Label("Импорт и экспорт CSV",systemImage:"arrow.up.arrow.down")
                }.buttonStyle(.bordered)
                if let warning=archive.issue {Text(warning).foregroundStyle(.orange)}
                Text("Ручной ввод · без подключения к ЭБУ").font(.subheadline).foregroundStyle(ice)
                Text("Вставь 17 напряжений в вольтах по порядку блоков. Между значениями ставь пробел, перенос строки или точку с запятой. Пример записи — 15,21 15,18 15,23 …")
                    .font(.footnote)
                if let old=previous {
                    VStack(alignment:.leading,spacing:6) {
                        Text("Первый замер · разброс \(old.spread) мВ").bold()
                        Text("Введи второй замер в том же порядке и при сопоставимой нагрузке, температуре и заряде.").font(.footnote)
                        Button("Убрать первый замер"){previous=nil}
                    }.panel()
                }
                TextEditor(text:$input).focused($editing)
                    .font(.body.monospacedDigit()).frame(height:114)
                    .keyboardType(.numbersAndPunctuation).autocorrectionDisabled()
                    .overlay(RoundedRectangle(cornerRadius:8).stroke(ice.opacity(0.5)))
                    .accessibilityLabel("Напряжения блоков с первого по семнадцатый")
                    .onChange(of:input){value in
                        current=nil;issue=nil;savedID=nil;saveFailed=false
                        if value.isEmpty {note=""}
                    }
                HStack {
                    Button(previous == nil ? "Рассчитать" : "Сравнить"){calculate()}
                        .buttonStyle(.borderedProminent).disabled(input.isEmpty)
                    Button("Очистить"){input="";editing=false}.buttonStyle(.bordered)
                }
                if let message=issue {Text(message).foregroundStyle(.orange)}
                if let snapshot=current {savePanel(snapshot);details(snapshot)}
                Text("В историю попадают сохранённые и импортированные замеры. Дата и время соответствуют моменту сохранения. Заметки входят в отчёты из истории.").font(.caption).foregroundStyle(.secondary)
            }.padding()
        }.navigationTitle("Замеры ВВБ").navigationBarTitleDisplayMode(.inline)
    }

    private func details(_ snapshot:BatterySnapshot)->some View {
        VStack(alignment:.leading,spacing:12) {
            Text("Разброс · \(snapshot.spread) мВ").font(.title2.bold())
            Text("Среднее · "+number(snapshot.mean/1000,3)+" В")
            if snapshot.spread==0 {
                Text("Все значения одинаковые")
            } else {
                Text("Минимум · "+number(Double(snapshot.low)/1000,3)+" В · № "+snapshot.positions(snapshot.low))
                Text("Максимум · "+number(Double(snapshot.high)/1000,3)+" В · № "+snapshot.positions(snapshot.high))
            }
            Text("Разброс сам по себе не определяет состояние батареи.").font(.footnote).foregroundStyle(.secondary)
            Divider()
            Text(previous == nil ? "Отклонение от среднего" : "Изменение с первого замера").font(.subheadline.bold())
            ForEach(snapshot.millivolts.indices,id:\.self){ i in
                blockRow(snapshot,i)
            }
            if previous==nil {
                Button("Сравнить со вторым замером"){
                    previous=snapshot
                    current=nil
                    input=""
                    editing=true
                }.buttonStyle(.bordered)
            }
            ShareLink(item:snapshot.report(previous:previous)){
                Label("Поделиться отчётом",systemImage:"square.and.arrow.up")
            }
        }.panel()
    }

    private func blockRow(_ snapshot:BatterySnapshot,_ index:Int)->some View {
        let mv=snapshot.millivolts[index]
        let delta=previous.map{mv-$0.millivolts[index]} ?? Int((Double(mv)-snapshot.mean).rounded())
        return HStack {
            Text(String(format:"№%02d",index+1)).foregroundStyle(.secondary)
            Spacer()
            Text(number(Double(mv)/1000,3)+" В")
            Spacer()
            Text(String(format:"%+d мВ",delta)).foregroundStyle(ice)
        }.font(.subheadline.monospacedDigit())
    }
}

private struct NXDriveCard:View {
    let scan:NXDriveSnapshot
    private func explanation(_ name:String)->String {
        if name.contains("обороты") {
            return "Скорость вращения электромашины. Знак отражает направление вращения по соглашению ЭБУ. Сравнивай с режимом движения и моментом, а не с оборотами ДВС."
        }
        if name.contains("момент") {
            return "Крутящий момент электромашины. Формула декодирования пока не подтверждена: даже большое значение может быть ошибкой расшифровки. Сначала сравни с Techstream, затем оцени нагрузку и коды ошибок."
        }
        if name.contains("Помпа") {
            return "Расшифрованная скорость помпы. Нулевое значение само по себе не доказывает отказ. При предупреждении о перегреве проверь систему охлаждения в сервисе."
        }
        if name.contains("вентилятора") {
            return "Запрошенная ступень охлаждения, не фактические обороты. При устойчивом нагреве проверь доступность воздухозаборника и работу вентилятора в сервисе."
        }
        return "Температурный параметр. Сравнивай при сходной нагрузке и температуре окружающей среды. При предупреждении о перегреве безопасно остановись; не вскрывай высоковольтные узлы."
    }
    var body:some View {
        VStack(alignment:.leading,spacing:10) {
            Text(scan.group.rawValue).font(.headline).foregroundStyle(ice)
            if let time=scan.captured {
                Text("Снимок · "+time.formatted(date:.abbreviated,time:.standard))
                    .font(.caption).foregroundStyle(.secondary)
            }
            ForEach(scan.fields.indices,id:\.self){ i in
                DisclosureGroup {
                    Text(explanation(scan.fields[i].name)).font(.footnote)
                    Text("Экспериментальная расшифровка; нормативный диапазон не подтверждён.").font(.caption).foregroundStyle(.secondary)
                } label: {
                    HStack {
                        Text(scan.fields[i].name)
                        Spacer()
                        Text(scan.fields[i].value).monospacedDigit().layoutPriority(1)
                    }.font(.subheadline)
                }
            }
            if scan.group == .motors {
                Text("Момент MG1/MG2: формула не подтверждена. Не использовать для оценки исправности.").font(.caption).foregroundStyle(.orange)
            }
            if scan.group == .cooling {
                Text("Режим вентилятора показывает ступень управления. Фактические обороты вентилятора неизвестны.").font(.caption)
            }
            DisclosureGroup("Что означают показания и что проверить"){
                switch scan.group {
                case .motors:
                    Text("MG1 запускает ДВС и участвует в генерации. MG2 создаёт тягу и рекуперирует энергию. Отрицательные обороты или момент сами по себе не являются неисправностью.")
                    Text("При повторяющихся отклонениях сравни обороты, момент, температуру и режим движения; проверь коды гибридной системы и охлаждение в сервисе.")
                case .inverter:
                    Text("Инвертор управляет электромоторами. Помпа обеспечивает циркуляцию охлаждающей жидкости. При предупреждении о перегреве безопасно остановись.")
                    Text("После остывания проверь уровень жидкости по руководству и видимые утечки. Работу помпы и температурные датчики проверь в сервисе. Не вскрывай высоковольтные узлы.")
                case .cooling:
                    Text("Techstream на NX 300h показывает TB1–TB6 и два канала Cooling Fan Mode/Frequency. Текущий экспериментальный опрос не покрывает все каналы. Ступень вентилятора — команда управления, а не измеренные обороты.")
                    Text("При устойчивом нагреве проверь доступность воздухозаборника, доступный фильтр и работу вентилятора. Сравни температуры при одинаковой нагрузке.")
                }
                Text("Числовые пороги пока не подтверждены для этого ЭБУ.").foregroundStyle(.secondary)
            }.font(.footnote)
            DisclosureGroup("Ответы ЭБУ 7EA"){
                Text(scan.responses.joined(separator:"\n"))
                    .font(.caption.monospaced()).textSelection(.enabled)
            }
            ShareLink(item:scan.report){
                Label("Поделиться снимком и ответами",systemImage:"square.and.arrow.up")
            }
        }.panel()
    }
}

private struct HybridBlockDetail:View {
    let index:Int
    let volts:[Double]
    let demo:Bool
    var body:some View {
        let average=volts.reduce(0,+)/Double(max(1,volts.count))
        let value=volts[index]
        VStack(alignment:.leading,spacing:12){
            Text("Блок "+String(index+1)).font(.title2.bold())
            Text(number(value,3)+" В").font(.largeTitle.bold().monospacedDigit())
            Text("Среднее по блокам: "+number(average,3)+" В")
            Text("Отклонение от среднего: "+String(format:"%+.3f В",value-average))
            Chart {
                ForEach(volts.indices,id:\.self){i in
                    BarMark(x:.value("Блок",String(i+1)),y:.value("Напряжение",volts[i])).foregroundStyle(i==index ? Color.orange : Color.mint)
                }
                RuleMark(y:.value("Среднее",average)).foregroundStyle(Color.gray)
            }.frame(height:180)
            Text(demo ? "Условные демонстрационные значения." : "Экспериментальная расшифровка; требуется сверка с Techstream.").font(.caption).foregroundStyle(.secondary)
            Text("Что проверить").font(.headline)
            Text("Сравни этот блок с остальными при одинаковом токе, заряде и температуре. Повторяющееся отклонение под нагрузкой требует диагностики. Один снимок не определяет ресурс или неисправность.")
            Text("Не вскрывай высоковольтную батарею самостоятельно.").font(.footnote)
        }.padding(.vertical,8)
    }
}

private struct HybridOwnerGuide:View {
    var body:some View {
        VStack(alignment:.leading,spacing:12){
            Label("Гибрид простыми словами",systemImage:"book").font(.headline)
            DisclosureGroup("SOC · заряд батареи"){
                Text("Текущий заряд ВВБ, не остаточный ресурс. Гибрид оставляет резерв сверху и снизу. Колебания заряда при разгоне и рекуперации ожидаемы. При необычно быстрых колебаниях сравни ток, напряжения блоков и температуру.")
            }
            DisclosureGroup("Разброс напряжений блоков"){
                Text("Разница между максимальным и минимальным напряжением. Сравнивай при близком SOC, температуре и токе. Повторяющийся провал одного блока под нагрузкой требует проверки; одиночный снимок не доказывает износ. Сверь замеры с Techstream.")
            }
            DisclosureGroup("Температура и охлаждение ВВБ"){
                Text("Датчики измеряют температуру в разных зонах. При устойчивом нагреве или разнице температур проверь доступность воздухозаборника, загрязнение доступного фильтра и работу вентилятора в сервисе. Не вскрывай ВВБ.")
            }
            DisclosureGroup("Ток батареи и рекуперация"){
                Text("Ток меняется при разгоне, зарядке и торможении. Направление знака зависит от соглашения ЭБУ; до сверки с Techstream не определяем зарядку по знаку автоматически.")
            }
            DisclosureGroup("MG1, MG2 и инвертор"){
                Text("MG1 участвует в запуске ДВС и генерации; MG2 обеспечивает тягу и рекуперацию. Обороты, момент и температура зависят от режима. При предупреждениях проверь коды, охлаждение и данные Techstream. Не работай с высоковольтными цепями самостоятельно.")
            }
            DisclosureGroup("Delta SOC · неоднородность заряда"){
                Text("Параметр ЭБУ, связанный с различием оценок заряда батареи. Не равен изменению общего SOC за поездку и не является процентом износа. На контрольном снимке Techstream от 12.10.2026 значение 0,0 %. Формула и диагностические пороги пока не подтверждены.")
            }
            DisclosureGroup("Внутреннее сопротивление R01–R17"){
                Text("Оценка сопротивления каждого блока, выраженная в омах или миллиомах. Сравнивай блоки при близких температуре и заряде. На контрольном снимке Techstream значения 28–29 мОм; это пример измерения, а не заводская норма. Устойчивый выброс требует проверки напряжений под нагрузкой в сервисе.")
            }
            DisclosureGroup("Лимиты мощности зарядки и разрядки"){
                Text("Charge Control Value и Discharge Control Value показывают ограничения мощности, а не фактическую мощность батареи. На контрольном снимке −27 и +25,5 кВт соответственно. Ограничения могут меняться с температурой и SOC.")
            }
            DisclosureGroup("Дополнительные параметры NX 300h"){
                Text("Techstream показывает шесть температур TB1–TB6, два канала вентилятора, 17 сопротивлений и Delta SOC. Автоматическое считывание дополнительных каналов пока не реализовано: нужны подтверждённые запросы и формулы.")
            }
            DisclosureGroup("SOH · ресурс батареи"){
                Text("Достоверный процент остаточного ресурса пока не рассчитывается. Для оценки нужны повторяемые замеры под контролируемой нагрузкой, температура, ток и данные о ёмкости. SOC не является SOH.")
            }
        }.font(.subheadline).panel()
    }
}

private struct NXHybridPanel:View {
    @ObservedObject var reader:Reader

    private var accessNote:String {
        if reader.moduleRequest != nil {return "Идёт опрос дополнительного ЭБУ."}
        if reader.lab {return "В Test Lab физические запросы отключены."}
        if !reader.ready {return "Для поиска ЭБУ подключи ELM327 напрямую по BLE или Wi-Fi. Требуется CAN 11 бит, 500 кбит/с."}
        if reader.identifiedModel==nil {return "Профиль NX 300h по VIN не подтверждён. Опрос ВВБ недоступен."}
        return "ЭБУ 7EA не ответил на запрос поддерживаемых параметров."
    }

    private func snapshot(_ scan:NXBatteryScan)->some View {
        VStack(alignment:.leading,spacing:10) {
            if let time=scan.captured {
                Text("Снимок · "+time.formatted(date:.abbreviated,time:.standard)).font(.caption)
            }
            if let soc=scan.soc {Text("SOC · заряд "+number(soc,1)+" %").font(.title.bold())}
            if let amps=scan.amps {Text("Ток ВВБ · "+number(amps,2)+" А")}
            DisclosureGroup("Полнота диагностики ВВБ") {
                VStack(alignment:.leading,spacing:8) {
                    Text("Запросы: "+scan.responseProgress).font(.caption)
                    ProgressView(value:Double(scan.rawResponses.count),total:Double(NXBatteryScan.requestCount))
                    Text("Напряжения блоков: \(scan.volts.count) / 17").font(.caption)
                    ProgressView(value:Double(scan.volts.count),total:17)
                    Text("Температурные значения: \(scan.temperatures.count) / 6").font(.caption)
                    ProgressView(value:Double(scan.temperatures.count),total:6)
                    Text("Внутреннее сопротивление: 0 / 17").font(.caption)
                    ProgressView(value:0.0,total:17)
                    Text("Delta SOC: не считывается").font(.caption)
                    Text("Полный ответ на текущие запросы не означает полную диагностику батареи или подтверждение формул.").font(.caption).foregroundStyle(.secondary)
                }
            }
            Text("SOH · ресурс: не определён").font(.caption).foregroundStyle(.secondary)
            DisclosureGroup("Расширенные параметры ВВБ") {
                ForEach(["Delta SOC","Сопротивления R01–R17","Лимит зарядки","Лимит разрядки","Вентилятор 1/2 · частота"],id:\.self){name in
                    HStack {
                        Text(name)
                        Spacer()
                        Text("Не считывается").foregroundStyle(.secondary)
                    }.font(.caption)
                }
                Text("Параметры доступны в Techstream, но запросы и формулы для NX Control ещё не подтверждены. Отсутствие данных не означает нулевое значение или исправность.").font(.caption).foregroundStyle(.secondary)
            }

            if scan.soc == nil {Text("SOC: данные не получены").font(.caption).foregroundStyle(.secondary)}
            if scan.amps == nil {Text("Ток ВВБ: данные не получены").font(.caption).foregroundStyle(.secondary)}
            Text("Блоки напряжения: \(scan.volts.count) из 17").font(.subheadline)
            if scan.volts.count != 17 {
                Label("Неполный набор блоков. Разброс не характеризует всю батарею.",systemImage:"exclamationmark.triangle").font(.caption).foregroundStyle(.orange)
            }
            Text("Температурные значения экспериментального опроса: \(scan.temperatures.count) из 6 (Techstream)").font(.subheadline)
            if scan.temperatures.count != 6 {Text("Techstream показывает TB1–TB6. Текущий декодер получает только три значения; соответствие номерам датчиков не подтверждено.").font(.caption).foregroundStyle(.orange)}
            ForEach(scan.temperatures.indices,id:\.self){ i in
                Text("Температура \(i+1) (эксп.) · "+number(scan.temperatures[i],1)+" °C")
            }
            Divider()
            if scan.volts.count == 17,scan.volts.allSatisfy({$0.isFinite && $0 > 0}),let low=scan.volts.min(),let high=scan.volts.max() {
                Text("Разброс · "+number((high-low)*1000)+" мВ").font(.headline)
                Text("Сумма блоков · "+number(scan.volts.reduce(0,+),2)+" В")
                if scan.volts.count==17,let lowIndex=scan.volts.firstIndex(of:low),let highIndex=scan.volts.firstIndex(of:high) {
                    Text("Минимум: блок "+String(lowIndex+1)+" · максимум: блок "+String(highIndex+1)).font(.caption)
                }
                Text("Разброс зависит от тока и температуры. Без сверки формул и повторных замеров оценка состояния недоступна.").font(.footnote).foregroundStyle(.secondary)
            }
            if scan.volts.count != 17 || !scan.volts.allSatisfy({$0.isFinite && $0 > 0}) {
                Text("Суммарное напряжение и разброс недоступны: требуется полный корректный набор блоков.").font(.caption).foregroundStyle(.orange)
            }
            ForEach(scan.volts.indices,id:\.self){ i in
                DisclosureGroup {
                    HybridBlockDetail(index:i,volts:scan.volts,demo:false)
                } label: {
                    HStack {
                        Text(String(format:"Блок %02d",i+1))
                        Spacer()
                        Text(number(scan.volts[i],3)+" В")
                    }.font(.subheadline.monospacedDigit())
                }
            }
            if let duration=scan.acquisitionDuration {
                Text("Интервал получения параметров: "+number(duration,1)+" с").font(.caption)
            }
            Text("Параметры считаны последовательно. Снимок не обновляется автоматически.").font(.caption)
            DisclosureGroup("Сырые ответы ЭБУ для сверки с Techstream") {
                Text(scan.rawResponses.joined(separator:"\n")).font(.caption.monospaced()).textSelection(.enabled)
                Text("Это принятые полезные нагрузки ответов, без транспортных заголовков. Они не подтверждают правильность формул.").font(.caption).foregroundStyle(.secondary)
            }
            if scan.complete {
                ShareLink(item:scan.summary){Label("Поделиться снимком и ответами ЭБУ",systemImage:"square.and.arrow.up")}
            }
        }.panel()
    }
    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            Label("Гибридная система · 7EA",systemImage:"bolt.fill").font(.headline).foregroundStyle(ice)
            Text("Экспериментальный профиль. Формулы для NX 300h ещё не сверены с Techstream. Не используй эти показания для оценки исправности автомобиля.").font(.footnote).foregroundStyle(.orange)
            if reader.checking {
                Text(reader.checkLabel).font(.subheadline)
                Button("Остановить проверку"){reader.cancelCheck()}.disabled(reader.cancelling)
            } else if reader.canReadHybrid || reader.hybridBusy {
                Text("Разовые замеры · только чтение").font(.headline)
                Button("Считать коды и параметры ВВБ"){
                    reader.readHybrid()
                }.buttonStyle(.borderedProminent).disabled(reader.hybridBusy)
                ForEach(NXDriveGroup.allCases,id:\.self){group in
                    Button {
                        reader.readDrive(group)
                    } label: {
                        Label(group.rawValue,systemImage:"waveform.path.ecg")
                            .frame(maxWidth:.infinity,alignment:.leading)
                    }.buttonStyle(.bordered).disabled(reader.hybridBusy)
                }
                Text("Каждый снимок имеет своё время. Показания обновляются по нажатию.").font(.caption).foregroundStyle(.secondary)
            } else {Text(accessNote).font(.footnote)}
            if !reader.hybridStatus.isEmpty {Text(reader.hybridStatus).font(.subheadline)}
            ForEach(NXDriveGroup.allCases,id:\.self){group in
                if let scan=reader.driveSamples[group] {NXDriveCard(scan:scan)}
            }
            if !reader.hybridCodes.isEmpty {
                Text("Сохранённые коды 7EA · режим 03").font(.headline)
                Text(reader.hybridCodes)
            }
            if let sample=reader.hybridSample {snapshot(sample)}
        }
    }
}

private struct NXModuleSection:View {
    @ObservedObject var reader:Reader

    private func result(_ scan:NXModuleScan)->some View {
        VStack(alignment:.leading,spacing:8) {
            if let time=scan.captured {
                Text(time.formatted(date:.abbreviated,time:.standard)).font(.caption).foregroundStyle(.secondary)
            }
            if scan.module == .tpms {
                Text("Номера датчиков не привязаны к колёсам. Прочерк означает отсутствие достоверного значения. Проверь давление манометром.").font(.footnote).foregroundStyle(.orange)
            }
            ForEach(scan.details.indices,id:\.self){ i in
                Text(scan.details[i]).font(.subheadline.monospacedDigit())
            }
            if !scan.replies.isEmpty {
                DisclosureGroup("Ответы ЭБУ"){
                    Text(scan.replies.joined(separator:"\n")).font(.caption.monospaced()).textSelection(.enabled)
                }
            }
            ShareLink(item:scan.report){
                Label("Поделиться отчётом",systemImage:"square.and.arrow.up")
            }.buttonStyle(.borderless)
        }
    }

    var body:some View {
        Section("Дополнительные ЭБУ · NX 300h") {
            Text("Экспериментальный опрос. Поддержка запросов зависит от блока. Отсутствие кодов не подтверждает исправность систем.").font(.footnote).foregroundStyle(.orange)
            if reader.checking {Text("Идёт комплексная проверка.")}
            else if let target=reader.moduleRequest {
                ProgressView("Чтение · "+target.rawValue)
            } else if reader.hybridBusy {
                Text("Дождись завершения опроса гибридной системы.")
            } else if !reader.canReadModule {
                Text("Требуется прямое подключение BLE или Wi-Fi, CAN 11/500 и распознавание NX 300h по VIN.").font(.footnote)
            }
            ForEach(NXModule.allCases,id:\.self){ target in
                VStack(alignment:.leading,spacing:10) {
                    Button {
                        reader.readModule(target)
                    } label: {
                        HStack {
                            Text(target.rawValue).bold()
                            Spacer()
                            Text(target == .tpms ? "Датчики и коды" : "Читать коды").font(.footnote)
                        }
                    }.buttonStyle(.borderless).disabled(reader.checking || !reader.canReadModule)
                    if let scan=reader.moduleReports[target] {result(scan)}
                }
            }
        }
    }
}

private struct NXCodeLookup:View {
    @Binding var query:String
    @State private var group:Glossary.Group = .all

    private func card(_ code:String)->some View {
        VStack(alignment:.leading,spacing:7){
            Text(code).bold().foregroundStyle(ice)
            Text(Glossary.entries[code] ?? "").font(.subheadline)
            if let note=Glossary.notes[code] {
                Text(note.hint).font(.footnote).foregroundStyle(.secondary)
                ShareLink(item:"NX Control · справочник\n"+code+" · "+note.title+"\n"+note.hint){
                    Label("Поделиться расшифровкой",systemImage:"square.and.arrow.up")
                }.buttonStyle(.borderless)
            }
        }.padding(.vertical,4)
    }
    var body:some View {
        let keys=Glossary.matches(query,group:group)
        Section("Справочник · \(Glossary.entries.count) кодов"){
            TextField("Код или слово, например C2121/21",text:$query)
                .textInputAutocapitalization(.characters).autocorrectionDisabled()
            Picker("Система",selection:$group){
                ForEach(Glossary.Group.allCases,id:\.self){option in
                    Text(option.rawValue).tag(option)
                }
            }.pickerStyle(.segmented)
            if group == .gate {
                Text("Коды двери из справочника можно ввести вручную. Опрос основного кузовного блока не охватывает все коды отдельного блока багажника.").font(.footnote)
            }
            if group == .tires {
                Text("Номер датчика — запись в памяти TPMS. Давление проверяй манометром.").font(.footnote)
            }
            if keys.isEmpty {
                Text(group == .all ? "Совпадений нет" : "В этой группе нет совпадений. Выбери «Все».")
            } else if keys.count<=3 {
                ForEach(keys,id:\.self){code in card(code)}
            } else {
                DisclosureGroup("Показать совпадения · \(keys.count)"){
                    ForEach(keys,id:\.self){code in card(code)}
                }
            }
        }
    }
}

private struct SessionPDF:FileDocument {
    static var readableContentTypes:[UTType] {[.pdf]}
    let data:Data
    init(configuration:ReadConfiguration)throws {
        guard let bytes=configuration.file.regularFileContents else{throw CocoaError(.fileReadCorruptFile)}
        data=bytes
    }
    func fileWrapper(configuration:WriteConfiguration)throws->FileWrapper {
        FileWrapper(regularFileWithContents:data)
    }
    init(report:DiagnosticReport){
        let page=CGRect(x:0,y:0,width:595,height:842)
        data=UIGraphicsPDFRenderer(bounds:page).pdfData{ ctx in
            var y:CGFloat=0
            var count=0
            let dark=UIColor(red:0.06,green:0.1,blue:0.16,alpha:1)
            let accent=UIColor(red:0.72,green:0.09,blue:0.15,alpha:1)
            func draw(_ line:String,_ x:CGFloat,_ top:CGFloat,_ font:UIFont,_ color:UIColor){
                (line as NSString).draw(at:CGPoint(x:x,y:top),withAttributes:[.font:font,.foregroundColor:color])
            }
            func newPage(){
                count+=1
                ctx.beginPage()
                ctx.cgContext.setFillColor(dark.cgColor)
                ctx.cgContext.fill(CGRect(x:0,y:0,width:595,height:66))
                ctx.cgContext.setFillColor(accent.cgColor)
                ctx.cgContext.fill(CGRect(x:0,y:66,width:595,height:4))
                draw("NX  CONTROL   /   ДИАГНОСТИКА",36,22,.boldSystemFont(ofSize:16),.white)
                draw(report.date.formatted(date:.abbreviated,time:.standard),36,808,.systemFont(ofSize:10),dark)
                draw("Стр. \(count)",505,808,.systemFont(ofSize:10),dark)
                y=90
            }
            func paragraph(_ value:String,_ heading:Bool=false){
                let font=heading ? UIFont.boldSystemFont(ofSize:13) : UIFont.systemFont(ofSize:11)
                let style=NSMutableParagraphStyle()
                style.lineBreakMode = .byCharWrapping
                let attrs:[NSAttributedString.Key:Any]=[.font:font,.foregroundColor:heading ? accent : dark,.paragraphStyle:style]
                for line in value.components(separatedBy:"\n") {
                    let s=line as NSString
                    let size=s.boundingRect(with:CGSize(width:523,height:10000),options:[.usesLineFragmentOrigin,.usesFontLeading],attributes:attrs,context:nil)
                    let h=ceil(size.height)+3
                    if y+h+(heading ? 24 : 0)>787 {newPage()}
                    s.draw(with:CGRect(x:36,y:y,width:523,height:h),options:[.usesLineFragmentOrigin,.usesFontLeading],attributes:attrs,context:nil)
                    y+=h
                }
            }
            newPage()
            paragraph(report.model+" · "+report.coverage,true)
            paragraph(report.context)
            y+=7
            paragraph(DiagnosticReport.disclaimer)
            for item in report.items {
                y+=10
                paragraph(item.title+" · "+item.state.rawValue,true)
                if !item.body.isEmpty {paragraph(item.body)}
            }
        }
    }
}

private struct SessionReportView:View {
    let report:DiagnosticReport
    @Environment(\.dismiss) private var dismiss
    @State private var document:SessionPDF?
    @State private var saving=false
    @State private var message=""
    var body:some View {
        NavigationStack {
            List {
                Section {
                    Text(report.model).font(.title2.bold())
                    Text(report.date.formatted(date:.abbreviated,time:.standard))
                    Text(report.coverage).font(.headline).foregroundStyle(ice)
                    Text(report.context).font(.subheadline)
                    Text(DiagnosticReport.disclaimer).font(.footnote).foregroundStyle(.secondary)
                    Button {
                        document=SessionPDF(report:report)
                        saving=true
                    } label:{Label("Сохранить PDF",systemImage:"doc.richtext")}
                    ShareLink(item:report.text){Label("Поделиться текстом",systemImage:"square.and.arrow.up")}
                    if !message.isEmpty {Text(message).font(.footnote)}
                }
                ForEach(report.items){item in
                    Section(item.title) {
                        Text(item.state.rawValue).font(.subheadline.bold())
                            .foregroundStyle(item.state == .received ? ice : item.state == .skipped ? Color.gray : Color.orange)
                        if !item.body.isEmpty {Text(item.body).font(.footnote.monospacedDigit()).textSelection(.enabled)}
                    }
                }
            }.navigationTitle("Отчёт за сеанс").navigationBarTitleDisplayMode(.inline)
            .toolbar{ToolbarItem(placement:.confirmationAction){Button("Готово"){dismiss()}}}
            .fileExporter(isPresented:$saving,document:document,contentType:.pdf,defaultFilename:"NX-Control-\(Int(report.date.timeIntervalSince1970))"){ result in
                switch result {
                case .success:message="PDF сохранён"
                case .failure(let error):message=error.localizedDescription
                }
            }
        }
    }
}

private struct NXPreference:Identifiable {
    enum Route:String {
        case menu="Remote Touch", dash="Приборная панель", service="Сервис"
        var guide:String {
            switch self {
            case .menu:return "Remote Touch → MENU → Setup → Vehicle. Найди соответствующий раздел настроек автомобиля."
            case .dash:return "На многофункциональном дисплее приборной панели открой настройки электропривода багажника."
            case .service:return "Уточни доступность параметра в сервисе по комплектации и версии блока. Передай мастеру сохранённый план."
            }
        }
    }
    let id:String
    let category:String
    let name:String
    let route:Route
    let choices:[String]
    let detail:String
    init(_ id:String,_ category:String,_ name:String,_ route:Route,_ detail:String,_ choices:[String]=["Включено","Выключено"]){
        self.id=id;self.category=category;self.name=name
        self.route=route;self.choices=choices;self.detail=detail
    }
    static let categories=["Багажник","Стёкла и люк","Освещение","Климат"]
    static let catalog:[NXPreference]=[
        .init("gate.power","Багажник","Электропривод двери",.dash,"При наличии электропривода. Если блок недоступен по CAN, сначала выясни причину потери связи U0230."),
        .init("gate.height","Багажник","Высота открытия",.menu,"Для систем с пятью положениями. Учитывай высоту потолка парковки.",["1","2","3","4","5"]),
        .init("gate.switch","Багажник","Наружная кнопка открытия",.service,"Условие открытия двери при наличии электронного ключа рядом. Не относится к кнопке в салоне.",["Допуск при запертых дверях","Только после отпирания"]),
        .init("glass.remote","Стёкла и люк","Открытие окон с брелока",.service,"Связывает открытие стёкол с дистанционным отпиранием."),
        .init("glass.key","Стёкла и люк","Управление окнами механическим ключом",.service,"Управление стеклоподъёмниками через личинку замка."),
        .init("roof.remote","Стёкла и люк","Открытие люка с брелока",.service,"Только при наличии люка. Возможность подъёма или сдвига зависит от исполнения."),
        .init("roof.key","Стёкла и люк","Управление люком механическим ключом",.service,"Только для автомобилей с совместимым люком."),
        .init("light.inside","Освещение","Задержка выключения света в салоне",.menu,"Время до автоматического выключения салонного света.",["Без задержки","7,5 с","15 с","30 с"]),
        .init("light.outside","Освещение","Задержка наружной подсветки",.menu,"Относится к подсветке автомобиля, отдельно от фар.",["Без задержки","7,5 с","15 с","30 с"]),
        .init("air.auto","Климат","Автоматическая рециркуляция",.menu,"Выбор режима забора воздуха при нажатии AUTO."),
        .init("air.ac","Климат","Автоматическое включение A/C",.menu,"Управление кондиционером при включении AUTO."),
        .init("air.eco","Климат","Ограничение климата в ECO",.service,"Снижение интенсивности обогрева и охлаждения в экономичном режиме.")
    ]
}

private struct NXCustomizationLab:View {
    enum Scenario:String,CaseIterable {
        case success="Успешная запись", rejected="Отказ ЭБУ", lost="Обрыв после записи", mismatch="Несовпадение при чтении"
    }
    @AppStorage("NX.virtual.transaction.v1") private var snapshot=Data()
    @AppStorage("NX.virtual.lastBackup.v1") private var lastBackup=Data()
    @State private var storageBlocked=false
    @State private var loaded=false
    @State private var scenario:Scenario = .success
    @State private var voltage=13.8
    @State private var stationary=true
    @State private var park=true
    @State private var parkingBrake=true
    @State private var fresh=true
    private var conditionFailures:[String] {
        var reasons=[String]()
        if !voltage.isFinite || !(12.0...15.5).contains(voltage){reasons.append("Напряжение вне диапазона 12–15,5 В")}
        if !stationary {reasons.append("Автомобиль движется")}
        if !park {reasons.append("Селектор не в положении P")}
        if !parkingBrake {reasons.append("Стояночный тормоз не включён")}
        if !fresh {reasons.append("Показания устарели")}
        return reasons
    }
    private var conditions:SafetyGuard.WriteGuard.Conditions {
        .init(voltage:voltage,speed:stationary ? 0 : 5,park:park,parkingBrake:parkingBrake,age:fresh ? 0 : 3)
    }
    @State private var current="Выключено"
    @State private var guardState=SafetyGuard.WriteGuard()
    @State private var restoreConfirm=false
    private var backup:String? {guardState.original}
    private var uncertain:Bool {guardState.phase == .uncertain}
    @State private var events=[String]()
    @State private var confirm=false
    private func run(){
        guard loaded,!storageBlocked,backup==nil,!uncertain,snapshot.isEmpty,conditions.satisfied else{return}
        guard guardState.prepare(parameter:"virtual.window",original:current,target:"Включено",allowed:["Включено","Выключено"]),
              guardState.authorize(confirmed:true),guardState.consume() else{return}
        guard let data=guardState.virtualSnapshot(current:current) else{storageBlocked=true;return}
        lastBackup=data
        snapshot=data
        events=["Виртуальное чтение: "+current,"Исходное значение сохранено в локальном хранилище симулятора"]
        switch scenario {
        case .success:
            current="Включено"
            guardState.verify(current,acknowledged:true)
            events += ["Запись подтверждена","Повторное чтение: "+current]
        case .rejected:
            guardState.verify(current,acknowledged:false)
            events += ["ЭБУ отклонил запись","Повторное чтение: "+current]
        case .lost:
            current="Включено"
            guardState.interrupted()
            events += ["Связь потеряна после запроса","Результат неизвестен. Повторная запись запрещена."]
        case .mismatch:
            guardState.verify(current,acknowledged:true)
            events += ["Получено подтверждение записи","Повторное чтение не совпало с целью: "+current]
        }
        if let data=guardState.virtualSnapshot(current:current){snapshot=data}
        else {storageBlocked=true}
    }
    var body:some View {
        Form {
            Section("Изолированный симулятор"){
                Text("Только виртуальные значения. Нет подключения к Reader, Bluetooth, Wi-Fi или ЭБУ.")
                if storageBlocked {Text("Снимок повреждён. Симуляция заблокирована.").foregroundStyle(.orange)}
                Picker("Сценарий",selection:$scenario){
                    ForEach(Scenario.allCases,id:\.self){Text($0.rawValue).tag($0)}
                }.disabled(backup != nil)
                Text("Виртуальная настройка: открытие окон с брелока")
                Text("Текущее значение: "+(uncertain ? "Неизвестно" : current))
                Button("Имитировать включение"){confirm=true}.disabled(!loaded || storageBlocked || backup != nil || uncertain || !conditions.satisfied)
            }
            Section("Виртуальные условия безопасности"){
                Text("Напряжение: \(voltage,specifier:"%.1f") В")
                Slider(value:$voltage,in:10...16,step:0.1)
                Toggle("Автомобиль неподвижен",isOn:$stationary)
                Toggle("Селектор в P",isOn:$park)
                Toggle("Стояночный тормоз",isOn:$parkingBrake)
                Toggle("Свежие показания",isOn:$fresh)
                Label(conditions.satisfied ? "Условия выполнены" : "Изменение заблокировано",systemImage:conditions.satisfied ? "checkmark.shield" : "lock.shield")
                ForEach(conditionFailures,id:\.self){reason in
                    Label(reason,systemImage:"exclamationmark.circle").foregroundStyle(.orange)
                }
                Text("Это условия симулятора, а не подтверждение готовности реального автомобиля.").font(.caption).foregroundStyle(.secondary)
            }
            if !lastBackup.isEmpty {
                Section("Последняя резервная копия"){
                    if let archived=SafetyGuard.WriteGuard.recoverVirtual(lastBackup),let original=archived.0.original {
                        Text("Исходное виртуальное значение: "+original)
                        Text("Локальная копия последней операции. Не является резервной копией реального ЭБУ.")
                    } else {
                        Text("Резервная копия повреждена.").foregroundStyle(.orange)
                    }
                }
            }
            if backup != nil {
                Section("Восстановление"){
                    if uncertain {
                        Button("Имитировать восстановление связи и чтение"){
                            guardState.verify(current,acknowledged:false)
                            events.append("Связь восстановлена. Прочитано: "+current)
                        }
                    }
                    Button("Восстановить исходное значение"){
                        restoreConfirm=true
                    }.disabled(uncertain || storageBlocked || !conditions.satisfied)
                }
            }
            if !events.isEmpty {
                Section("Журнал"){
                    ForEach(Array(events.enumerated()),id:\.offset){entry in Text(entry.element)}
                    ShareLink(item:"NX Control · симуляция\n"+events.joined(separator:"\n")){Text("Экспорт журнала")}
                    Button("Очистить журнал"){events=[]}.disabled(backup != nil)
                }
            }
        }
        .onAppear {
            guard !loaded else{return}
            loaded=true
            if !snapshot.isEmpty {
                guard let restored=SafetyGuard.WriteGuard.recoverVirtual(snapshot) else{storageBlocked=true;return}
                guardState=restored.0
                current=restored.1
                events=["Восстановлена виртуальная транзакция. Требуется повторное чтение."]
            }
        }
        .navigationTitle("Test Lab · настройки")
        .alert("Восстановить виртуальное значение?",isPresented:$restoreConfirm){
            Button("Восстановить"){
                guard let original=backup,!uncertain,!storageBlocked,conditions.satisfied else{return}
                if current != original {
                    var recovery=SafetyGuard.WriteGuard()
                    guard recovery.prepare(parameter:"virtual.window",original:current,target:original,allowed:["Включено","Выключено"]),
                          recovery.authorize(confirmed:true),recovery.consume() else{return}
                    current=original
                    recovery.verify(current,acknowledged:true)
                    guard recovery.phase == .verified else{return}
                }
                events.append("Виртуальное восстановление. Повторное чтение: "+current)
                guardState=SafetyGuard.WriteGuard()
                snapshot=Data()
            }
            Button("Отмена",role:.cancel){}
        }
        .confirmationDialog("Имитировать изменение?",isPresented:$confirm,titleVisibility:.visible){
            Button("Подтвердить симуляцию"){run()}
            Button("Отмена",role:.cancel){}
        }
    }
}

private struct NXPreferencesView:View {
    @AppStorage("NX.preferences.plan.v1") private var stored=Data()
    @State private var search=""
    @State private var onlyPlan=false
    @State private var clearPlan=false
    private typealias Option=NXPreference
    private var values:[String:String]? {
        if stored.isEmpty {return [:]}
        guard stored.count<=32768,let map=try? JSONDecoder().decode([String:String].self,from:stored),
              map.count<=Option.catalog.count*2 else{return nil}
        for (key,value) in map {
            guard Option.catalog.contains(where:{item in
                (key=="from."+item.id || key=="to."+item.id) && item.choices.contains(value)
            }) else{return nil}
        }
        return map
    }
    private func selection(_ item:Option,_ prefix:String)->Binding<String>{
        let key=prefix+item.id
        return Binding(get:{
            guard let value=values?[key],item.choices.contains(value) else{return ""}
            return value
        },set:{ value in
            guard var map=values,value.isEmpty || item.choices.contains(value) else{return}
            map[key]=value.isEmpty ? nil : value
            if let data=try? JSONEncoder().encode(map){stored=data}
        })
    }
    private var planned:[Option] {
        Option.catalog.filter{item in
            let target=selection(item,"to.").wrappedValue
            return !target.isEmpty && target != selection(item,"from.").wrappedValue
        }
    }
    private var missingOriginals:Int {
        planned.filter{selection($0,"from.").wrappedValue.isEmpty}.count
    }
    private var recoverySummary:String {
        var lines=["NX Control · исходные настройки NX 300h","Ручная запись, не считана из ЭБУ. Не является автоматической резервной копией."]
        for item in Option.catalog {
            let original=selection(item,"from.").wrappedValue
            if !original.isEmpty {lines.append(item.name+" · "+original)}
        }
        return lines.joined(separator:"\n")
    }
    private var summary:String {
        var lines=["NX Control · NX 300h · план настроек","Значения указаны вручную. Совместимость и исходное состояние требуют проверки."]
        for item in planned {
            let from=selection(item,"from.").wrappedValue
            let to=selection(item,"to.").wrappedValue
            lines.append(item.name+" · "+item.route.rawValue)
            lines.append((from.isEmpty ? "Не указано" : from)+" → "+to)
        }
        return lines.joined(separator:"\n")
    }
    private func row(_ item:Option)->some View {
        let from=selection(item,"from.")
        let to=selection(item,"to.")
        return DisclosureGroup {
            Text(item.detail).font(.subheadline)
            Text(item.route.guide).font(.footnote).foregroundStyle(.secondary)
            Picker("Исходное",selection:from){
                Text("Не указано").tag("")
                ForEach(item.choices,id:\.self){Text($0).tag($0)}
            }
            Picker("Желаемое",selection:to){
                Text("Не менять").tag("")
                ForEach(item.choices,id:\.self){Text($0).tag($0)}
            }
            if !to.wrappedValue.isEmpty && from.wrappedValue==to.wrappedValue {
                Text("Значения совпадают. В план не включено.").font(.caption)
            }
        } label:{
            VStack(alignment:.leading,spacing:4){
                Text(item.name)
                Text(item.route.rawValue).font(.caption).foregroundStyle(ice)
                if !to.wrappedValue.isEmpty && from.wrappedValue != to.wrappedValue {
                    Text("В плане · "+to.wrappedValue).font(.caption.bold()).foregroundStyle(.mint)
                }
            }
        }
    }
    var body:some View {
        List {
            Section("NX 300h · 2015"){
                Text("План настроек на этом iPhone. Приложение не считывает и не изменяет настройки ЭБУ.").font(.subheadline)
                Text("Перед изменениями припаркуйся, выбери P и включи стояночный тормоз. Запиши исходные значения вручную.").font(.footnote)
                if values==nil {Text("Не удалось прочитать сохранённый план. Изменения заблокированы.").foregroundStyle(.orange)}
                Toggle("Только план · \(planned.count)",isOn:$onlyPlan)
                if Option.catalog.contains(where:{!selection($0,"from.").wrappedValue.isEmpty}) {
                    ShareLink(item:recoverySummary){Label("Экспорт исходных значений",systemImage:"archivebox")}
                }
                if !planned.isEmpty {
                    if missingOriginals>0 {
                        Text("Не указаны исходные значения: \(missingOriginals). Заполни их перед изменениями.").font(.footnote).foregroundStyle(.orange)
                    }
                    ShareLink(item:summary){Label("Поделиться планом",systemImage:"square.and.arrow.up")}
                    Button("Очистить желаемые значения",role:.destructive){clearPlan=true}
                }
            }
            ForEach(Option.categories,id:\.self){category in
                let rows=(onlyPlan ? planned : Option.catalog).filter{ item in
                    item.category==category && (search.isEmpty || [item.name,category,item.route.rawValue,item.detail].joined(separator:" ").localizedCaseInsensitiveContains(search))
                }
                if !rows.isEmpty {
                    Section(category){ForEach(rows){item in row(item)}}.disabled(values==nil)
                }
            }
            Section("Испытания"){
                NavigationLink("Симулятор изменения настроек"){NXCustomizationLab()}
            }
            Section("Запись в автомобиль"){
                Label("Заблокирована",systemImage:"lock.shield").foregroundStyle(.orange)
                Text("Нет подтверждённого профиля команд чтения и записи для конкретной версии ЭБУ. План и исходные значения хранятся только на телефоне.").font(.footnote)
            }
            Section("Применимость"){
                Text("Источник — руководство Lexus NX 300h OM78007U, раздел 9-2, США. На европейских автомобилях пункты меню и доступные значения могут отличаться.").font(.footnote)
            }
        }
        .navigationTitle("Скрытые функции")
        .searchable(text:$search,prompt:"Багажник, брелок, климат…")
        .confirmationDialog("Очистить план? Исходные значения сохранятся.",isPresented:$clearPlan,titleVisibility:.visible){
            Button("Очистить план",role:.destructive){
                guard let map=values,let data=try? JSONEncoder().encode(map.filter{!$0.key.hasPrefix("to.")}) else{return}
                stored=data
                onlyPlan=false
            }
            Button("Отмена",role:.cancel){}
        }
    }
}

struct Dashboard:View {
    @State private var displayedReport:DiagnosticReport?
    @Environment(\.scenePhase) private var dashboardPhase
    @ObservedObject var r:Reader
    @State private var adapter=false
    @State private var labPanel=false
    @State private var labScenario=0
    @State private var selected=12
    @State private var sensorDetail:Sensor?
    @State private var tab=0
    @State private var query=""
    private static let car:UIImage? = {
        guard let path=Bundle.main.path(forResource:"NX300h",ofType:"png") else{return nil}
        return UIImage(contentsOfFile:path)
    }()
    private var activeSensors:[Sensor] { r.sensors.isEmpty ? Array(Sensor.all.prefix(4)) : r.sensors }
    private var badge:some View {
        HStack {
            Circle().fill(r.demo ? Color.orange : r.ready ? .mint : .gray).frame(width:8,height:8)
            Text(r.status).font(.footnote.weight(.medium))
            Spacer()
            if r.active {Button(r.demo ? "Выйти" : r.lab ? "Завершить" : "Отключить"){r.stop()}.font(.footnote.bold())}
        }.padding(.horizontal).padding(.vertical,9).background(r.demo ? Color.orange.opacity(0.17) : ink)
    }
    var body:some View {
        VStack(spacing:0){
            badge
            TabView(selection:$tab){
                NavigationStack{home}.tabItem{Label("Обзор",systemImage:"car.fill")}.tag(0)
                NavigationStack{hybrid}.tabItem{Label("Гибрид",systemImage:"bolt.batteryblock.fill")}.tag(1)
                NavigationStack{diagnostics}.tabItem{Label("Ошибки",systemImage:"waveform.path.ecg")}.tag(2)
                NavigationStack{journal}.tabItem{Label("Поездки",systemImage:"clock.arrow.circlepath")}.tag(3)
                NavigationStack{NXPreferencesView()}.tabItem{Label("Настройки",systemImage:"slider.horizontal.3")}.tag(4)
            }
        }
        .onChange(of:r.checkReport?.id){ id in
            if id != nil && dashboardPhase == .active && !adapter && !labPanel {
                displayedReport=r.checkReport
            }
        }
        .sheet(item:$sensorDetail){sensor in
            NavigationStack {
                ScrollView {
                    VStack(alignment:.leading,spacing:16){
                        Text(r.data[sensor.id].map{number($0,1)+" "+sensor.unit} ?? "Нет данных").font(.largeTitle.bold().monospacedDigit())
                        Text(r.demo ? "Демонстрационные данные" : r.lab ? "Виртуальный ЭБУ" : "Показания ЭБУ").font(.caption).foregroundStyle(.secondary)
                        Text(sensor.explanation)
                        Divider()
                        Label("Норма и отклонения",systemImage:"gauge.with.dots.needle.33percent").font(.headline)
                        Text(sensor.interpretation)
                        Divider()
                        Label("Что проверить при отклонении",systemImage:"wrench.and.screwdriver").font(.headline)
                        Text(sensor.diagnosticChecks)
                        Text("Это возможные направления проверки, а не установленная неисправность.").font(.caption).foregroundStyle(.secondary)

                        if (6...9).contains(sensor.id) {
                            Text("Ориентиры, не заводские пороги Lexus").font(.caption).foregroundStyle(.secondary)
                            ForEach(["До ±5% · небольшая коррекция","5–10% по модулю · наблюдать","Более ±10% по модулю · проверить при устойчивом отклонении"],id:\.self){line in
                                Label(line,systemImage:"info.circle").font(.footnote)
                            }
                            if (r.data[12] ?? 0)==0 {
                                Text("ДВС остановлен или обороты неизвестны. Оценка коррекции недоступна.").font(.footnote).foregroundStyle(.orange)
                            }
                        }
                        Text("Автоматическая оценка не выполняется без подтверждения режима работы и заводских критериев.").font(.caption).foregroundStyle(.secondary)

                        let series=r.traces[sensor.id] ?? []
                        if series.count>1 {
                            Chart {ForEach(series.indices,id:\.self){i in LineMark(x:.value("Замер",i),y:.value(sensor.unit,series[i]))}}
                                .frame(height:200)
                            Text("Мин "+number(series.min() ?? 0,1)+" · Макс "+number(series.max() ?? 0,1))
                        }
                        Text("Один параметр сам по себе не подтверждает неисправность.").font(.footnote).foregroundStyle(.secondary)
                    }.padding()
                }.navigationTitle(sensor.name).toolbar{ToolbarItem(placement:.confirmationAction){Button("Готово"){sensorDetail=nil}}}
            }
        }
        .sheet(item:$displayedReport){report in SessionReportView(report:report)}
        .sheet(isPresented:$labPanel){
            NavigationStack {
                Form {
                    Section("Виртуальный адаптер · без автомобиля") {
                        Picker("Сценарий",selection:$labScenario){
                            ForEach(Array(Reader.labNames.enumerated()),id:\.offset){ item in Text(item.element).tag(item.offset) }
                        }
                        Button("Запустить испытание"){labPanel=false;r.startLab(labScenario)}.disabled(r.active)
                    }
                    Text("Используется реальное диагностическое ядро, но команды не передаются по Bluetooth или Wi-Fi.")
                }.navigationTitle("Test Lab").toolbar{ToolbarItem(placement:.confirmationAction){Button("Закрыть"){labPanel=false}}}
            }
        }
        .sheet(isPresented:$adapter){
            NavigationStack{
                ScrollView{LinkPanel(r:r).padding()}.navigationTitle("Адаптер").navigationBarTitleDisplayMode(.inline)
                    .toolbar{ToolbarItem(placement:.confirmationAction){Button("Готово"){adapter=false}}}
            }.presentationDetents([.medium,.large])
        }
        .onChange(of:r.ready){ ok in if ok {adapter=false;selected=r.sensors.first?.id ?? 12} }
        .onReceive(Timer.publish(every:1,on:.main,in:.common).autoconnect()){_ in r.advance()}
        .onChange(of:r.mode){_ in r.advance()}
    }
    private func instrument(_ id:Int,_ unit:String)->some View {
        VStack(spacing:3){
            Text(r.data[id].map{number($0)} ?? "—")
                .font(.title2.bold().monospacedDigit()).minimumScaleFactor(0.65).lineLimit(1)
            Text(unit).font(.caption).foregroundStyle(.secondary)
        }.frame(maxWidth:.infinity)
    }
    private var hero:some View {
        let accent=Color(red:0.98,green:0.23,blue:0.28)
        let actual=r.active && !r.lab && !r.demo
        return VStack(spacing:10){
            HStack(alignment:.center){
                RoundedRectangle(cornerRadius:2).fill(accent).frame(width:5,height:42).rotationEffect(.degrees(12))
                VStack(alignment:.leading,spacing:4){
                    Text(actual ? (r.identifiedModel ?? "OBD-II") : "NX 300h")
                        .font(.title.bold().italic()).minimumScaleFactor(0.7).lineLimit(1)
                    Text(r.lab ? "TEST LAB" : r.demo ? "ДЕМО" : actual ? "ДАННЫЕ АДАПТЕРА" : "2015   /   2AR-FXE")
                        .font(.caption.monospaced()).foregroundStyle(.secondary)
                }
                Spacer()
                Text("F SPORT").font(.headline.italic()).padding(.horizontal,9).padding(.vertical,5)
                    .background(accent.opacity(0.2),in:RoundedRectangle(cornerRadius:6))
            }.padding(.horizontal)
            if let car=Self.car,!actual || r.identifiedModel != nil {
                Image(uiImage:car).resizable().scaledToFit().frame(maxHeight:r.active ? 98 : 178)
                    .accessibilityLabel("Белый Lexus NX 300h")
            }
            if r.active {
                HStack(spacing:6){
                    instrument(12,"об/мин")
                    Divider()
                    instrument(13,"км/ч")
                    Divider()
                    instrument(5,"ОЖ · °C")
                }.frame(height:60).padding(.horizontal,8).background(Color.black.opacity(0.3))
            }
        }.padding(.top,14).padding(.bottom,r.active ? 0 : 10)
            .background(LinearGradient(colors:[ink,.black],startPoint:.topLeading,endPoint:.bottomTrailing))
            .clipShape(RoundedRectangle(cornerRadius:22))
            .overlay(RoundedRectangle(cornerRadius:22).stroke(accent.opacity(0.35)))
    }
    private var checkControls:some View {
        VStack(alignment:.leading,spacing:10) {
            if r.checking {
                HStack {
                    Text("Комплексная проверка").font(.headline)
                    Spacer()
                    Text("\(r.completedChecks) / \(r.checkCount)").monospacedDigit()
                }
                ProgressView(value:Double(r.completedChecks),total:Double(max(1,r.checkCount)))
                    .tint(ice)
                Text(r.checkLabel).font(.subheadline)
                Text("При остановке текущий этап завершится, затем приложение откроет частичный отчёт.")
                    .font(.caption).foregroundStyle(.secondary)
                Button("Остановить проверку",role:.cancel){r.cancelCheck()}
                    .buttonStyle(.bordered).disabled(r.cancelling)
            } else {
                Button {r.startCheck()} label:{
                    Label("Проверить автомобиль",systemImage:"car.fill").frame(maxWidth:.infinity)
                }.buttonStyle(.borderedProminent).controlSize(.large).disabled(!r.canStartCheck)
                Text(r.canStartCheck ? r.checkScope : "Дождись завершения текущего запроса.")
                    .font(.footnote).foregroundStyle(.secondary)
                Button {displayedReport=r.makeReport()} label:{
                    Label("Отчёт по текущим данным",systemImage:"doc.text.magnifyingglass")
                }.buttonStyle(.bordered)
            }
        }.panel()
    }
    private func savedReport(_ report:DiagnosticReport,_ title:String)->some View {
        Button {displayedReport=report} label:{
            VStack(alignment:.leading,spacing:4){
                Label(title,systemImage:"doc.text")
                Text(report.date.formatted(date:.abbreviated,time:.standard)+" · "+report.model).font(.caption)
                Text(report.coverage).font(.caption2).foregroundStyle(.secondary)
            }.frame(maxWidth:.infinity,alignment:.leading)
        }.buttonStyle(.bordered)
    }
    @ViewBuilder private var reportButton:some View {
        if !r.demo && !r.lab {
            if r.active && r.ready {checkControls}
            if !r.checking,let checked=r.checkReport {
                savedReport(checked,"Последняя комплексная проверка")
            }
            if !r.active,let previous=r.lastReport,previous.id != r.checkReport?.id {
                savedReport(previous,"Последний сеанс")
            }
        }
    }
    private var start:some View {
        VStack(spacing:12){
            Button{adapter=true}label:{Label("Подключить ELM327",systemImage:"antenna.radiowaves.left.and.right").frame(maxWidth:.infinity)}
                .buttonStyle(.borderedProminent).controlSize(.large).foregroundStyle(.black)
            Button{labPanel=true}label:{Label("Test Lab · испытания",systemImage:"testtube.2").frame(maxWidth:.infinity)}.buttonStyle(.bordered).controlSize(.large)
            Button{selected=12;r.simulate()}label:{Label("Попробовать деморежим",systemImage:"play.circle.fill").frame(maxWidth:.infinity)}
                .buttonStyle(.bordered).controlSize(.large)
        }
    }
    private var modes:some View {
        Picker("Сценарий",selection:$r.mode){
            Text("Электро").tag(0)
            Text("Разгон").tag(1)
            Text("Рекуперация").tag(2)
        }.pickerStyle(.segmented)
    }
    private var home:some View {
        ScrollView{
            VStack(alignment:.leading,spacing:14){
                hero
                reportButton
                if !r.active {
                    if let result=r.lastLab {labReport(result)}
                    start
                }
                if r.canRetryBLE && !r.active {
                    Button("Повторить подключение BLE"){r.retryBLE()}.buttonStyle(.bordered)
                    Text("Поиск только ранее выбранного адаптера.").font(.caption).foregroundStyle(.secondary)
                }
                if r.canRetryDirect && !r.active {
                    Button("Повторить подключение Wi-Fi"){r.retryDirect()}.buttonStyle(.bordered)
                    Text("Новая сессия с повторной проверкой адаптера и напряжения.").font(.caption).foregroundStyle(.secondary)
                }
                if r.active && !r.demo {
                    VStack(alignment:.leading,spacing:6){
                        Label(r.lab ? "Виртуальный адаптер" : "Диагностический адаптер",systemImage:"cpu").font(.headline)
                        if !r.lab && r.ready {
                            Text(r.identifiedModel.map{"По VIN · "+$0} ?? "Модель по VIN не определена").font(.subheadline)
                            if !r.ecuSources.isEmpty {
                                Text("ЭБУ, ответившие на 0100").font(.caption.bold())
                                ForEach(r.ecuSources.keys.sorted(),id:\.self){ source in
                                    Text(String(format:"CAN %03X",source)).font(.caption.monospaced())
                                }
                            }
                        }
                        Text("Версия: "+r.adapterVersion).font(.caption)
                        Text("Протокол: "+r.adapterProtocol).font(.caption)
                        Text("Напряжение: "+(r.adapterVoltage.map{number($0,1)+" В"} ?? "—")).font(.caption.monospacedDigit())
                        Text("Версия сообщается самим адаптером и не подтверждает его подлинность.").font(.caption2).foregroundStyle(.secondary)
                    }.panel()
                }
                if r.lab && !r.labSources.isEmpty {labECUs}
                if r.demo {modes}
                if r.active && !r.ready && !r.demo {Button("Открыть подключение"){adapter=true}}
                HStack{
                    Text("Двигатель").font(.title2.bold())
                    Spacer()
                    Text(r.lab ? "TEST LAB" : r.demo ? "ДЕМО" : "OBD-II").font(.caption.bold()).foregroundStyle(ice)
                }
                LazyVGrid(columns:[GridItem(.flexible()),GridItem(.flexible())],spacing:10){
                    ForEach(activeSensors){s in
                        Button{selected=s.id;sensorDetail=s}label:{tile(s)}.buttonStyle(.plain)
                    }
                }
                Text("Только чтение. При сворачивании приложения сеанс завершится.").font(.footnote).foregroundStyle(.secondary)
            }.padding()
        }.navigationTitle("NX CONTROL   /   0.5 ALPHA").navigationBarTitleDisplayMode(.inline)
    }
    private func labReport(_ result:Reader.LabResult)->some View {
        VStack(alignment:.leading,spacing:9) {
            Text("TEST LAB · ПОСЛЕДНЕЕ ИСПЫТАНИЕ").font(.caption.bold()).foregroundStyle(ice)
            Text(Reader.labNames[result.scenario]).font(.headline)
            Text(result.outcome.rawValue).bold()
                .foregroundStyle(result.outcome == .unexpected || result.outcome == .interrupted ? Color.orange : Color.mint)
            if result.outcome != .readings {Text(result.reason).font(.footnote)}
            Text(number(result.seconds,1)+" с · запросов "+String(result.requests)+" · измерений "+String(result.measurements))
                .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            if let delta=result.difference {
                Text("Разница между 7E8 и 7E9 · "+number(delta)+" об/мин")
            }
            HStack {
                Button("Повторить"){labScenario=result.scenario;r.startLab(result.scenario)}
                Spacer()
                ShareLink(item:result.summary){Label("Отчёт",systemImage:"square.and.arrow.up")}
                Button("Скрыть"){r.clearLabReport()}.foregroundStyle(.secondary)
            }.buttonStyle(.bordered)
        }.panel()
    }
    private var labECUs:some View {
        VStack(alignment:.leading,spacing:10) {
            Label("Виртуальные ЭБУ",systemImage:"cpu").font(.headline)
            ForEach(r.labSources.keys.sorted(),id:\.self) { source in
                HStack {
                    VStack(alignment:.leading) {
                        Text(String(format:"CAN %03X",source)).bold()
                        Text(r.labSources[source]?.contains(13)==true ? "Обороты и скорость" : "Обороты")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(r.labRPM[source].map{number($0)+" об/мин"} ?? "Ожидание…")
                        .monospacedDigit()
                }
            }
            if let first=r.labRPM[0x7E8],let second=r.labRPM[0x7E9] {
                Text("Разница · "+number(abs(first-second))+" об/мин").font(.headline).foregroundStyle(ice)
            }
            Text("На графике показаны обороты блока 7E8.").font(.caption).foregroundStyle(.secondary)
        }.panel()
    }
    private func tile(_ s:Sensor)->some View {
        let series = r.traces[s.id] ?? []
        let color = s.id == selected ? ice : Color.mint
        return VStack(alignment:.leading,spacing:6){
            Text(s.name).font(.subheadline).foregroundStyle(.secondary)
            HStack(alignment:.lastTextBaseline,spacing:4){
                Text(r.data[s.id].map{number($0,s.id==12 || s.id==13 ? 0 : 1)} ?? "—").font(.title.bold().monospacedDigit())
                Text(s.unit).font(.caption).foregroundStyle(color)
            }.lineLimit(1).minimumScaleFactor(0.6)
            if series.count>1 {
                Chart {
                    ForEach(series.indices,id:\.self){i in
                        LineMark(x:.value("Замер",i),y:.value(s.unit,series[i])).foregroundStyle(color)
                    }
                }.chartXAxis(.hidden).chartYAxis(.hidden).frame(height:selected==s.id ? 60 : 26)
                if selected==s.id {
                    Text("Мин \(number(series.min() ?? 0,1))  ·  Макс \(number(series.max() ?? 0,1))").font(.caption2).foregroundStyle(.secondary)
                }
            }
        }.panel().overlay(RoundedRectangle(cornerRadius:21).stroke(selected==s.id ? ice.opacity(0.65) : .clear))
    }

    private var hybrid:some View {
        ScrollView{
            VStack(alignment:.leading,spacing:18){
                HybridOwnerGuide()
                if r.demo {
                    modes
                    Text("Модель батареи · все значения условные").font(.subheadline).foregroundStyle(.orange)
                    battery
                    HStack{
                        ForEach(0..<4,id:\.self){i in
                            VStack{
                                Image(systemName:"tirepressure").font(.title2)
                                Text(["ПЛ","ПП","ЗЛ","ЗП"][i]).font(.caption)
                                Text(["2,3","2,3","2,2","2,2"][i]).font(.headline)
                            }.frame(maxWidth:.infinity)
                        }
                    }.panel()
                    Text("TPMS · бар · пример").font(.caption).foregroundStyle(.secondary)
                } else {
                    NXHybridPanel(reader:r)
                    NavigationLink {
                        BatteryWorksheet()
                    } label: {
                        Label("Сравнить замеры ВВБ вручную",systemImage:"chart.bar.fill")
                            .frame(maxWidth:.infinity)
                    }.buttonStyle(.bordered)
                    Text("Для опроса датчиков давления открой «Ошибки» → «TPMS».").font(.footnote).foregroundStyle(.secondary)
                    if !r.active {Button("Открыть деморежим"){r.simulate()}.buttonStyle(.borderedProminent)}
                }
            }.padding()
        }.navigationTitle("Гибрид")
    }
    private var battery:some View {
        let f=r.frame
        let spread=(f.blocks.max() ?? 0)-(f.blocks.min() ?? 0)
        return VStack(alignment:.leading,spacing:14){
            Text(["Батарея → колёса","ДВС + батарея → колёса","Колёса → батарея"][r.mode]).font(.headline).foregroundStyle(.mint)
            Text("SOC   \(number(f.soc,1)) %").font(.largeTitle.bold().monospacedDigit())
            ProgressView(value:f.soc,total:100).tint(.mint)
            Text("Датчики  ·  "+f.temperatures.map{number($0,1)+" °C"}.joined(separator:"   ")).font(.footnote)
            Divider()
            Text("Разброс напряжений  \(number(spread,2)) В").font(.headline)
            ForEach(f.blocks.indices,id:\.self){i in
                DisclosureGroup {
                    HybridBlockDetail(index:i,volts:f.blocks,demo:true)
                } label: {
                    HStack{
                        Text(String(format:"%02d",i+1)).foregroundStyle(.secondary)
                        ProgressView(value:f.blocks[i]-14,total:3).tint(ice)
                        Text(number(f.blocks[i],2)+" В")
                    }.font(.caption.monospacedDigit())
                }
            }
            if let low=f.blocks.min(),let high=f.blocks.max(),let lo=f.blocks.firstIndex(of:low),let hi=f.blocks.firstIndex(of:high) {
                Text("Минимум: блок "+String(lo+1)+" · "+number(low,2)+" В").font(.subheadline)
                Text("Максимум: блок "+String(hi+1)+" · "+number(high,2)+" В").font(.subheadline)
            }
            Text("SOH · ресурс: не определяется по одному замеру").font(.caption)
            Text("При повторяющемся провале одного блока сравни его напряжение при одинаковом токе, SOC и температуре.").font(.footnote)
            Text("Шкала столбцов от 14 до 17 В").font(.caption).foregroundStyle(.secondary)
        }.panel()
    }

    private var diagnostics:some View {
        List {
            reportButton
            Section("Сохранённые коды двигателя"){
                if r.demo {Text("Пример · P0301").foregroundStyle(.orange);Text(Glossary.entries["P0301"] ?? "")}
                else {
                    Text(r.codes).textSelection(.enabled)
                    ForEach(r.codes.components(separatedBy:", "),id:\.self){code in
                        if let note=Glossary.entries[code]{Text(code+" · "+note)}
                    }
                    Button("Прочитать коды"){r.faults()}.disabled(!r.ready || r.checking)
                }
            }
            if !r.demo && !r.lab {NXModuleSection(reader:r)}
            NXCodeLookup(query:$query)
            if !r.demo {
                Section("Реальные замеры · последние 10 000"){
                    Button("Сформировать CSV"){r.export()}.disabled(!r.canExport)
                    if let url=r.csvURL {ShareLink(item:url){Text("Сохранить или отправить CSV")}}
                    Text("Экспортируй до следующего подключения.").font(.footnote)
                }
                Section("Последние 60 ответов"){
                    if r.log.isEmpty {Text("Пока нет ответов ELM327").foregroundStyle(.secondary)}
                    else {ShareLink(item:r.log.joined(separator:"\n")){Text("Поделиться журналом")}}
                    if !r.diagnosticJournal.isEmpty {
                        ShareLink(item:r.diagnosticJournal.joined(separator:"\n")){Text("Отправить BlackBox текущей сессии")}
                    }
                    if !r.previousJournal.isEmpty {
                        ShareLink(item:r.previousJournal.joined(separator:"\n")){Text("Отправить BlackBox предыдущей сессии")}
                    }
                    ForEach(Array(r.log.reversed().enumerated()),id:\.offset){entry in
                        Text(entry.element).font(.caption.monospaced()).textSelection(.enabled)
                    }
                }
            }
        }.scrollDismissesKeyboard(.immediately).navigationTitle("Диагностика")
    }
    private func row(_ trip:Trip)->some View {
        VStack(alignment:.leading,spacing:7){
            Text(trip.start.formatted(date:.abbreviated,time:.shortened)).font(.headline)
            Text("\(Int(trip.seconds)/60) мин \(Int(trip.seconds)%60) с   ·   \(trip.count) замеров").foregroundStyle(.secondary)
            if trip.lastSpeedTime != nil {
                Text("≈ \(number(trip.distance,2)) км   ·   до \(number(trip.maxSpeed)) км/ч").foregroundStyle(ice)
            }
            if trip.peakRPM > 0 {Text("Пик ДВС  \(number(trip.peakRPM)) об/мин")}
            if trip.codes != "Нет запроса" {Text(trip.codes)}
        }.font(.subheadline)
    }
    private var journal:some View {
        List {
            if r.ready {Section("Сейчас"){row(r.trip)}}
            Section("Последние 30 сеансов"){
                if r.history.isEmpty {Text("Здесь появятся сводки после отключения сканера. Демо не записывается.")}
                ForEach(r.history){item in row(item)}
                    .onDelete{offsets in r.history.remove(atOffsets:offsets);r.persist()}
            }
            Text("Путь рассчитан по скорости OBD. Промежутки более 8 секунд пропускаются. Сводки хранятся на iPhone.").font(.footnote).foregroundStyle(.secondary)
        }.navigationTitle("Поездки")
    }
}
