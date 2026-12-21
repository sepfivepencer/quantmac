import Foundation

enum TableMapper {
    static func dataset(
        tables: [(name: String, rows: [[String]])],
        sourceName: String,
        sourcePath: String
    ) throws -> ImportedDataset {
        var equity: [EquityPoint] = []
        var trades: [Trade] = []
        var positions: [Position] = []
        var notes: [String] = []

        for table in tables {
            guard let header = table.rows.first, table.rows.count > 1 else { continue }
            let body = Array(table.rows.dropFirst())
            let kind = classify(headers: header, sheetName: table.name)
            switch kind {
            case .trades:
                trades.append(contentsOf: mapTrades(headers: header, rows: body))
                notes.append("识别工作表/表「\(table.name)」为成交明细。")
            case .positions:
                positions.append(contentsOf: mapPositions(headers: header, rows: body))
                notes.append("识别工作表/表「\(table.name)」为持仓。")
            case .equity:
                equity.append(contentsOf: mapEquity(headers: header, rows: body))
                notes.append("识别工作表/表「\(table.name)」为净值/价格序列。")
            case .unknown:
                if let inferred = infer(headers: header, rows: body) {
                    switch inferred.kind {
                    case .trades: trades.append(contentsOf: inferred.trades)
                    case .positions: positions.append(contentsOf: inferred.positions)
                    case .equity: equity.append(contentsOf: inferred.equity)
                    case .unknown: break
                    }
                    notes.append("根据列名推断「\(table.name)」为\(inferred.label)。")
                } else {
                    notes.append("未能识别「\(table.name)」的列结构，已跳过。")
                }
            }
        }

        equity.sort { $0.date < $1.date }
        trades.sort { $0.date < $1.date }

        if equity.isEmpty, !trades.isEmpty {
            equity = reconstructEquity(from: trades)
            if !equity.isEmpty {
                notes.append("未提供净值序列，已按成交盈亏从 100 的初始净值重建权益曲线。")
            }
        }

        if positions.isEmpty, !trades.isEmpty {
            positions = reconstructPositions(from: trades)
            if !positions.isEmpty {
                notes.append("未提供持仓表，已按成交数量轧差得到净持仓。")
            }
        }

        let dataset = ImportedDataset(
            sourceName: sourceName,
            sourcePath: sourcePath,
            importedAt: Date(),
            equity: equity,
            trades: trades,
            positions: positions,
            notes: notes
        )
        if dataset.isEmpty {
            throw QuantError.emptyFile
        }
        return dataset
    }

    private enum TableKind {
        case equity, trades, positions, unknown
    }

    private static func classify(headers: [String], sheetName: String) -> TableKind {
        let name = ColumnAlias.normalize(sheetName)
        if name.contains("trade") || name.contains("blotter") || name.contains("成交") || name.contains("fill") {
            return .trades
        }
        if name.contains("position") || name.contains("holding") || name.contains("持仓") {
            return .positions
        }
        if name.contains("equity") || name.contains("nav") || name.contains("净值") || name.contains("price") {
            return .equity
        }
        let hasSymbol = ColumnAlias.index(in: headers, aliases: ColumnAlias.symbol) != nil
        let hasQty = ColumnAlias.index(in: headers, aliases: ColumnAlias.quantity) != nil
        let hasSide = ColumnAlias.index(in: headers, aliases: ColumnAlias.side) != nil
        let hasPnL = ColumnAlias.index(in: headers, aliases: ColumnAlias.pnl) != nil
        let hasDate = ColumnAlias.index(in: headers, aliases: ColumnAlias.date) != nil
        let hasEquity = ColumnAlias.index(in: headers, aliases: ColumnAlias.equity) != nil
        let hasClose = ColumnAlias.index(in: headers, aliases: ColumnAlias.close) != nil
        let hasMV = ColumnAlias.index(in: headers, aliases: ColumnAlias.marketValue) != nil

        if hasSymbol && hasQty && (hasSide || hasPnL || ColumnAlias.index(in: headers, aliases: ColumnAlias.price) != nil) && hasDate {
            return .trades
        }
        if hasSymbol && hasQty && !hasDate && (hasMV || ColumnAlias.index(in: headers, aliases: ColumnAlias.avgCost) != nil) {
            return .positions
        }
        if hasDate && (hasEquity || hasClose) {
            return .equity
        }
        return .unknown
    }

    private static func infer(headers: [String], rows: [[String]]) -> (kind: TableKind, label: String, equity: [EquityPoint], trades: [Trade], positions: [Position])? {
        let trades = mapTrades(headers: headers, rows: rows)
        if trades.count >= max(1, rows.count / 3) {
            return (.trades, "成交明细", [], trades, [])
        }
        let equity = mapEquity(headers: headers, rows: rows)
        if equity.count >= max(1, rows.count / 3) {
            return (.equity, "净值序列", equity, [], [])
        }
        let positions = mapPositions(headers: headers, rows: rows)
        if !positions.isEmpty {
            return (.positions, "持仓", [], [], positions)
        }
        return nil
    }

    private static func value(_ row: [String], _ index: Int?) -> String {
        guard let index, index < row.count else { return "" }
        return row[index]
    }

    static func mapEquity(headers: [String], rows: [[String]]) -> [EquityPoint] {
        let dateIdx = ColumnAlias.index(in: headers, aliases: ColumnAlias.date)
        let equityIdx = ColumnAlias.index(in: headers, aliases: ColumnAlias.equity)
            ?? ColumnAlias.index(in: headers, aliases: ColumnAlias.close)
        let symbolIdx = ColumnAlias.index(in: headers, aliases: ColumnAlias.symbol)
        guard let equityIdx else { return [] }
        var points: [EquityPoint] = []
        for (offset, row) in rows.enumerated() {
            guard let equity = Formatters.parseNumber(value(row, equityIdx)) else { continue }
            let date: Date
            if let parsed = Formatters.parseDate(value(row, dateIdx)) {
                date = parsed
            } else {
                date = Date(timeIntervalSince1970: TimeInterval(offset * 86_400))
            }
            let symbol = value(row, symbolIdx)
            points.append(EquityPoint(date: date, equity: equity, symbol: symbol.isEmpty ? nil : symbol))
        }
        return points
    }

    static func mapTrades(headers: [String], rows: [[String]]) -> [Trade] {
        let dateIdx = ColumnAlias.index(in: headers, aliases: ColumnAlias.date)
        let symbolIdx = ColumnAlias.index(in: headers, aliases: ColumnAlias.symbol)
        let sideIdx = ColumnAlias.index(in: headers, aliases: ColumnAlias.side)
        let qtyIdx = ColumnAlias.index(in: headers, aliases: ColumnAlias.quantity)
        let priceIdx = ColumnAlias.index(in: headers, aliases: ColumnAlias.price)
        let pnlIdx = ColumnAlias.index(in: headers, aliases: ColumnAlias.pnl)
        let feeIdx = ColumnAlias.index(in: headers, aliases: ColumnAlias.fee)
        guard symbolIdx != nil || pnlIdx != nil else { return [] }
        var trades: [Trade] = []
        for (offset, row) in rows.enumerated() {
            let symbol = value(row, symbolIdx)
            let qty = Formatters.parseNumber(value(row, qtyIdx)) ?? 0
            let price = Formatters.parseNumber(value(row, priceIdx)) ?? 0
            let pnl = Formatters.parseNumber(value(row, pnlIdx))
            if symbol.isEmpty && pnl == nil { continue }
            let date = Formatters.parseDate(value(row, dateIdx)) ?? Date(timeIntervalSince1970: TimeInterval(offset * 86_400))
            var side = value(row, sideIdx)
            if side.isEmpty {
                side = qty < 0 ? "SELL" : "BUY"
            }
            trades.append(
                Trade(
                    date: date,
                    symbol: symbol.isEmpty ? "—" : symbol,
                    side: side.uppercased(),
                    quantity: qty,
                    price: price,
                    pnl: pnl,
                    fee: Formatters.parseNumber(value(row, feeIdx))
                )
            )
        }
        return trades
    }

    static func mapPositions(headers: [String], rows: [[String]]) -> [Position] {
        let symbolIdx = ColumnAlias.index(in: headers, aliases: ColumnAlias.symbol)
        let qtyIdx = ColumnAlias.index(in: headers, aliases: ColumnAlias.quantity)
        let costIdx = ColumnAlias.index(in: headers, aliases: ColumnAlias.avgCost)
        let mvIdx = ColumnAlias.index(in: headers, aliases: ColumnAlias.marketValue)
        let priceIdx = ColumnAlias.index(in: headers, aliases: ColumnAlias.close)
        guard let symbolIdx else { return [] }
        var positions: [Position] = []
        for row in rows {
            let symbol = value(row, symbolIdx)
            if symbol.isEmpty { continue }
            let qty = Formatters.parseNumber(value(row, qtyIdx)) ?? 0
            positions.append(
                Position(
                    symbol: symbol,
                    quantity: qty,
                    avgCost: Formatters.parseNumber(value(row, costIdx)),
                    marketValue: Formatters.parseNumber(value(row, mvIdx)),
                    lastPrice: Formatters.parseNumber(value(row, priceIdx))
                )
            )
        }
        return positions
    }

    static func reconstructEquity(from trades: [Trade]) -> [EquityPoint] {
        let withPnL = trades.filter { $0.pnl != nil }
        guard !withPnL.isEmpty else { return [] }
        var equity = 100.0
        var points: [EquityPoint] = [
            EquityPoint(date: withPnL[0].date, equity: equity, symbol: nil)
        ]
        var grouped: [(Date, Double)] = []
        for trade in withPnL {
            let day = Calendar.current.startOfDay(for: trade.date)
            if let last = grouped.last, Calendar.current.isDate(last.0, inSameDayAs: day) {
                grouped[grouped.count - 1].1 += trade.pnl ?? 0
            } else {
                grouped.append((day, trade.pnl ?? 0))
            }
        }
        for (date, pnl) in grouped {
            equity += pnl
            points.append(EquityPoint(date: date, equity: equity, symbol: nil))
        }
        return points
    }

    static func reconstructPositions(from trades: [Trade]) -> [Position] {
        var qty: [String: Double] = [:]
        var costNotional: [String: Double] = [:]
        var costQty: [String: Double] = [:]
        for trade in trades {
            let signed: Double
            let side = trade.side.uppercased()
            if side.contains("SELL") || side.contains("SHORT") || side.contains("卖") {
                signed = -abs(trade.quantity)
            } else {
                signed = abs(trade.quantity)
            }
            qty[trade.symbol, default: 0] += signed
            if signed > 0 {
                costNotional[trade.symbol, default: 0] += signed * trade.price
                costQty[trade.symbol, default: 0] += signed
            }
        }
        return qty.keys.sorted().compactMap { symbol in
            let quantity = qty[symbol] ?? 0
            if abs(quantity) < 1e-12 { return nil }
            let avg: Double?
            if let cq = costQty[symbol], cq > 0 {
                avg = (costNotional[symbol] ?? 0) / cq
            } else {
                avg = nil
            }
            return Position(symbol: symbol, quantity: quantity, avgCost: avg, marketValue: avg.map { $0 * quantity }, lastPrice: avg)
        }
    }
}
