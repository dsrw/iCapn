// Run rp2040js's interpreter for up to `max` instructions, ticking the clock by each
// one's cycles, until the core parks (WFI/WFE) or the clock reaches `stopNs`.
// Returns how many ran. The Nim emulator's nemu_execute_batch does the same.
export function executeBatch(core, max, clock, cycleNs, stopNs = Infinity) {
  let n = 0;
  while (n < max && !core.waiting && clock.nanos < stopNs) {
    clock.tick(core.executeInstruction() * cycleNs);
    n++;
  }
  return n;
}
