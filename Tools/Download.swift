import Foundation

@main struct Fetch {
    static func main() async {
        do {
            let tape = try await Market.download()
            let file = URL(fileURLWithPath: CommandLine.arguments[1])
            try Store.write(tape, to: file)
            for s in symbols {
                let b = tape[s]!
                print(s, b.count, b[0].date, b.last!.date, b.last!.close)
            }
        } catch {
            print(error.localizedDescription)
            exit(1)
        }
    }
}
