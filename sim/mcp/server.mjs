// stdio MCP server that drives the headless iCap'n simulator. One long-lived
// process holds one or more warm rp2040js instances (keyed by `instance`), so
// Claude can poke the same booted chip across tool calls and hot-swap firmware
// with `sim_reload` after ./build_pico.sh — no Chrome, screenshots returned inline.
//
// Multiple copies: each Claude session spawns its own stdio process (isolated
// sims for free); within a session, pass distinct `instance` ids to run several
// side by side (e.g. compare two builds, or a two-"device" DFU test).

// stdout is the MCP protocol channel — keep EVERYTHING else off it. rp2040js uses
// stderr (logger + console.warn), but guard against stray console.log anyway.
console.log = (...a) => console.error(...a);

import { McpServer } from '@modelcontextprotocol/sdk/server/mcp.js';
import { StdioServerTransport } from '@modelcontextprotocol/sdk/server/stdio.js';
import { z } from 'zod';
import { IcapSimHeadless, DEFAULT_UF2 } from './driver.mjs';

const sims = new Map(); // instance id -> IcapSimHeadless
function getSim(instance = 'default') {
  let d = sims.get(instance);
  if (!d) { d = new IcapSimHeadless(); sims.set(instance, d); }
  return d;
}

// A screenshot + stats result the model sees inline.
function shot(d, note) {
  const st = d.stats();
  const text = (note ? note + '\n' : '') + JSON.stringify(st) +
    (st.fault ? `\n⚠ CPU FAULT: ${st.fault}` : '');
  return { content: [
    { type: 'image', data: d.screenshotPngBase64(), mimeType: 'image/png' },
    { type: 'text', text },
  ] };
}

const server = new McpServer({ name: 'icap-sim', version: '1.0.0' });
const inst = { instance: z.string().optional().describe('Sim instance id (default "default"). Use distinct ids to run several sims at once.') };

server.registerTool('sim_boot', {
  title: 'Boot / reset sim',
  description: 'Cold-boot a fresh sim instance from the current uf2 (resets all state). Returns a screenshot of the home screen.',
  inputSchema: { ...inst },
}, async ({ instance = 'default' }) => {
  const d = new IcapSimHeadless(); sims.set(instance, d);
  return shot(d, `booted instance "${instance}"`);
});

server.registerTool('sim_reload', {
  title: 'Reload firmware',
  description: 'Re-read the uf2 from disk (after ./build_pico.sh) and cold-boot the instance with the new image. Returns a screenshot.',
  inputSchema: { ...inst },
}, async ({ instance = 'default' }) => {
  const d = getSim(instance); d.reload();
  return shot(d, `reloaded uf2 into "${instance}"`);
});

server.registerTool('sim_screenshot', {
  title: 'Screenshot',
  description: 'Return the current display (240x240 PNG) + stats without changing anything.',
  inputSchema: { ...inst },
}, async ({ instance = 'default' }) => shot(getSim(instance), null));

server.registerTool('sim_tap', {
  title: 'Tap footswitch',
  description: 'Press and release a footswitch (SW1..SW10), let the firmware react, return a screenshot.',
  inputSchema: { sw: z.number().int().min(1).max(10).describe('Footswitch 1..10'), ...inst },
}, async ({ sw, instance = 'default' }) => {
  const d = getSim(instance); d.tapSwitch(sw - 1);
  return shot(d, `tapped SW${sw}`);
});

server.registerTool('sim_switch', {
  title: 'Hold/release a footswitch',
  description: 'Low-level: press (down) or release (up) one footswitch without auto-releasing — for chords or long holds. Pair a down with a later up.',
  inputSchema: { sw: z.number().int().min(1).max(10), action: z.enum(['down', 'up']), ...inst },
}, async ({ sw, action, instance = 'default' }) => {
  const d = getSim(instance);
  if (action === 'down') d.switchDown(sw - 1); else d.switchUp(sw - 1);
  d._pump({ maxInstr: 60_000_000, maxWallMs: 15_000 });
  return shot(d, `SW${sw} ${action}`);
});

server.registerTool('sim_press', {
  title: 'Press encoder',
  description: 'Tap (press+release) the rotary encoder button. Returns a screenshot.',
  inputSchema: { ...inst },
}, async ({ instance = 'default' }) => {
  const d = getSim(instance); d.tapEncoder();
  return shot(d, 'pressed encoder');
});

server.registerTool('sim_hold', {
  title: 'Hold encoder',
  description: 'Hold the encoder button for ~ms of EMULATED time (default 1600, past the firmware\'s 1s threshold) to open setup / go back. Slower (a few seconds wall).',
  inputSchema: { ms: z.number().int().min(200).max(5000).optional(), ...inst },
}, async ({ ms = 1600, instance = 'default' }) => {
  const d = getSim(instance); d.holdEncoder(ms);
  return shot(d, `held encoder ${ms}ms (emulated)`);
});

server.registerTool('sim_turn', {
  title: 'Turn encoder',
  description: 'Rotate the encoder one or more detents. dir "cw" or "ccw". Returns a screenshot.',
  inputSchema: { dir: z.enum(['cw', 'ccw']), steps: z.number().int().min(1).max(20).optional(), ...inst },
}, async ({ dir, steps = 1, instance = 'default' }) => {
  const d = getSim(instance); d.encoderTurn(dir === 'cw' ? 1 : -1, steps);
  return shot(d, `turned ${dir} x${steps}`);
});

server.registerTool('sim_leds', {
  title: 'Read LEDs',
  description: 'Return the 10 switch LED colors (WS2812) as #rrggbb, plus stats. No screenshot.',
  inputSchema: { ...inst },
}, async ({ instance = 'default' }) => {
  const d = getSim(instance);
  return { content: [{ type: 'text', text: JSON.stringify({ leds: d.getLeds(), stats: d.stats() }, null, 2) }] };
});

server.registerTool('sim_list', {
  title: 'List instances',
  description: 'List the active sim instances and their stats.',
  inputSchema: {},
}, async () => {
  const out = {};
  for (const [k, d] of sims) out[k] = d.stats();
  if (!sims.size) out._ = 'no instances booted yet; any tool with an instance id boots one on demand';
  return { content: [{ type: 'text', text: JSON.stringify({ uf2: DEFAULT_UF2, instances: out }, null, 2) }] };
});

const transport = new StdioServerTransport();
await server.connect(transport);
console.error('[icap-sim] MCP server ready (stdio)');
