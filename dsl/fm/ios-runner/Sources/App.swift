// iPhone side of the FM spike. Launched by the Mac with
//   devicectl device process launch --console ... <bundle> --batch <file in Documents>
// it runs the FMKit batch on the phone's system model, prints one
// "@@RESULT@@ {json}" line per job (captured by --console), writes the same
// lines to Documents/<file>.out, and exits. Launched by hand, it shows model info.
import SwiftUI
import FMKit

@main struct FMRunnerApp: App {
  @State private var log = "idle"
  var body: some Scene {
    WindowGroup {
      ScrollView { Text(log).font(.system(.footnote, design: .monospaced)).padding() }
        .task { await start() }
    }
  }

  @MainActor func start() async {
    let args = CommandLine.arguments
    guard let i = args.firstIndex(of: "--batch"), i + 1 < args.count else {
      log = FMRunner.line(FMRunner.info())
      return
    }
    let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    let inURL = docs.appendingPathComponent(args[i + 1])
    log = "running \(inURL.lastPathComponent)…"
    let data = (try? Data(contentsOf: inURL)) ?? Data()
    var lines: [String] = []
    for r in await FMRunner.runBatch(data) {
      let l = FMRunner.line(r)
      print(l)
      lines.append(l)
    }
    try? (lines.joined(separator: "\n") + "\n").write(to: inURL.appendingPathExtension("out"), atomically: true, encoding: .utf8)
    print("@@DONE@@")
    fflush(stdout)
    exit(0)
  }
}
