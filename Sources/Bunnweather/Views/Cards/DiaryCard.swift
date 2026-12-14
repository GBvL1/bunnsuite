import SwiftUI
import BunnSDK

/// The bunny's diary of weather firsts, newest first.
struct DiaryCard: View {
    var palette: Palette
    var refreshed: Date
    @State private var entries: [DiaryEntry] = []

    var body: some View {
        Card(title: "Bunny's diary", symbol: "book.closed", palette: palette) {
            if entries.isEmpty {
                Text("Nothing yet. The bunny writes down firsts: first snow, first frost, the warmest day, long rainy or bright runs.")
                    .font(.system(size: 12)).foregroundStyle(palette.inkSoft)
            } else {
                VStack(spacing: 8) {
                    ForEach(entries.prefix(6)) { e in
                        HStack(spacing: 10) {
                            Image(systemName: e.symbol).symbolRenderingMode(.multicolor).frame(width: 22)
                            VStack(alignment: .leading, spacing: 0) {
                                Text(e.value.map { "\(e.title) · \(deg($0))" } ?? e.title).font(.system(size: 13, weight: .medium))
                                Text("\(e.place) · \(e.date.formatted(.dateTime.day().month(.abbreviated)))").font(.system(size: 11)).foregroundStyle(palette.inkSoft)
                            }
                            Spacer()
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
        .task(id: refreshed) { entries = Diary.load().entries }
    }
}
