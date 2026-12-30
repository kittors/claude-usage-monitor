import AppKit
import SwiftUI
import Testing
@testable import ClaudeUsageMonitor

@MainActor
@Observable
private final class Pointer {
    var x: CGFloat = 120
}

private struct Stage: View {
    let pointer: Pointer
    let tips: TipCenter

    var body: some View {
        Color.blue
            .frame(width: 400, height: 40)
            .tip("chart", at: CGRect(x: pointer.x, y: 0, width: 2, height: 40)) {
                // 内容跟着位置变，和真的图上一样
                Tip(title: "12:00", rows: [.init("Used", pointer.x > 200 ? "~86%" : "~9%")])
            }
            .frame(width: 400, height: 200, alignment: .top)
            .background(Color.blue)
            .overlayPreferenceValue(TipKey.self) { TipLayer(item: $0) }
            .environment(tips)
    }
}

/// 说明跟着指针移动时，框子和里面的文字每一帧都要在一起：量文字左边到框子左边的距离，它不能变
@MainActor
@Test func theTipMovesAsOnePiece() async throws {
    let pointer = Pointer(), tips = TipCenter()
    tips.setActive(true)
    let window = NSWindow(contentRect: NSRect(x: -4000, y: 0, width: 400, height: 200), styleMask: .borderless, backing: .buffered, defer: false)
    let host = NSHostingView(rootView: Stage(pointer: pointer, tips: tips))
    window.contentView = host
    window.orderFrontRegardless()
    defer { window.orderOut(nil) }
    try await Task.sleep(for: .milliseconds(80))
    tips.enter("chart")

    /// 标题那一行里，框子左边和文字左边各在哪（像素）
    func edges() throws -> (box: Int, text: Int) {
        let rep = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: rep)
        let scale = CGFloat(rep.pixelsWide) / 400
        // 还没出现时记成比画面宽得多的数
        var box = rep.pixelsWide * 10, text = rep.pixelsWide * 10
        for y in Int(58 * scale)..<Int(72 * scale) {
            for x in 0..<rep.pixelsWide {
                guard let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
                if c.blueComponent < 0.3, c.redComponent > 0.08 { box = min(box, x) }
                if c.redComponent > 0.6 { text = min(text, x) }
            }
        }
        return (Int(CGFloat(box) / scale), Int(CGFloat(text) / scale))
    }
    // 等说明完全浮出来、停稳了再量：机器慢时要多等一会儿
    var rest = try edges()
    for _ in 0..<100 {
        try await Task.sleep(for: .milliseconds(60))
        let now = try edges()
        if now.box < 400, now.text < 400, now == rest { break }
        rest = now
    }
    let inset = rest.text - rest.box
    #expect(rest.box < 400 && rest.text < 400)
    for (i, x) in ([150, 190, 240, 290] as [CGFloat]).enumerated() {
        // 数据更新带着动画，正好和指针移动撞在一起时也不能错开
        if i % 2 == 0 { pointer.x = x } else { withAnimation(.smooth(duration: 0.5)) { pointer.x = x } }
        for _ in 0..<3 {
            try await Task.sleep(for: .milliseconds(25))
            let now = try edges()
            #expect(abs(now.text - now.box - inset) <= 1, "文字和框子错开了")
        }
    }
}
