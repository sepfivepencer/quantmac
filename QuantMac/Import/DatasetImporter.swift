import Foundation

enum DatasetImporter {
    static func load(url: URL) throws -> ImportedDataset {
        let ext = url.pathExtension.lowercased()
        switch ext {
        case "csv", "tsv", "txt":
            return try loadCSV(url: url)
        case "json":
            return try loadJSON(url: url)
        case "xlsx":
            return try loadXLSX(url: url)
        case "xls":
            throw QuantError.parseFailed("暂不支持旧版 .xls，请另存为 .xlsx、CSV 或 JSON。")
        default:
            throw QuantError.unsupportedFormat(ext.isEmpty ? "unknown" : ext)
        }
    }

    static func loadCSV(url: URL) throws -> ImportedDataset {
        let text = try readText(url)
        let rows = CSVParser.parse(text)
        guard !rows.isEmpty else { throw QuantError.emptyFile }
        return try TableMapper.dataset(
            tables: [(url.deletingPathExtension().lastPathComponent, rows)],
            sourceName: url.lastPathComponent,
            sourcePath: url.path
        )
    }

    static func loadJSON(url: URL) throws -> ImportedDataset {
        let data = try Data(contentsOf: url)
        let object = try JSONSerialization.jsonObject(with: data)
        var tables: [(String, [[String]])] = []

        if let array = objectArray(object) {
            tables.append(("json", table(from: array)))
        } else if let dict = object as? [String: Any] {
            if let equity = objectArray(dict["equity"]) ?? objectArray(dict["nav"]) ?? objectArray(dict["prices"]) {
                tables.append(("equity", table(from: equity)))
            }
            if let trades = objectArray(dict["trades"]) ?? objectArray(dict["blotter"]) ?? objectArray(dict["fills"]) {
                tables.append(("trades", table(from: trades)))
            }
            if let positions = objectArray(dict["positions"]) ?? objectArray(dict["holdings"]) {
                tables.append(("positions", table(from: positions)))
            }
            if let nested = objectArray(dict["data"]) {
                tables.append(("data", table(from: nested)))
            }
            if tables.isEmpty {
                // Single-object metric dump is not a report table.
                throw QuantError.parseFailed("JSON 需要是对象数组，或包含 equity / trades / positions 字段。")
            }
        } else {
            throw QuantError.parseFailed("无法识别的 JSON 结构。")
        }

        return try TableMapper.dataset(
            tables: tables,
            sourceName: url.lastPathComponent,
            sourcePath: url.path
        )
    }

    static func loadXLSX(url: URL) throws -> ImportedDataset {
        let extracted = try unzipXLSX(url)
        defer { try? FileManager.default.removeItem(at: extracted) }
        let shared = parseSharedStrings(at: extracted.appendingPathComponent("xl/sharedStrings.xml"))
        let sheets = worksheetPaths(in: extracted)
        var tables: [(String, [[String]])] = []
        for sheet in sheets {
            let rows = parseWorksheet(at: sheet.url, sharedStrings: shared)
            if !rows.isEmpty {
                tables.append((sheet.name, rows))
            }
        }
        guard !tables.isEmpty else { throw QuantError.emptyFile }
        return try TableMapper.dataset(
            tables: tables,
            sourceName: url.lastPathComponent,
            sourcePath: url.path
        )
    }

    private static func readText(_ url: URL) throws -> String {
        let data = try Data(contentsOf: url)
        if let text = String(data: data, encoding: .utf8) {
            return text.hasPrefix("\u{FEFF}") ? String(text.dropFirst()) : text
        }
        if let text = String(data: data, encoding: .utf16) { return text }
        throw QuantError.parseFailed("无法按 UTF-8 读取文件。")
    }

    private static func objectArray(_ value: Any?) -> [[String: Any]]? {
        guard let value else { return nil }
        if let array = value as? [[String: Any]] { return array }
        if let array = value as? [Any] {
            let mapped = array.compactMap { item -> [String: Any]? in
                if let dict = item as? [String: Any] { return dict }
                if let dict = item as? NSDictionary {
                    var out: [String: Any] = [:]
                    for (key, val) in dict {
                        if let key = key as? String { out[key] = val }
                    }
                    return out
                }
                return nil
            }
            return mapped.isEmpty ? nil : mapped
        }
        return nil
    }

    private static func table(from objects: [[String: Any]]) -> [[String]] {
        var headers: [String] = []
        for object in objects {
            for key in object.keys where !headers.contains(key) {
                headers.append(key)
            }
        }
        headers.sort()
        var rows = [headers]
        for object in objects {
            rows.append(headers.map { stringify(object[$0]) })
        }
        return rows
    }

    private static func stringify(_ value: Any?) -> String {
        guard let value else { return "" }
        if value is NSNull { return "" }
        if let n = value as? NSNumber { return n.stringValue }
        if let s = value as? String { return s }
        return String(describing: value)
    }

    private static func unzipXLSX(_ url: URL) throws -> URL {
        let dest = FileManager.default.temporaryDirectory.appendingPathComponent("quantmac-xlsx-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dest, withIntermediateDirectories: true)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        process.arguments = ["-qq", "-o", url.path, "-d", dest.path]
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            process.waitUntilExit()
            guard process.terminationStatus == 0 else {
                throw QuantError.parseFailed("无法解压 Excel 文件。")
            }
            return dest
        } catch {
            try? FileManager.default.removeItem(at: dest)
            throw error
        }
    }

    private static func worksheetPaths(in root: URL) -> [(name: String, url: URL)] {
        let workbook = root.appendingPathComponent("xl/workbook.xml")
        let rels = root.appendingPathComponent("xl/_rels/workbook.xml.rels")
        var names: [String: String] = [:]
        if let xml = try? String(contentsOf: workbook, encoding: .utf8) {
            let pattern = #"name="([^"]+)".*?r:id="([^"]+)""#
            if let regex = try? NSRegularExpression(pattern: pattern) {
                let range = NSRange(xml.startIndex..., in: xml)
                regex.enumerateMatches(in: xml, range: range) { match, _, _ in
                    guard let match, match.numberOfRanges == 3,
                          let nameRange = Range(match.range(at: 1), in: xml),
                          let idRange = Range(match.range(at: 2), in: xml) else { return }
                    names[String(xml[idRange])] = String(xml[nameRange])
                }
            }
        }
        var targets: [String: String] = [:]
        if let xml = try? String(contentsOf: rels, encoding: .utf8) {
            let pattern = #"Id="([^"]+)"[^>]*Target="([^"]+)""#
            if let regex = try? NSRegularExpression(pattern: pattern) {
                let range = NSRange(xml.startIndex..., in: xml)
                regex.enumerateMatches(in: xml, range: range) { match, _, _ in
                    guard let match, match.numberOfRanges == 3,
                          let idRange = Range(match.range(at: 1), in: xml),
                          let targetRange = Range(match.range(at: 2), in: xml) else { return }
                    targets[String(xml[idRange])] = String(xml[targetRange])
                }
            }
        }
        var sheets: [(String, URL)] = []
        if !targets.isEmpty {
            for (id, target) in targets.sorted(by: { $0.key < $1.key }) {
                let cleaned = target.replacingOccurrences(of: "/xl/", with: "").replacingOccurrences(of: "xl/", with: "")
                let url = root.appendingPathComponent("xl").appendingPathComponent(cleaned)
                if FileManager.default.fileExists(atPath: url.path) {
                    sheets.append((names[id] ?? cleaned, url))
                }
            }
        }
        if sheets.isEmpty {
            let fallback = root.appendingPathComponent("xl/worksheets/sheet1.xml")
            if FileManager.default.fileExists(atPath: fallback.path) {
                sheets.append(("sheet1", fallback))
            }
        }
        return sheets
    }

    private static func parseSharedStrings(at url: URL) -> [String] {
        guard let data = try? Data(contentsOf: url) else { return [] }
        let parser = SharedStringsParser()
        let xml = XMLParser(data: data)
        xml.delegate = parser
        xml.parse()
        return parser.strings
    }

    private static func parseWorksheet(at url: URL, sharedStrings: [String]) -> [[String]] {
        guard let data = try? Data(contentsOf: url) else { return [] }
        let parser = WorksheetParser(sharedStrings: sharedStrings)
        let xml = XMLParser(data: data)
        xml.delegate = parser
        xml.parse()
        return parser.rows
    }
}

private final class SharedStringsParser: NSObject, XMLParserDelegate {
    var strings: [String] = []
    private var current = ""
    private var inText = false
    private var inSI = false

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        if elementName == "si" {
            inSI = true
            current = ""
        }
        if elementName == "t" { inText = true }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if inSI && inText { current += string }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        if elementName == "t" { inText = false }
        if elementName == "si" {
            strings.append(current)
            inSI = false
        }
    }
}

private final class WorksheetParser: NSObject, XMLParserDelegate {
    let sharedStrings: [String]
    var rows: [[String]] = []
    private var currentRow: [Int: String] = [:]
    private var currentCol = 0
    private var currentType = ""
    private var currentValue = ""
    private var inValue = false
    private var inInline = false
    private var maxCol = 0

    init(sharedStrings: [String]) {
        self.sharedStrings = sharedStrings
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        if elementName == "row" {
            currentRow = [:]
        }
        if elementName == "c" {
            currentType = attributeDict["t"] ?? ""
            currentValue = ""
            if let ref = attributeDict["r"] {
                currentCol = columnIndex(ref)
                maxCol = max(maxCol, currentCol)
            }
        }
        if elementName == "v" || elementName == "t" {
            inValue = true
            if elementName == "t" { inInline = true }
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if inValue { currentValue += string }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        if elementName == "v" || elementName == "t" {
            inValue = false
        }
        if elementName == "c" {
            var value = currentValue
            if currentType == "s", let idx = Int(currentValue), idx >= 0, idx < sharedStrings.count {
                value = sharedStrings[idx]
            }
            currentRow[currentCol] = value
            currentType = ""
            currentValue = ""
            inInline = false
        }
        if elementName == "row" {
            if currentRow.isEmpty { return }
            let width = max(maxCol, currentRow.keys.max() ?? 0)
            var line: [String] = []
            for i in 0...width {
                line.append(currentRow[i] ?? "")
            }
            if line.contains(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }) {
                rows.append(line)
            }
        }
    }

    private func columnIndex(_ ref: String) -> Int {
        let letters = ref.prefix { $0.isLetter }
        var result = 0
        for ch in letters.uppercased() {
            guard let ascii = ch.asciiValue else { continue }
            result = result * 26 + Int(ascii - 64)
        }
        return max(result - 1, 0)
    }
}
