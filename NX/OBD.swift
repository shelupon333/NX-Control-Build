import Foundation

struct Sensor: Identifiable {
    let id: Int
    let name: String
    let unit: String
    var request: String { String(format:"01%02X",id) }
    init(_ pid:Int,_ label:String,_ u:String){ id=pid; name=label; unit=u }
    static let all = [
        Sensor(12,"Обороты","об/мин"),Sensor(13,"Скорость","км/ч"),
        Sensor(5,"Антифриз","°C"),Sensor(4,"Нагрузка","%"),
        Sensor(15,"Впуск","°C"),Sensor(16,"Воздух","г/с"),Sensor(17,"Дроссель","%"),
        Sensor(6,"STFT · ряд 1","%"),Sensor(7,"LTFT · ряд 1","%"),
        Sensor(8,"STFT · ряд 2","%"),Sensor(9,"LTFT · ряд 2","%"),
        Sensor(10,"Давление топлива","кПа"),Sensor(11,"Давление во впуске","кПа"),
        Sensor(14,"Угол зажигания","°"),Sensor(31,"Время работы ДВС","с"),
        Sensor(51,"Атмосферное давление","кПа"),Sensor(66,"Напряжение ЭБУ","В"),
        Sensor(67,"Абсолютная нагрузка","%"),Sensor(73,"Педаль акселератора D","%"),
        Sensor(92,"Температура масла","°C"),Sensor(94,"Расход топлива","л/ч")]
    // Educational guidance, not OEM fault thresholds or an automatic diagnosis.
    var diagnosticChecks:String {
        switch id {
        case 6...9:return "Устойчивый плюс: проверь герметичность впуска, PCV, показания ДМРВ, давление топлива и утечки выхлопа перед датчиком смеси. Устойчивый минус: проверь герметичность форсунок, клапан продувки адсорбера, давление топлива и достоверность ДМРВ. Сравни коррекции на холостом ходу и при умеренной нагрузке."
        case 5:return "При перегреве безопасно остановись; не открывай горячую крышку системы охлаждения. После остывания проверь уровень, утечки, работу вентиляторов, помпы и термостата. При медленном прогреве проверь термостат и датчик температуры."
        case 15:return "После холодной стоянки сравни температуру впуска с окружающей и температурой ОЖ. При необъяснимом расхождении проверь датчик, разъём и проводку."
        case 16:return "Проверь воздушный фильтр, герметичность впуска после ДМРВ, разъём датчика и согласованность расхода воздуха с оборотами и нагрузкой."
        case 10:return "Уточни, какое давление сообщает ЭБУ. Сравни с заводской спецификацией; проверь питание насоса, фильтр, регулятор и датчик. Не разъединяй топливные магистрали под давлением."
        case 11:return "При остановленном ДВС сравни с атмосферным давлением. Проверь герметичность впуска, датчик MAP и его проводку, если установлен."
        case 66:return "Сравни показание с измерением мультиметром на 12-вольтовой батарее. Проверь клеммы, массу, состояние батареи и заряд в READY. Не вскрывай высоковольтную систему."
        case 92:return "При устойчивом перегреве проверь уровень масла на остановленном автомобиле по руководству, систему охлаждения и достоверность датчика."
        case 94:return "Сравни расход при одинаковой нагрузке и температуре. Проверь топливные коррекции, прогрев двигателя и расход воздуха."
        case 12,13,4,14,17,31,51,67,73:return "Сопоставь показание с режимом работы и связанными параметрами. Проверь сохранённые коды ошибок и заводские данные перед заменой деталей."
        default:return "Проверь достоверность показания и заводские диагностические данные."
        }
    }
    var interpretation:String {
        switch id {
        case 6...9:return "На прогретом ДВС в замкнутом контуре: до ±5% обычно небольшая коррекция; 5–10% — наблюдать; устойчивое превышение ±10% — проверить смесь, подсос воздуха и подачу топлива. Сравни STFT и LTFT. При остановленном ДВС оценка неприменима."
        case 12:return "Ноль при выключенном ДВС гибрида нормален. Обороты оцениваются вместе с режимом работы, нагрузкой и температурой."
        case 5:return "На холодном моторе температура близка к окружающей. После прогрева оценивай стабильность температуры; рост под нагрузкой или отсутствие прогрева требуют проверки по заводским данным."
        case 15:return "Сравни с окружающей температурой после длительной стоянки. На горячем моторе и в пробке впуск может быть заметно теплее."
        case 16:return "Расход воздуха зависит от оборотов и нагрузки. При выключенном ДВС близок к нулю; сравнивай только одинаковые режимы."
        case 11:return "При неработающем ДВС давление обычно близко к атмосферному. На работающем моторе зависит от нагрузки и фаз газораспределения."
        case 66:return "Сравни напряжение при выключенной системе и в READY. На гибриде заряд 12-вольтовой сети обеспечивает DC/DC. Универсальный порог неисправности не установлен."
        case 92:return "Оцени после прогрева; масло обычно прогревается медленнее охлаждающей жидкости. Допустимые пределы зависят от двигателя и режима."
        case 94:return "Ноль при остановленном ДВС ожидаем. Сравнивай расход при одинаковых оборотах и нагрузке."
        case 67:return "Значение может превышать 100% по определению стандартного PID; само по себе это не неисправность."
        default:return "Универсального диапазона нормы нет. Сравнивай с заводскими данными для конкретного ЭБУ и одинаковыми условиями работы."
        }
    }
    var explanation:String {
        switch id {
        case 12:return "Частота вращения коленвала. У гибрида ноль при выключенном ДВС нормален."
        case 13:return "Скорость по данным ЭБУ; может отличаться от спидометра."
        case 5:return "Температура охлаждающей жидкости двигателя. Оценивается с учётом прогрева и нагрузки."
        case 4:return "Расчётная нагрузка двигателя, не положение педали газа."
        case 15:return "Температура воздуха на впуске; зависит от погоды и нагрева под капотом."
        case 16:return "Массовый расход воздуха через двигатель в граммах в секунду."
        case 17:return "Положение дроссельной заслонки по шкале ЭБУ; не равно положению педали."
        case 6,8:return "STFT: краткосрочная топливная коррекция. Плюс — добавление топлива, минус — уменьшение. Оценивать на прогретом ДВС в замкнутом контуре."
        case 7,9:return "LTFT: долгосрочная адаптация топливной смеси. Плюс — ЭБУ добавляет топливо, минус — уменьшает. Устойчивая большая коррекция требует проверки вместе со STFT."
        case 10:return "Давление топлива по стандартному PID 0A, избыточное. Не обязательно давление в рампе высокого давления."
        case 11:return "Абсолютное давление во впускном коллекторе. Зависит от нагрузки и атмосферного давления."
        case 14:return "Угол опережения зажигания относительно верхней мёртвой точки."
        case 31:return "Время с запуска двигателя по данным ЭБУ; у гибрида поведение счётчика зависит от реализации."
        case 51:return "Атмосферное давление; зависит от высоты и погоды."
        case 66:return "Напряжение питания блока управления, не напряжение тяговой батареи."
        case 67:return "Абсолютная расчётная нагрузка двигателя; по стандарту может превышать 100%."
        case 73:return "Положение педали акселератора, канал D; шкала зависит от реализации ЭБУ."
        case 92:return "Температура моторного масла, если ЭБУ предоставляет этот параметр."
        case 94:return "Мгновенный объёмный расход топлива в литрах в час, не л/100 км."
        default:return "Описание недоступно."
        }
    }
    func decode(_ raw:String)->Double? {
        let clean=raw.split(whereSeparator:{$0.isNewline || $0==">"}).filter{String($0).filter{!$0.isWhitespace}.uppercased() != request}.joined(separator:"\n")
        let matches=OBD.frames(clean)
        let expected = ([12,16,31,66,67,94].contains(id)) ? 4 : 3
        guard matches.allSatisfy({$0.count==expected && $0[0]==65 && $0[1]==id}) else{return nil}
        guard let first=matches.first, matches.allSatisfy({$0==first}) else{return nil}
        for a in matches {
            let v=Double(a[2])
            switch id {
            case 12,16:
                guard a.count>=4 else {continue}
                return (256*v+Double(a[3]))/(id==12 ? 4 : 100)
            case 31:return 256*v+Double(a[3])
            case 66:return (256*v+Double(a[3]))/1000
            case 67:return (256*v+Double(a[3]))*100/255
            case 94:return (256*v+Double(a[3]))/20
            case 10:return v*3
            case 14:return v/2-64
            case 5,15,92:return v-40
            case 4,17,73:return v*100/255
            case 6...9:return (v-128)*100/128
            default:return v
            }
        }
        return nil
    }
}
enum OBD {
    static func frames(_ raw:String)->[[Int]] {
        var result=[[Int]](), multi=[Int]()
        var next=0
        for line in raw.uppercased().split(whereSeparator:{$0.isNewline || $0==">"}) {
            var s=String(line.filter{!$0.isWhitespace})
            if s == "SEARCHING..." || s == "BUSINIT:OK" {continue}
            if s.hasPrefix("SEARCHING...") {s=String(s.dropFirst(12))}
            if s.hasPrefix("BUSINIT:OK") {s=String(s.dropFirst(10))}
            let chunk=s.prefix(2).last==":"
            if chunk {
                guard let n=Int(s.prefix(1),radix:16), n==next else{return []}
                next+=1
                s=String(s.dropFirst(2))
            } else if next != 0 {return []}
            guard !s.isEmpty,s.count%2==0,s.utf8.allSatisfy({(48...57).contains($0) || (65...70).contains($0)}) else {return []}
            var data=[Int]()
            while !s.isEmpty {
                guard let byte=Int(s.prefix(2),radix:16) else{return []}
                data.append(byte);s.removeFirst(2)
            }
            if chunk {multi += data} else {result.append(data)}
        }
        // Until length and ECU identity are verified, reject numbered frames.
        guard multi.isEmpty else{return []}
        return result
    }
    static func pids(_ raw:String, base:Int=0)->Set<Int>? {
        guard [0,32,64].contains(base) else{return nil}
        let matches=frames(raw)
        guard matches.allSatisfy({$0.count==6 && $0[0]==65 && $0[1]==base}) else{return nil}
        guard let a=matches.first,matches.allSatisfy({$0==a}) else{return nil}
        var set=Set<Int>()
        for k in 0..<32 where a[2+k/8] & (128 >> (k%8)) != 0 {set.insert(base+k+1)}
        return set
    }
    static func faults(_ raw:String,can:Bool)->String {
        var list=[String](),valid=false
        for a in frames(raw) where a.first==67 && a.count>=2 {
            let first=can ? 2 : 1
            let count=can ? a[1] : (a.count-1)/2
            guard first+count*2<=a.count,can || a.count%2==1 else {return "Неполный ответ ЭБУ"}
            valid=true
            for i in 0..<count {
                let v=a[first+i*2]*256+a[first+i*2+1]
                if v==0 {continue}
                let code=["P","C","B","U"][v>>14]+String(format:"%04X",v & 16383)
                if !list.contains(code){list.append(code)}
            }
        }
        if !valid {return "Нет корректного ответа 03"}
        return list.isEmpty ? "Сохранённых кодов нет" : list.joined(separator:", ")
    }
}

enum ELMChannel {
    case direct, relay, ble
    func encode(_ request:String)->Data {
        Data((request + (self == .relay ? "\n" : "\r")).utf8)
    }
    static let start = ["ATZ","ATE0","ATL0","ATH0","ATS1","ATTP0","0100","ATDP"]
    static func address(_ ip:String, _ port:String) -> (String, UInt16)? {
        let clean=ip.trimmingCharacters(in:.whitespacesAndNewlines)
        let parts=clean.split(separator:".",omittingEmptySubsequences:false)
        let bytes=parts.compactMap{UInt8($0)}
        guard parts.count==4,bytes.count==4,bytes.map({String($0)}).joined(separator:".")==clean,
              let n=UInt16(port),n>0,bytes[3] != 255,
              bytes[0]==10 || (bytes[0]==192 && bytes[1]==168) ||
              (bytes[0]==172 && (16...31).contains(bytes[1])) else {return nil}
        return (clean,n)
    }
}
struct Prompt {
    private var bytes=Data()
    enum Fault:Error {case oversized,unexpected}
    mutating func feed(_ input:Data)throws->String? {
        bytes.append(input)
        guard bytes.count<8192 else {throw Fault.oversized}
        guard let pos=bytes.firstIndex(of:62) else {return nil}
        let result=String(decoding:bytes[..<pos],as:UTF8.self).trimmingCharacters(in:.whitespacesAndNewlines)
        let rest=bytes[bytes.index(after:pos)...]
        guard !result.isEmpty,rest.allSatisfy({[9,10,13,32].contains($0)}) else {throw Fault.unexpected}
        bytes.removeAll(keepingCapacity:true)
        return result
    }
}

struct Trip: Codable, Identifiable {
    var id = UUID()
    var start = Date()
    var seconds = 0.0
    var distance = 0.0
    var maxSpeed = 0.0
    var peakRPM = 0.0
    var count = 0
    var codes = "Нет запроса"
    var lastSpeedTime: Date?
    var lastSpeed = 0.0

    mutating func add(_ id:Int, _ value:Double, at now:Date) {
        count += 1
        seconds = max(0,now.timeIntervalSince(start))
        if id == 12 { peakRPM = max(peakRPM,value) }
        if id == 13 {
            if let last = lastSpeedTime {
                let dt = now.timeIntervalSince(last)
                if dt > 0 && dt <= 8 { distance += (lastSpeed + value) * dt / 7200 }
            }
            lastSpeedTime = now
            lastSpeed = value
            maxSpeed = max(maxSpeed,value)
        }
    }
}

// Manual worksheet only. Positions follow the input order, never the live PID stream.
struct BatterySnapshot {
    let millivolts:[Int]
    let low:Int
    let high:Int
    let mean:Double
    var spread:Int {high-low}

    enum InputError:LocalizedError {
        case tooLong, count(Int), invalid(Int)
        var errorDescription:String? {
            switch self {
            case .tooLong:return "Слишком длинная запись. Вставь только напряжения блоков."
            case .count(let n):return "Нужно 17 значений по порядку. Получено \(n)."
            case .invalid(let i):return "Блок №\(i). Введи положительное напряжение в вольтах, до трёх знаков после запятой."
            }
        }
    }

    init(_ input:String) throws {
        guard input.utf8.count<=1024 else {throw InputError.tooLong}
        let tokens=input.split(whereSeparator:{$0.isWhitespace || $0==";"})
        guard tokens.count==17 else {throw InputError.count(tokens.count)}
        var values=[Int]()
        for (index,token) in tokens.enumerated() {
            let parts=token.split(omittingEmptySubsequences:false,whereSeparator:{$0=="." || $0==","})
            guard parts.count<=2,(1...2).contains(parts[0].count),
                  parts.count==1 || (1...3).contains(parts[1].count),
                  parts.allSatisfy({$0.utf8.allSatisfy{(48...57).contains($0)}}),
                  let volts=Int(parts[0]) else {throw InputError.invalid(index+1)}
            let fraction=parts.count==2 ? String(parts[1]) : ""
            let mv=volts*1000+(Int((fraction+"000").prefix(3)) ?? 0)
            guard mv>0 else {throw InputError.invalid(index+1)}
            values.append(mv)
        }
        millivolts=values
        low=values.min()!
        high=values.max()!
        mean=Double(values.reduce(0,+))/Double(values.count)
    }

    func positions(_ value:Int)->String {
        millivolts.indices.filter{millivolts[$0]==value}.map{String($0+1)}.joined(separator:", ")
    }
    func report(previous:BatterySnapshot?)->String {
        var lines=["NX Control · ВВБ · ручной ввод, 17 блоков",
                   String(format:"Среднее %.3f В · разброс %d мВ",mean/1000,spread)]
        if let old=previous {
            lines.append("Разброс в первом замере \(old.spread) мВ. Изменения указаны относительно первого замера.")
        }
        for (i,mv) in millivolts.enumerated() {
            var line=String(format:"№%02d · %.3f В",i+1,Double(mv)/1000)
            if let old=previous {
                line+=String(format:" · было %.3f В · %+d мВ",Double(old.millivolts[i])/1000,mv-old.millivolts[i])
            }
            lines.append(line)
        }
        lines.append("Нагрузка, заряд и температура не учитывались. По этим данным нельзя установить исправность батареи.")
        return lines.joined(separator:"\n")
    }
}

struct DriveDemo {
    let values:[Int:Double]
    let soc:Double
    let blocks:[Double]
    let temperatures:[Double]
    init(_ t:Double, mode:Int) {
        let w = sin(t/3)
        let rpm = mode == 1 ? 2350 + 500*w : 0
        let speed = [22+4*w,74+12*w,42+9*w][mode]
        values = [12:rpm,13:speed,5:82+sin(t/10),4:mode == 1 ? 51+12*w : 0,
                  15:28+2*w,16:rpm/110,17:rpm/80,6:mode == 1 ? w*3 : 0,7:1.6,
                  10:300,11:mode == 1 ? 65+12*w : 100,14:mode == 1 ? 18+5*w : 0,
                  31:mode == 1 ? max(0,t) : 0,51:101,66:14.1,67:mode == 1 ? 55+10*w : 0,
                  73:mode == 1 ? 35+8*w : 12,92:85+sin(t/15),94:mode == 1 ? 6+1.5*w : 0]
        soc = [54.0,58.0,65.0][mode] + 2*sin(t/12)
        let base = [15.2,14.9,16.0][mode]
        blocks = (0..<17).map { base + 0.07*sin(Double($0)*2.1+t/5) }
        temperatures = [29+w,31+w,30+w]
    }
}

enum Glossary {
    private static let basic = [
        "P0101":"Расход воздуха вне ожидаемого диапазона",
        "P0117":"Низкий сигнал датчика температуры охлаждающей жидкости",
        "P0118":"Высокий сигнал датчика температуры охлаждающей жидкости",
        "P0128":"Температура охлаждающей жидкости ниже порога термостата",
        "P0171":"Бедная смесь · ряд 1","P0172":"Богатая смесь · ряд 1",
        "P0300":"Пропуски воспламенения в нескольких или случайных цилиндрах",
        "P0301":"Пропуски воспламенения · цилиндр 1",
        "P0302":"Пропуски воспламенения · цилиндр 2",
        "P0303":"Пропуски воспламенения · цилиндр 3",
        "P0304":"Пропуски воспламенения · цилиндр 4",
        "P0420":"Низкая эффективность катализатора · ряд 1",
        "P0441":"Неверный поток продувки адсорбера",
        "P0455":"Крупная утечка в системе улавливания паров топлива",
        "P0562":"Низкое напряжение бортовой сети",
        "P0A80":"Код замены тяговой батареи"
    ]
    enum Group:String,CaseIterable {
        case all="Все",gate="Багажник",tires="TPMS",other="Прочие"
    }
    struct Note {
        let group:Group
        let title:String
        let hint:String
    }
    // NX power back door DTC chart and TPWS DTC index (10/2014–09/2015).
    // Option-specific entries apply only if the corresponding unit is installed.
    static let notes:[String:Note] = {
        var items=[String:Note]()
        func put(_ code:String,_ group:Group,_ title:String,_ hint:String) {
            items[code]=Note(group:group,title:title,hint:hint)
        }
        let network="Сверь список доступных блоков и сопутствующие коды связи. Уточни комплектацию автомобиля."
        put("U0230",.gate,"Нет связи с блоком электропривода багажника",
            "Код может записать основной кузовной блок. Проверь доступность блока двери в Techstream. Возможные причины — питание, предохранитель, масса, разъёмы, ответвление CAN или сам блок. Код не подтверждает поломку приводов.")
        put("B2205",.gate,"Цепь датчика бесконтактного открытия","Применимо при наличии функции открытия ногой. Уточни комплектацию и состояние разъёма датчика.")
        put("B2220",.gate,"Цепь двигателя привода двери багажника","Возможны неисправность проводки, разъёмов, привода или блока управления. Уточни сопутствующие коды левой и правой сторон.")
        for (side,pulse,touch) in [("слева","B2226","B222A"),("справа","B2227","B222B")] {
            put(pulse,.gate,"Цепь импульсного датчика привода "+side,"Проверь данные о движении двери и разъём соответствующего привода. Возможен обрыв сигнальной линии.")
            put(touch,.gate,"Цепь датчика защиты от защемления "+side,"Осмотри чувствительную кромку и проводку соответствующей стороны. Не отключай защиту.")
        }
        for (code,name) in [("U0101","блоком трансмиссии"),("U0122","блоком управления динамикой автомобиля"),("U0142","кузовным блоком B"),("U0155","комбинацией приборов"),("U0327","блоком охраны автомобиля"),("U1114","блоком главного переключателя"),("U1117","дополнительным шлюзом")] {
            put(code,.gate,"Нет связи с "+name,"Значение для системы электропривода багажника NX. "+network)
        }
        let idHint="Номер ID обозначает запись в памяти блока. Положение колеса уточни отдельно. Сверь ID с фактически установленными датчиками."
        for id in 1...5 {
            let suffix=String(id)
            let hint=idHint+(id==5 ? " Пятая запись применима при наличии пятого датчика." : "")
            put("C211"+suffix,.tires,"Остановлена работа передатчика ID"+suffix,hint)
            put("C212"+suffix,.tires,"Нет сигнала датчика давления ID"+suffix,"Возможны замена колёс, неверный ID, разряд батарейки датчика или помехи. "+hint)
            put("C214"+suffix,.tires,"Ошибка передатчика ID"+suffix,"Сверь показания и состояние передатчика в диагностической программе. "+hint)
            put("C218"+suffix,.tires,"Тестовый режим · не получен ID"+suffix,"Уточни, проводилась ли проверка в тестовом режиме. "+hint)
        }
        put("B1247",.tires,"Нет связи с приёмником TPMS",network)
        put("C2126",.tires,"Не получен ID в основном режиме","Сверь зарегистрированный комплект датчиков с установленным и проверь приём их сигналов.")
        put("C2171",.tires,"ID датчика не зарегистрирован","Сверь список зарегистрированных ID. Инициализация давления не заменяет регистрацию датчиков.")
        put("C2176",.tires,"Ошибка приёмника TPMS","Сравни приём сигналов всех датчиков и проверь сопутствующие коды связи.")
        put("C2177",.tires,"Инициализация TPMS не завершена","Проверь давление на холодных шинах по табличке автомобиля и доступность датчиков. Уточни статус инициализации в Techstream.")
        put("C2179",.tires,"Нет связи с блоком TPMS",network)
        put("C2197",.tires,"Тестовый режим · положение колеса не определено",idHint)
        put("C2198",.tires,"Тестовый режим · переключатель инициализации","Уточни режим проверки и состояние переключателя по данным блока.")
        return items
    }()
    static let entries=basic.merging(notes.mapValues{$0.title}){_,specific in specific}

    static func matches(_ query:String,group:Group)->[String] {
        let text=query.trimmingCharacters(in:.whitespacesAndNewlines).uppercased()
        let key=String(text.prefix(5))
        let exact=entries[key] != nil && (text.count==5 || text.dropFirst(5).first=="/" || text.dropFirst(5).first=="-" || (text.count==7 && text.suffix(2).allSatisfy{$0.isHexDigit}))
        return entries.keys.sorted().filter{code in
            let note=notes[code]
            let category=note?.group ?? .other
            guard group == .all || group==category else{return false}
            if exact {return key==code}
            let words=[code,category.rawValue,entries[code] ?? "",note?.hint ?? ""].joined(separator:" ")
            return text.isEmpty || words.localizedCaseInsensitiveContains(text)
        }
    }

    // Service 19 02 does not identify the DTC encoding. Keep the 24-bit value
    // and only offer a conditional SAE interpretation for familiar module codes.
    static func candidate(_ hi:UInt8,_ lo:UInt8,module:NXModule)->String? {
        guard module == .body || module == .tpms else{return nil}
        let code=["P","C","B","U"][Int(hi)>>6]+String(format:"%04X",(Int(hi & 63)<<8)+Int(lo))
        guard let note=notes[code] else{return nil}
        if module == .tpms && note.group != .tires {return nil}
        if module == .body && !["U0230","B1247"].contains(code) {return nil}
        return "Возможная расшифровка SAE · "+code+" · "+note.title+"\n"+note.hint
    }

}


// Fail closed: only exact, reviewed read-only requests and adapter setup.
// Independent first-connection policy: exact commands, no arbitrary headers or UDS.
enum FirstConnectionGuard {
    static let commands:Set<String> = ["ATZ","ATE0","ATL0","ATH0","ATS1","ATTP6","ATRV","ATDP","ATDPN",
        "0100","0120","0140","03","010C","010D","0105","0104","010F","0110","0111",
        "0106","0107","0108","0109","010A","010B","010E","011F","0133","0142","0143","0149","015C","015E"]
    static func permits(_ command:String)->Bool { commands.contains(command) }
    static let sessionLimit:TimeInterval = 120
    static let minimumInterval:TimeInterval = 1
}

enum SafetyGuard {
    
    // Virtual transaction policy only. No physical write command is authorized.
    struct WriteGuard {
        enum Phase:Equatable {case idle, backedUp, authorized, awaitingRead, uncertain, verified, rejected, mismatch}
        private(set) var phase:Phase = .idle
        private(set) var original:String?
        private(set) var target:String?
        private(set) var parameter:String?
        mutating func prepare(parameter:String,original:String,target:String,allowed:Set<String>)->Bool {
            guard phase == .idle,!parameter.isEmpty,parameter.utf8.count<=128,
                  original != target,allowed.contains(original),allowed.contains(target) else{return false}
            self.parameter=parameter;self.original=original;self.target=target;phase = .backedUp
            return true
        }
        mutating func authorize(confirmed:Bool)->Bool {
            guard phase == .backedUp,confirmed else{return false}
            phase = .authorized;return true
        }
        mutating func consume()->Bool {
            guard phase == .authorized else{return false}
            phase = .awaitingRead;return true
        }
        mutating func interrupted(){
            if phase == .awaitingRead {phase = .uncertain}
        }
        mutating func verify(_ value:String,acknowledged:Bool){
            guard phase == .awaitingRead || phase == .uncertain else{return}
            if value == target {phase = .verified}
            else if !acknowledged && value == original {phase = .rejected}
            else {phase = .mismatch}
        }
        // Exact identity matching; never infer identity from a model name.
        struct BackupIdentity:Codable,Equatable {
            let vin:String
            let ecu:String
            let calibration:String
            var valid:Bool {
                let allowed=Set("0123456789ABCDEFGHJKLMNPRSTUVWXYZ".utf8)
                return vin.utf8.count==17 && vin.utf8.allSatisfy{allowed.contains($0)}
                    && !ecu.isEmpty && ecu.utf8.count<=128
                    && !calibration.isEmpty && calibration.utf8.count<=128
                    && ecu.utf8.allSatisfy{(33...126).contains($0)}
                    && calibration.utf8.allSatisfy{(33...126).contains($0)}
            }
            func matches(_ live:BackupIdentity)->Bool {valid && live.valid && self==live}
        }
        // Offline backup envelope; no transport or physical write authorization.
        struct BoundBackup:Codable {
            let version:Int
            let identity:BackupIdentity
            let parameter:String
            let original:String
            func canRestore(to live:BackupIdentity,parameter expected:String,allowed:Set<String>)->Bool {
                version==1 && identity.matches(live) && parameter==expected &&
                !parameter.isEmpty && parameter.utf8.count<=128 &&
                !original.isEmpty && original.utf8.count<=256 && allowed.contains(original)
            }
        }
        // Only the isolated virtual parameter is supported by this snapshot.
        struct VirtualSnapshot:Codable {
            let version:Int
            let original:String
            let target:String
            let current:String
        }
        func virtualSnapshot(current:String)->Data? {
            guard parameter=="virtual.window",let original=original,let target=target,
                  ["Включено","Выключено"].contains(current),
                  phase != .idle else{return nil}
            return try? JSONEncoder().encode(VirtualSnapshot(version:1,original:original,target:target,current:current))
        }
        static func recoverVirtual(_ data:Data)->(WriteGuard,String)? {
            guard data.count<=4096,let snapshot=try? JSONDecoder().decode(VirtualSnapshot.self,from:data),
                  snapshot.version==1,["Включено","Выключено"].contains(snapshot.current) else{return nil}
            var guardState=WriteGuard()
            guard guardState.prepare(parameter:"virtual.window",original:snapshot.original,target:snapshot.target,
                                     allowed:["Включено","Выключено"]) else{return nil}
            // Never restore a reusable authorization from disk.
            guardState.phase = .uncertain
            return (guardState,snapshot.current)
        }
        // Preconditions for future customization; missing or stale evidence fails closed.
        // This does not authorize any physical command.
        struct Conditions {
            let voltage:Double?
            let speed:Double?
            let park:Bool?
            let parkingBrake:Bool?
            let age:Double
            var satisfied:Bool {
                guard let voltage=voltage,voltage.isFinite,(12.0...15.5).contains(voltage),
                      let speed=speed,speed.isFinite,speed==0,
                      park==true,parkingBrake==true,age.isFinite,(0...2).contains(age) else{return false}
                return true
            }
        }
        static func permitsPhysicalWrite(_ command:String)->Bool {false}
    }

    static func permitsNX(_ q:String,expected:NXStep,hybrid:Bool)->Bool {
        guard expected.rawValue==q else{return false}
        switch expected {
        case .voltage,.headers,.finish:return true
        case .sources,.second,.third,.vin:return !hybrid
        default:return hybrid
        }
    }
    static func permits(_ q: String, relay: Bool = false) -> Bool {
        if relay && q.hasPrefix("NX1 ") {
            let pin = q.dropFirst(4)
            return pin.utf8.count == 8 && pin.utf8.allSatisfy { (48...57).contains($0) }
        }
        return ELMChannel.start.contains(q) || q == "03" || q == "ATRV" || q == "ATDPN" || q == "0120" || q == "0140" ||
            Sensor.all.contains { $0.request == q }
    }
    static let sessionLimit: TimeInterval = 900
    static let voltageInterval: TimeInterval = 15
    static let sampleLifetime: TimeInterval = 10
    static func voltage(_ raw: String) -> Double? {
        let lines = raw.uppercased().split(whereSeparator: { $0.isNewline }).map {
            $0.trimmingCharacters(in: .whitespaces)
        }.filter { !$0.isEmpty && $0 != "ATRV" }
        guard lines.count == 1, lines[0].hasSuffix("V"),
              let v = Double(lines[0].dropLast()), v.isFinite, (6...18).contains(v) else { return nil }
        return v
    }
    static func safeVoltage(_ raw: String) -> Bool {
        guard let v = voltage(raw) else { return false }
        return (12.0...15.5).contains(v)
    }
    static func protocolNumber(_ raw: String) -> Int? {
        let lines = raw.uppercased().split(whereSeparator: { $0.isNewline }).map {
            $0.trimmingCharacters(in: .whitespaces)
        }.filter { !$0.isEmpty && $0 != "ATDPN" }
        guard lines.count == 1 else { return nil }
        let value = lines[0].hasPrefix("A") ? String(lines[0].dropFirst()) : lines[0]
        guard value.count == 1, let n = Int(value, radix: 16), (3...9).contains(n) else { return nil }
        return n
    }
    static func protocolMatches(_ description:String, number:Int)->Bool {
        let s=description.uppercased()
        switch number {
        case 3:return s.contains("ISO 9141-2")
        case 4,5:return s.contains("ISO 14230-4")
        case 6...9:
            guard s.contains("ISO 15765-4") else{return false}
            let expected=[6:"11/500",7:"29/500",8:"11/250",9:"29/250"]
            return s.contains(expected[number]!)
        default:return false
        }
    }
    static func validReply(_ q: String, _ raw: String) -> Bool {
        let upper = raw.uppercased()
        let errors = ["BUS ERROR", "CAN ERROR", "BUFFER FULL", "DATA ERROR", "STOPPED", "UNABLE TO CONNECT", "FB ERROR", "LV RESET", "?"]
        guard !errors.contains(where: { upper.contains($0) }) else { return false }
        let lines = upper.split(whereSeparator: { $0.isNewline }).map {
            $0.trimmingCharacters(in: .whitespaces)
        }.filter { !$0.isEmpty && $0 != q }
        if q == "ATZ" { return lines.count == 1 && (lines[0].hasPrefix("ELM327") || lines[0].hasPrefix("STN")) }
        if q == "ATDP" {
            return lines.count == 1 && ["ISO 15765-4", "ISO 9141-2", "ISO 14230-4"].contains { lines[0].contains($0) }
        }
        if q == "ATDPN" { return protocolNumber(raw) != nil }
        if q == "ATRV" { return voltage(raw) != nil }
        if q.hasPrefix("AT") { return lines == ["OK"] }
        return true
    }
}


// Conservative adaptive pacing: never faster than the original safety floor.
struct StabilityEngine {
    private(set) var latency: Double = 0
    private(set) var penalty: Double = 0
    mutating func observe(seconds: Double, valid: Bool) {
        guard seconds.isFinite, seconds >= 0 else { penalty = 2; return }
        latency = latency == 0 ? min(seconds,30) : 0.8*latency + 0.2*min(seconds,30)
        penalty = valid ? max(0,penalty-0.1) : min(2,penalty+0.5)
    }
    func delay(can: Bool) -> Double {
        min(5,max(can ? 0.25 : 0.5,latency*0.5)+penalty)
    }
    func timeout(command: String, can: Bool) -> Double {
        if command == "0100" { return 30 }
        if command == "ATZ" || command == "03" { return 10 }
        if command.hasPrefix("AT") || command == "AUTH" { return 10 }
        return min(10,max(can ? 3 : 5,latency*4+1))
    }
}
struct BlackBox {
    private(set) var entries = [String]()
    mutating func record(_ event: String, uptime: Double) {
        let safe = event.hasPrefix("NX1 ") || event.hasPrefix("AUTH") ? "Authentication event" : String(event.prefix(320))
        entries.append(String(format:"%.3f",uptime)+" "+safe)
        if entries.count > 500 { entries.removeFirst(entries.count-500) }
    }
}


// Offline decoder for explicitly formatted, header-enabled ELM replies.
// Not connected to live transport until adapter-specific framing is verified.
struct ECUFrame: Equatable {
    let source: UInt32
    let payload: [UInt8]
}
enum ECUIdentity {
    static func hex(_ token: Substring, width: Int) -> UInt32? {
        guard token.utf8.count == width, token.utf8.allSatisfy({
            (48...57).contains($0) || (65...70).contains($0) || (97...102).contains($0)
        }) else { return nil }
        return UInt32(token,radix:16)
    }
    // ISO 15765 single frame, with PCI byte visible and no DLC column.
    static func canSingle(_ line: String, extended: Bool) -> ECUFrame? {
        guard line.utf8.count <= 128 else { return nil }
        let fields=line.split(whereSeparator:{$0==" " || $0=="\t"})
        guard (3...9).contains(fields.count),
              let source=hex(fields[0],width:extended ? 8 : 3),
              source <= (extended ? 0x1FFFFFFF : 0x7FF) else {return nil}
        let bytes=fields.dropFirst().compactMap{hex($0,width:2).map{UInt8($0)}}
        guard bytes.count==fields.count-1,let pci=bytes.first,
              (1...7).contains(pci),bytes.count>=Int(pci)+1 else{return nil}
        return ECUFrame(source:source,payload:Array(bytes.dropFirst().prefix(Int(pci))))
    }
    // ISO 9141-2, three-byte header, checksum present.
    static func iso9141(_ line: String) -> ECUFrame? {
        guard line.utf8.count<=128 else{return nil}
        let fields=line.split(whereSeparator:{$0==" " || $0=="\t"})
        guard (5...12).contains(fields.count) else{return nil}
        let bytes=fields.compactMap{hex($0,width:2).map{UInt8($0)}}
        guard bytes.count==fields.count,bytes[0]==0x48,bytes[1]==0x6B,
              bytes.dropLast().reduce(UInt8(0),{ $0 &+ $1 })==bytes.last else{return nil}
        return ECUFrame(source:UInt32(bytes[2]),payload:Array(bytes.dropFirst(3).dropLast()))
    }
    static func unique(_ frames:[ECUFrame], pid:UInt8, source:UInt32?=nil)->ECUFrame? {
        let expected = ([12,16,31,66,67,94].contains(pid)) ? 4 : ([0,32,64].contains(pid) ? 6 : 3)
        let candidates=frames.filter{source==nil || $0.source==source}
        guard let first=candidates.first,
              candidates.allSatisfy({$0==first}),
              first.payload.count==expected,first.payload[0]==0x41,first.payload[1]==pid else{return nil}
        return first
    }
}


// Offline ISO-TP reassembly. No flow-control or bus transmissions.
extension ECUIdentity {
    static func canMulti(_ lines:[String],extended:Bool)->ECUFrame? {
        guard (2...256).contains(lines.count) else{return nil}
        var source:UInt32?,length=0,payload=[UInt8](),sequence=1
        for (index,line) in lines.enumerated() {
            guard line.utf8.count<=128 else{return nil}
            let fields=line.split(whereSeparator:{$0==" " || $0=="\t"})
            guard (3...9).contains(fields.count),
                  let address=hex(fields[0],width:extended ? 8 : 3),
                  address <= (extended ? 0x1FFFFFFF : 0x7FF) else{return nil}
            let bytes=fields.dropFirst().compactMap{hex($0,width:2).map{UInt8($0)}}
            guard bytes.count==fields.count-1 else{return nil}
            if index==0 {
                guard bytes.count==8,bytes[0]>>4==1 else{return nil}
                length=Int(bytes[0]&15)*256+Int(bytes[1])
                guard (8...1024).contains(length) else{return nil}
                source=address;payload=Array(bytes.dropFirst(2))
            } else {
                guard source==address,payload.count<length,bytes[0]==UInt8(0x20|sequence) else{return nil}
                let remaining=length-payload.count
                guard bytes.count-1>=min(7,remaining) else{return nil}
                payload.append(contentsOf:bytes.dropFirst().prefix(remaining))
                sequence=(sequence+1)%16
            }
        }
        guard let source=source,payload.count==length else{return nil}
        return ECUFrame(source:source,payload:payload)
    }
}
enum VehicleProfile:Int,CaseIterable {
    case automatic, nx300h, rx300
    var title:String {
        switch self {case .automatic:return "Автоматически";case .nx300h:return "NX 300h · 2015";case .rx300:return "RX 300 · 1999"}
    }
    func accepts(protocolNumber:Int)->Bool {
        switch self {
        case .automatic:return (3...9).contains(protocolNumber)
        case .nx300h:return (6...9).contains(protocolNumber)
        case .rx300:return (3...5).contains(protocolNumber)
        }
    }
}

// Offline source-aware decoding. Never changes adapter configuration.
extension ECUIdentity {
    static func measurements(_ frames:[ECUFrame], sensor:Sensor)->[UInt32:Double]? {
        guard !frames.isEmpty,frames.count<=64 else{return nil}
        var result=[UInt32:Double]()
        for (source,group) in Dictionary(grouping:frames,by:{$0.source}) {
            guard let frame=unique(group,pid:UInt8(sensor.id),source:source),
                  let value=sensor.decode(frame.payload.map{String(format:"%02X",Int($0))}.joined(separator:" ")) else{return nil}
            result[source]=value
        }
        return result
    }
    static func capabilityMap(_ frames:[ECUFrame],base:Int)->[UInt32:Set<Int>]? {
        guard [0,32,64].contains(base), !frames.isEmpty,frames.count<=64 else{return nil}
        var result=[UInt32:Set<Int>]()
        for (source,group) in Dictionary(grouping:frames,by:{$0.source}) {
            guard let frame=unique(group,pid:UInt8(base),source:source),
                  let mask=OBD.pids(frame.payload.map{String(format:"%02X",Int($0))}.joined(separator:" "),base:base) else{return nil}
            result[source]=mask
        }
        return result
    }
}

// Strict offline adapter transcript parser for known header formats.
extension ECUIdentity {
    static func transcript(_ raw:String,protocolNumber:Int)->[ECUFrame]? {
        guard raw.utf8.count<=8192,[3,4,5,6,7,8,9].contains(protocolNumber) else{return nil}
        let lines=raw.split(whereSeparator:{$0.isNewline}).map{String($0).trimmingCharacters(in:.whitespaces)}.filter{ !$0.isEmpty }
        guard (1...64).contains(lines.count) else{return nil}
        if (3...5).contains(protocolNumber) {
            let frames=lines.compactMap{protocolNumber==3 ? iso9141($0) : kwpPhysical($0)}
            return frames.count==lines.count ? frames : nil
        }
        let extended=[7,9].contains(protocolNumber)
        var frames=[ECUFrame](), pending=[UInt32:[String]]()
        for line in lines {
            let fields=line.split(whereSeparator:{$0==" " || $0=="\t"})
            guard fields.count>=3,let source=hex(fields[0],width:extended ? 8 : 3),
                  source <= (extended ? 0x1FFFFFFF : 0x7FF),
                  let pci=hex(fields[1],width:2) else{return nil}
            switch pci>>4 {
            case 0:
                guard pending[source]==nil,let frame=canSingle(line,extended:extended) else{return nil}
                frames.append(frame)
            case 1:
                guard pending[source]==nil else{return nil}
                pending[source]=[line]
            case 2:
                guard var group=pending[source] else{return nil}
                group.append(line)
                if let frame=canMulti(group,extended:extended) {
                    frames.append(frame);pending.removeValue(forKey:source)
                } else {pending[source]=group}
            default:return nil
            }
        }
        return pending.isEmpty && !frames.isEmpty ? frames : nil
    }
}

// ISO 14230 addressed physical response, checksum included.
extension ECUIdentity {
    static func kwpPhysical(_ line:String)->ECUFrame? {
        guard line.utf8.count<=1024 else{return nil}
        let fields=line.split(whereSeparator:{$0==" " || $0=="\t"})
        guard (5...260).contains(fields.count) else{return nil}
        let bytes=fields.compactMap{hex($0,width:2).map{UInt8($0)}}
        guard bytes.count==fields.count,bytes[0]&0xC0==0x80,bytes[1]==0xF1,
              bytes.dropLast().reduce(UInt8(0),{$0 &+ $1})==bytes.last else{return nil}
        let shortLength=Int(bytes[0]&0x3F)
        let start=shortLength==0 ? 4 : 3
        let length=shortLength==0 ? Int(bytes[3]) : shortLength
        guard length>0,bytes.count==start+length+1 else{return nil}
        return ECUFrame(source:UInt32(bytes[2]),payload:Array(bytes[start..<(start+length)]))
    }
}

// Fixed, read-only identification and opt-in hybrid snapshot on ISO 15765-4 11/500.
// Adapter headers are restored before the ordinary polling loop resumes.
enum NXStep:String {
    case mg1="2161",mg2="2162",torque1="2167",torque2="2168"
    case inv1="2170",inv2="2171",pump="2175",fan="219B"
    case voltage="ATRV", headers="ATH1", sources="0100", vin="0902"
    case second="0120",third="0140"
    case target="ATSH7E2", codes="03", layout="2192", blocks="2181", temperatures="2187"
    case current="218A", charge="015B", broadcast="ATSH7DF", finish="ATH0"
}

enum NXIdentification {
    static func profile(_ frames:[ECUFrame])->String? {
        guard !frames.isEmpty else{return nil}
        var ids=Set<[UInt8]>()
        for frame in frames {
            let bytes=frame.payload
            guard (0x7E8...0x7EF).contains(frame.source),bytes.count==20,
                  bytes.starts(with:[0x49,2,1]) else{return nil}
            let vin=Array(bytes.dropFirst(3))
            guard vin.allSatisfy({ (48...57).contains($0) || ((65...90).contains($0) && ![73,79,81].contains($0)) }) else{return nil}
            ids.insert(vin)
        }
        guard ids.count==1,let vin=ids.first else{return nil}
        let prefix=String(decoding:vin.prefix(8),as:UTF8.self)
        return ["JTJYWRBZ","JTJZWRBZ","JTJBJRBZ"].contains(prefix) ? "Lexus NX 300h" : nil
    }
}

// Candidate Toyota layout. Never infer block count from payload length alone.
struct NXBatteryScan {
    private(set) var hasLayout=false
    private(set) var volts=[Double]()
    private(set) var temperatures=[Double]()
    private(set) var amps:Double?
    private(set) var soc:Double?
    private(set) var captured:Date?
    private(set) var reportedLow:Double?
    private(set) var reportedHigh:Double?
    private(set) var rawResponses=[String]()
    private var acceptedSteps=0
    private var startedUptime:TimeInterval?
    private(set) var acquisitionDuration:TimeInterval?
    private static let sequence:[NXStep]=[.layout,.blocks,.temperatures,.current,.charge]
    // Completion describes the implemented transaction, not full OEM coverage.
    var complete:Bool {
        acceptedSteps == Self.sequence.count && hasLayout && volts.count==17 && temperatures.count==3 && amps != nil && soc != nil
    }
    var temperatureCoverage:String { "\(temperatures.count) из 6 значений; соответствие датчикам не подтверждено" }
    static var requestCount:Int { sequence.count }
    var responseProgress:String { "\(acceptedSteps) / \(Self.sequence.count)" }
    mutating func receive(_ step:NXStep,frames:[ECUFrame])->Bool {
        guard Self.sequence.indices.contains(acceptedSteps),Self.sequence[acceptedSteps]==step,
              frames.count==1,let frame=frames.first,frame.source==0x7EA,
              let pid=UInt8(step.rawValue.suffix(2),radix:16),
              frame.payload.starts(with:[step == .charge ? 0x41 : 0x61,pid]) else{return false}
        let data=Array(frame.payload.dropFirst(2))
        func word(_ i:Int)->Double {Double(data[i])*256+Double(data[i+1])}
        func voltage(_ i:Int)->Double {word(i)*79.99/65535}
        switch step {
        case .layout:
            guard data.count>=7,data[6]==17,data[2]<17,data[5]<17 else{return false}
            let candidateLow=voltage(0),candidateHigh=voltage(3)
            guard candidateLow>0,candidateHigh>=candidateLow,candidateHigh<30 else{return false}
            reportedLow=candidateLow;reportedHigh=candidateHigh
            startedUptime=ProcessInfo.processInfo.systemUptime
            hasLayout=true
        case .blocks:
            guard hasLayout,data.count>=34 else{return false}
            let list=(0..<17).map{voltage(2*$0)}
            guard let minV=list.min(),let maxV=list.max(),minV>0,maxV<30,
                  let low=reportedLow,let high=reportedHigh,
                  abs(minV-low)<1,abs(maxV-high)<1 else{return false}
            volts=list
        case .temperatures:
            guard data.count>=8 else{return false}
            let list=[2,4,6].map{word($0)*255.9/65535-50}
            guard [2,4,6].allSatisfy({word($0)>0 && word($0)<65535}),
                  list.allSatisfy({(-50...120).contains($0)}) else{return false}
            temperatures=list
        case .current:
            guard data.count>=2,word(0)>0,word(0)<65535 else{return false}
            amps=word(0)/100-327.68
        case .charge:
            guard data.count==1 else{return false}
            soc=Double(data[0])*100/255
            captured=Date()
            if let start=startedUptime {acquisitionDuration=max(0,ProcessInfo.processInfo.systemUptime-start)}
        default:return false
        }
        rawResponses.append(step.rawValue+" → 7EA "+frame.payload.map{String(format:"%02X",Int($0))}.joined(separator:" "))
        acceptedSteps += 1
        return true
    }
}

extension NXBatteryScan {
    var summary:String {
        guard complete,let time=captured,let current=amps,let charge=soc else{return ""}
        var lines=["NX Control · 7EA · экспериментальные данные, не сверены с Techstream",
                   time.formatted(date:.abbreviated,time:.standard),
                   String(format:"SOC %.1f %% · ток %.2f А",charge,current)]
        lines.append("Температурное покрытие: "+temperatureCoverage)
        if let duration=acquisitionDuration {lines.append(String(format:"Интервал опроса %.1f с · параметры считаны последовательно",duration))}
        for (i,t) in temperatures.enumerated() {lines.append(String(format:"Температура %d (эксп., номер TB не подтверждён) · %.1f °C",i+1,t))}
        for (i,v) in volts.enumerated() {lines.append(String(format:"B%d · %.3f В",i+1,v))}
        if let low=volts.min(),let high=volts.max() {
            lines.append(String(format:"Разброс %.0f мВ",(high-low)*1000))
        }
        if let low=reportedLow,let high=reportedHigh {
            lines.append(String(format:"Экстремумы ЭБУ (отдельный запрос): %.3f–%.3f В",low,high))
        }
        lines.append("Экстремумы ЭБУ и список блоков получены в разное время; совпадение не гарантировано.")
        lines.append("Ответы ЭБУ без транспортных заголовков")
        lines += rawResponses
        return lines.joined(separator:"\n")
    }
}

// Separate requests keep unsupported groups independent. No actuator commands.
enum NXDriveGroup:String,CaseIterable {
    case motors="MG1 и MG2"
    case inverter="Инвертор и помпа"
    case cooling="Охлаждение ВВБ"

    var steps:[NXStep] {
        switch self {
        case .motors:return [.mg1,.mg2,.torque1,.torque2]
        case .inverter:return [.inv1,.inv2,.pump]
        case .cooling:return [.temperatures,.fan]
        }
    }
}

struct NXDriveSnapshot {
    struct Field {
        let name:String
        let value:String
    }
    let group:NXDriveGroup
    private(set) var fields=[Field]()
    private(set) var responses=[String]()
    private(set) var captured:Date?
    init(_ group:NXDriveGroup){self.group=group}

    var next:NXStep? {
        let steps=group.steps
        return steps.indices.contains(responses.count) ? steps[responses.count] : nil
    }
    mutating func receive(_ step:NXStep,frames:[ECUFrame])->Bool {
        guard step==next,frames.count==1,let frame=frames.first,frame.source==0x7EA,
              let pid=UInt8(step.rawValue.suffix(2),radix:16),
              frame.payload.starts(with:[0x61,pid]) else{return false}
        let d=Array(frame.payload.dropFirst(2))
        func word(_ i:Int)->Int {Int(d[i])*256+Int(d[i+1])}
        func temp(_ byte:UInt8)->String {String(Int(byte)-40)+" °C"}
        var values=[Field]()
        func add(_ name:String,_ value:String){values.append(Field(name:name,value:value))}
        switch step {
        case .mg1,.mg2:
            guard d.count>=5,d[0] != 255,(1..<65535).contains(word(3)) else{return false}
            let motor=step == .mg1 ? "MG1" : "MG2"
            add(motor+" · обороты",String(word(3)-32768)+" об/мин")
            add(motor+" · температура",temp(d[0]))
        case .torque1,.torque2:
            guard d.count>=5,(1..<65535).contains(word(0)) else{return false}
            let motor=step == .torque1 ? "MG1" : "MG2"
            add(motor+" · момент",String(format:"%.2f Н·м",Double(word(0))/8-4096))
        case .inv1,.inv2:
            guard d.count>=4,d[0] != 255 else{return false}
            add(step == .inv1 ? "Инвертор MG1" : "Инвертор MG2",temp(d[0]))
        case .pump:
            guard d.count>=4,d[3] != 255,word(1) != 65535 else{return false}
            add("Охлаждающая жидкость",temp(d[3]))
            add("Помпа инвертора",String(word(1))+" об/мин")
        case .temperatures:
            guard d.count>=8 else{return false}
            for offset in [0,2,4,6] {
                let t=Double(word(offset))*255.9/65535-50
                guard (1..<65535).contains(word(offset)),(-50...120).contains(t) else{return false}
                add(offset==0 ? "Воздух на входе" : "Температура \(offset/2) (номер TB не подтверждён)",String(format:"%.1f °C",t))
            }
        case .fan:
            guard d.count>=2,d[1]<=6 else{return false}
            add("Режим вентилятора",String(d[1])+" / 6")
        default:return false
        }
        fields.append(contentsOf:values)
        let bytes=frame.payload.map{String(format:"%02X",Int($0))}.joined(separator:" ")
        responses.append(step.rawValue+" → 7EA "+bytes)
        if next==nil {captured=Date()}
        return true
    }

    var report:String {
        guard let time=captured else{return ""}
        var lines=["NX Control · "+group.rawValue,time.formatted(date:.abbreviated,time:.standard),
                   "Экспериментальная расшифровка. Требуется сверка с Techstream."]
        lines+=fields.map{$0.name+" · "+$0.value}
        if group.steps.contains(.torque1) || group.steps.contains(.torque2) {lines.append("Момент MG1/MG2: формула не подтверждена; не использовать для оценки исправности.")}
        if group.steps.contains(.temperatures) {lines.append("Температуры: соответствие каналам Techstream не подтверждено.")}
        lines.append("Ответы ЭБУ без транспортных заголовков")
        lines+=responses
        return lines.joined(separator:"\n")
    }
}

// Separate, fixed read-only transactions. No arbitrary request strings from the UI.
enum NXModule:String,CaseIterable {
    case abs="ABS",srs="SRS",body="Кузовная электроника",tpms="TPMS"
    var address:UInt32 {
        switch self {case .abs:return 0x7B8;case .srs:return 0x788;default:return 0x758}
    }
    var extensionByte:UInt8? {
        switch self {case .tpms:return 0x2A;case .body:return 0x40;default:return nil}
    }
    var sequence:[String] {
        let header=String(format:"ATSH%03X",address-8)
        var commands=["ATRV","ATH1",header]
        if let ext=extensionByte {commands.append(String(format:"ATCEA%02X",Int(ext)))}
        if self == .tpms {commands+=["2130","2116"]}
        commands.append("1902FF")
        if extensionByte != nil {commands.append("ATCEA")}
        return commands+["ATSH7DF","ATH0"]
    }
}

struct NXModuleScan {
    let module:NXModule
    private var cursor=0
    private(set) var details=[String]()
    private(set) var decodedCount=0
    private(set) var requestCount=0
    private(set) var replies=[String]()
    private(set) var captured:Date?
    init(_ target:NXModule){module=target}
    var next:String? {
        let steps=module.sequence
        return steps.indices.contains(cursor) ? steps[cursor] : nil
    }
    var report:String {
        guard let date=captured else{return ""}
        var lines=["NX Control · "+module.rawValue+" · экспериментальный опрос",
                   date.formatted(date:.abbreviated,time:.standard)]
        lines.append("Отсутствие кодов не подтверждает исправность систем.")
        if module == .tpms {lines.append("Положение датчиков неизвестно. Для проверки давления используй манометр.")}
        return (lines+details+replies).joined(separator:"\n")
    }

    // Extended ISO-TP carries the target byte before each PCI. Its first frame
    // contains five data bytes and each consecutive frame carries up to six.
    private func payload(_ raw:String)->[UInt8]? {
        guard let ext=module.extensionByte else {
            guard let frames=ECUIdentity.transcript(raw,protocolNumber:6),frames.count==1,
                  let frame=frames.first,frame.source==module.address else{return nil}
            return frame.payload
        }
        let lines=raw.split(whereSeparator:{$0.isNewline})
        guard (1...64).contains(lines.count) else{return nil}
        var total=0,result=[UInt8]()
        for (i,line) in lines.enumerated(){
            let fields=line.split(whereSeparator:{$0.isWhitespace})
            guard (4...9).contains(fields.count),
                  ECUIdentity.hex(fields[0],width:3)==module.address else{return nil}
            let b=fields.dropFirst().compactMap{ECUIdentity.hex($0,width:2).map{UInt8($0)}}
            guard b.count==fields.count-1,b[0]==ext else{return nil}
            if i==0 {
                if (1...6).contains(b[1]) {
                    let count=Int(b[1])
                    guard lines.count==1,b.count>=count+2 else{return nil}
                    return Array(b.dropFirst(2).prefix(count))
                }
                guard b.count==8,b[1]>>4==1 else{return nil}
                total=Int(b[1]&15)*256+Int(b[2])
                guard (7...383).contains(total) else{return nil}
                result=Array(b.dropFirst(3))
            } else {
                let need=min(6,total-result.count)
                guard need>0,b[1]==UInt8(0x20|(i&15)),b.count>=need+2 else{return nil}
                result.append(contentsOf:b.dropFirst(2).prefix(need))
            }
        }
        return result.count==total ? result : nil
    }

    private func codes(_ b:[UInt8])->[String]? {
        guard b.count>=3,b.starts(with:[0x59,0x02]),b[2] != 0,(b.count-3)%4==0 else{return nil}
        if b.count==3 {return ["UDS · по доступной маске статусов кодов нет"]}
        var rows=[String]()
        for i in stride(from:3,to:b.count,by:4) {
            let status=b[i+3]
            guard status != 0,(status & b[2])==status else{return nil}
            let code=b[i...i+2].map{String(format:"%02X",Int($0))}.joined()
            guard code != "000000" else{return nil}
            var flags=[String]()
            if status & 1 != 0 {flags.append("тест не пройден")}
            if status & 4 != 0 {flags.append("ожидает подтверждения")}
            if status & 8 != 0 {flags.append("подтверждён")}
            let state=String(format:"статус %02X",Int(status))
            rows.append((["DTC "+code,state]+flags).joined(separator:" · "))
            if let hint=Glossary.candidate(b[i],b[i+1],module:module){rows.append(hint)}
        }
        return rows
    }

    private func decode(_ request:String,_ b:[UInt8])->[String]? {
        if b.count==3,b[0]==0x7F,b[1]==(request=="1902FF" ? 0x19 : 0x21) {
            return [request+String(format:" · отрицательный ответ %02X",Int(b[2]))]
        }
        if request=="1902FF" {return codes(b)}
        let pressure=request=="2130"
        guard module == .tpms,(6...7).contains(b.count),b[0]==0x61,b[1]==(pressure ? 0x30 : 0x16) else{return nil}
        var values=[String]()
        for (i,byte) in b.dropFirst(2).enumerated(){
            let label="Датчик \(i+1) · "+(pressure ? "давление " : "температура ")
            if byte==0 || byte==255 || (pressure && byte<29) || (!pressure && byte>190) {
                values.append(label+"—")
            } else {
                let value=pressure ? String(format:"%.2f бар",Double(byte)/58-0.5) : "\(Int(byte)-40) °C"
                values.append(label+value)
            }
        }
        return values
    }

    mutating func accept(_ request:String,raw:String)->Bool {
        guard request==next else{return false}
        if !request.hasPrefix("AT") {
            requestCount+=1
            if let bytes=payload(raw) {
                let hex=bytes.map{String(format:"%02X",Int($0))}.joined(separator:" ")
                replies.append(request+" → "+hex)
                if let result=decode(request,bytes) {
                    if bytes.first != 0x7F {decodedCount+=1}
                    details+=result
                } else {details.append(request+" · формат ответа не подтверждён")}
            } else {
                details.append(request+" · нет подтверждённого ответа")
            }
        }
        cursor+=1
        if next==nil {captured=Date()}
        return true
    }
}

// Only named UART mappings. Never infer a writable channel from arbitrary properties.
enum BLEUART: String, CaseIterable {
    case ffe = "FFE0", fff = "FFF0", nordic = "6E400001-B5A3-F393-E0A9-E50E24DCCA9E"
    var title:String { self == .nordic ? "Nordic UART" : rawValue }
    var ports:(String,String) {
        switch self {
        case .ffe:return ("FFE1","FFE1")
        case .fff:return ("FFF2","FFF1")
        case .nordic:return ("6E400002-B5A3-F393-E0A9-E50E24DCCA9E","6E400003-B5A3-F393-E0A9-E50E24DCCA9E")
        }
    }
    func match(_ channels:[(String,Bool,Bool)]) -> (Int,Int)? {
        let (w,r)=ports
        let a=channels.indices.filter{channels[$0].0==w}
        let b=channels.indices.filter{channels[$0].0==r}
        guard a.count==1,b.count==1,channels[a[0]].1,channels[b[0]].2 else{return nil}
        return (a[0],b[0])
    }
}
