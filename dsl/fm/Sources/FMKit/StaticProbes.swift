// Static @Generable probes: do enums with associated values and recursive
// (indirect) enums work at runtime, not just compile? Selected by job "static".
import Foundation
import FoundationModels

@Generable enum ProbeAction {
  case toggle(target: String)
  case effect(ref: String, on_state: String)
  case send_cc(channel: Int, cc: Int, value: Int)
}
@Generable struct ProbeHandler {
  @Guide(description: "actions run in order when the switch is pressed", .count(1...4))
  var actions: [ProbeAction]
}

@Generable indirect enum ProbeExpr {
  case get(state: String)
  case all_of(items: [ProbeExpr])
  case any_of(items: [ProbeExpr])
  case negate(inner: ProbeExpr)
}
@Generable struct ProbeCondition { var condition: ProbeExpr }

extension FMRunner {
  static func runStatic(_ kind: String, _ prompt: String, _ instructions: String?) async throws -> String {
    let s = instructions.map { LanguageModelSession(instructions: $0) } ?? LanguageModelSession()
    switch kind {
    case "action":
      return try await s.respond(to: prompt, generating: ProbeHandler.self).content.generatedContent.jsonString
    case "expr":
      return try await s.respond(to: prompt, generating: ProbeCondition.self).content.generatedContent.jsonString
    default:
      throw NSError(domain: "fmkit", code: 2, userInfo: [NSLocalizedDescriptionKey: "unknown static probe \(kind)"])
    }
  }
}
