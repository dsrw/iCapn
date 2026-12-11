// FMKit: a thin, generic guided-generation runner around Apple's on-device
// model. The orchestration (plan -> fill, conversion, validate -> repair) lives
// in Python on the Mac (dsl/fm/fm_harness.py); this side only turns a "job"
// (instructions + prompt + a JSON schema descriptor) into one model call and
// reports the generated JSON, timing and token counts. The same code runs in
// the macOS CLI (fmrun) and in the iPhone app (ios-runner), so a job behaves
// identically on both devices; only the system model differs.
//
// Schema descriptor (a small JSON-Schema-like dialect, built by Python):
//   {"type":"object","name":N?,"description":D?,
//    "properties":[{"name":P,"description":D?,"schema":S,"optional":bool?}]}
//   {"type":"string","enum":[...]}        closed choice list (also used for consts)
//   {"type":"string","pattern":"regex"}
//   {"type":"string"}
//   {"type":"integer","min":a?,"max":b?}
//   {"type":"number"} / {"type":"boolean"}
//   {"type":"array","items":S,"min":n?,"max":n?}
//   {"anyOf":[S,...],"name":N?,"description":D?}
//   {"ref":"Name"}                          reference to a named def (recursion)
// A job may carry "defs":[S,...] (each with a "name") for the refs.

import Foundation
import FoundationModels

public enum FMRunner {
  // MARK: schema descriptor -> DynamicGenerationSchema

  final class NameGen {
    var n = 0
    func next(_ hint: String) -> String { n += 1; return "\(hint)_\(n)" }
  }

  static func build(_ node: [String: Any], _ names: NameGen, hint: String = "T") throws -> DynamicGenerationSchema {
    let desc = node["description"] as? String
    if let r = node["ref"] as? String { return DynamicGenerationSchema(referenceTo: r) }
    if let choices = node["anyOf"] as? [[String: Any]] {
      let name = node["name"] as? String ?? names.next(hint)
      return DynamicGenerationSchema(name: name, description: desc,
                                     anyOf: try choices.map { try build($0, names, hint: name) })
    }
    switch node["type"] as? String {
    case "object":
      let name = node["name"] as? String ?? names.next(hint)
      let props = try (node["properties"] as? [[String: Any]] ?? []).map { p in
        DynamicGenerationSchema.Property(
          name: p["name"] as! String, description: p["description"] as? String,
          schema: try build(p["schema"] as! [String: Any], names, hint: p["name"] as! String),
          isOptional: p["optional"] as? Bool ?? false)
      }
      return DynamicGenerationSchema(name: name, description: desc, properties: props)
    case "string":
      if let e = node["enum"] as? [String] {
        return DynamicGenerationSchema(name: node["name"] as? String ?? names.next(hint), description: desc, anyOf: e)
      }
      if let p = node["pattern"] as? String {
        return DynamicGenerationSchema(type: String.self, guides: [.pattern(try Regex(p))])
      }
      return DynamicGenerationSchema(type: String.self)
    case "integer":
      var g: [GenerationGuide<Int>] = []
      let lo = node["min"] as? Int, hi = node["max"] as? Int
      if let lo, let hi { g.append(.range(lo...hi)) } else if let lo { g.append(.minimum(lo)) } else if let hi { g.append(.maximum(hi)) }
      return DynamicGenerationSchema(type: Int.self, guides: g)
    case "number": return DynamicGenerationSchema(type: Double.self)
    case "boolean": return DynamicGenerationSchema(type: Bool.self)
    case "array":
      return DynamicGenerationSchema(arrayOf: try build(node["items"] as! [String: Any], names, hint: hint + "_item"),
                                     minimumElements: node["min"] as? Int, maximumElements: node["max"] as? Int)
    default:
      throw NSError(domain: "fmkit", code: 1, userInfo: [NSLocalizedDescriptionKey: "bad schema node: \(node)"])
    }
  }

  public static func schema(_ job: [String: Any]) throws -> GenerationSchema? {
    guard let root = job["schema"] as? [String: Any] else { return nil }
    let names = NameGen()
    let deps = try (job["defs"] as? [[String: Any]] ?? []).map { try build($0, names) }
    return try GenerationSchema(root: try build(root, names, hint: "Root"), dependencies: deps)
  }

  // MARK: a table-lookup tool (device facts by name)

  final class CallLog: @unchecked Sendable {
    private let lock = NSLock()
    private var calls: [[String: String]] = []
    func add(_ c: [String: String]) { lock.lock(); calls.append(c); lock.unlock() }
    var all: [[String: String]] { lock.lock(); defer { lock.unlock() }; return calls }
  }

  struct LookupTool: Tool {
    let name: String
    let description: String
    let entries: [String: String]
    let log: CallLog

    @Generable struct Arguments {
      @Guide(description: "the effect or item name to look up") var query: String
    }

    func call(arguments: Arguments) async throws -> String {
      let q = arguments.query.lowercased()
      let norm = { (s: String) in s.lowercased().filter { $0.isLetter || $0.isNumber } }
      let hit = entries.first { $0.key.lowercased() == q }
        ?? entries.first { norm($0.key) == norm(q) }
        ?? entries.first { norm($0.key).contains(norm(q)) || norm(q).contains(norm($0.key)) }
      let out = hit.map { "\($0.key): \($0.value)" } ?? "no entry for '\(arguments.query)'. Known: \(entries.keys.sorted().joined(separator: ", "))"
      log.add(["tool": name, "query": arguments.query, "result": out])
      return out
    }
  }

  // MARK: run one job

  public static func info() -> [String: Any] {
    let m = SystemLanguageModel.default
    return ["variant": m.variant.displayName, "context": m.contextSize,
            "availability": String(describing: m.availability)]
  }

  public static func run(_ job: [String: Any]) async -> [String: Any] {
    var out: [String: Any] = ["id": job["id"] ?? "?"]
    let m = SystemLanguageModel.default
    out["variant"] = m.variant.displayName
    let log = CallLog()
    let wall0 = Date()
    do {
      let schema = try schema(job)
      let instructions = job["instructions"] as? String
      let prompt = job["prompt"] as? String ?? ""
      let tools: [any Tool] = (job["tools"] as? [[String: Any]] ?? []).map {
        LookupTool(name: $0["name"] as! String, description: $0["description"] as? String ?? "",
                   entries: $0["entries"] as? [String: String] ?? [:], log: log)
      }

      // token accounting (what each part costs out of the context window)
      var tok: [String: Int] = [:]
      if let instructions { tok["instructions"] = try await m.tokenCount(for: Instructions(instructions)) }
      tok["prompt"] = try await m.tokenCount(for: prompt)
      if let schema { tok["schema"] = try await m.tokenCount(for: schema) }
      if !tools.isEmpty { tok["tools"] = try await m.tokenCount(for: tools) }
      out["tok"] = tok
      out["ctx"] = m.contextSize
      if job["count_only"] as? Bool == true { out["ok"] = true; out["wall"] = (Date().timeIntervalSince(wall0) * 100).rounded() / 100; return out }

      var opts = GenerationOptions()
      if job["greedy"] as? Bool == true { opts.sampling = .greedy }
      else if let seed = job["seed"] as? Int { opts.sampling = .random(probabilityThreshold: 0.9, seed: UInt64(seed)) }
      if let t = job["temperature"] as? Double { opts.temperature = t }
      if let mx = job["max_tokens"] as? Int { opts.maximumResponseTokens = mx }
      switch job["tool_mode"] as? String {
      case "required": opts.toolCallingMode = .required
      case "disallowed": opts.toolCallingMode = .disallowed
      default: break
      }

      let session = instructions.map { LanguageModelSession(model: m, tools: tools, instructions: $0) }
        ?? LanguageModelSession(model: m, tools: tools)
      let include = job["include_schema"] as? Bool ?? true
      let t0 = Date()
      if let kind = job["static"] as? String {
        out["json"] = try await runStatic(kind, prompt, instructions)
      } else if let schema {
        let r = try await session.respond(to: prompt, schema: schema, includeSchemaInPrompt: include, options: opts)
        out["json"] = r.content.jsonString
      } else {
        let r = try await session.respond(to: prompt, options: opts)
        out["text"] = r.content
      }
      out["secs"] = (Date().timeIntervalSince(t0) * 100).rounded() / 100
      out["ok"] = true
    } catch {
      out["ok"] = false
      out["error"] = String(describing: error)
    }
    if !log.all.isEmpty { out["tool_calls"] = log.all }
    out["wall"] = (Date().timeIntervalSince(wall0) * 100).rounded() / 100
    return out
  }

  /// Runs a batch file ({"jobs":[...]} or a single job) and returns one result per job.
  public static func runBatch(_ data: Data) async -> [[String: Any]] {
    guard let obj = try? JSONSerialization.jsonObject(with: data) else {
      return [["ok": false, "error": "batch is not JSON"]]
    }
    let jobs: [[String: Any]] = (obj as? [String: Any]).flatMap { $0["jobs"] as? [[String: Any]] }
      ?? (obj as? [[String: Any]]) ?? [obj as? [String: Any] ?? [:]]
    var results: [[String: Any]] = []
    for j in jobs {
      let n = max(1, j["repeat"] as? Int ?? 1)
      for k in 0..<n {
        var r = await run(j)
        if n > 1 { r["rep"] = k }
        results.append(r)
      }
    }
    return results
  }

  public static func line(_ r: [String: Any]) -> String {
    let d = (try? JSONSerialization.data(withJSONObject: r, options: [.sortedKeys])) ?? Data("{}".utf8)
    return "@@RESULT@@ " + String(decoding: d, as: UTF8.self)
  }
}
