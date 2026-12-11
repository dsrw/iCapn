// fmrun: run a batch of FMKit jobs on this Mac's system model.
//   fmrun batch.json        (or "-" for stdin)
//   fmrun --info
// Prints one "@@RESULT@@ {json}" line per job (same format as the iPhone app).
import Foundation
import FMKit

let args = CommandLine.arguments.dropFirst()
if args.first == "--info" {
  print(FMRunner.line(FMRunner.info()))
  exit(0)
}
guard let path = args.first else {
  FileHandle.standardError.write(Data("usage: fmrun batch.json | - | --info\n".utf8))
  exit(2)
}
let data = path == "-" ? FileHandle.standardInput.readDataToEndOfFile()
                       : (try? Data(contentsOf: URL(fileURLWithPath: path))) ?? Data()
for r in await FMRunner.runBatch(data) { print(FMRunner.line(r)) }
