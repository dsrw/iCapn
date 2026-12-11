import SwiftUI
import FoundationModels

@Generable struct Greeting {
  @Guide(description: "a short greeting") var text: String
  @Guide(.range(1...5)) var excitement: Int
}

@main struct FMRunnerApp: App {
  @State private var log = "running…"
  var body: some Scene {
    WindowGroup {
      ScrollView { Text(log).font(.system(.footnote, design: .monospaced)).padding() }
        .task { log = await probe(); print(log) }
    }
  }
}

func probe() async -> String {
  var out: [String] = []
  let m = SystemLanguageModel.default
  out.append("availability: \(m.availability)")
  out.append("variant: \(m.variant.displayName)  core3=\(m.variant == .core3)  ctx=\(m.contextSize)")
  for (n, c) in [("vision", LanguageModelCapabilities.Capability.vision), ("guided", .guidedGeneration), ("reasoning", .reasoning), ("tools", .toolCalling)] {
    out.append("cap \(n): \(m.capabilities.contains(c))")
  }
  do {
    let t0 = Date()
    let r = try await LanguageModelSession().respond(to: "Say hi in three words.")
    out.append("plain: \(r.content)  \(String(format: "%.2f", Date().timeIntervalSince(t0)))s")
    let t1 = Date()
    let g = try await LanguageModelSession().respond(to: "Greet a guitarist.", generating: Greeting.self).content
    out.append("guided: \(g)  \(String(format: "%.2f", Date().timeIntervalSince(t1)))s")
  } catch { out.append("error: \(error)") }
  return out.joined(separator: "\n")
}
