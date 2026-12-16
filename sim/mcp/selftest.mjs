// Spawns the icap-sim MCP server as a real client would, exercises the tools, and
// asserts boot + input work and screenshots come back. Run: node mcp/selftest.mjs
import { Client } from '@modelcontextprotocol/sdk/client/index.js';
import { StdioClientTransport } from '@modelcontextprotocol/sdk/client/stdio.js';
import { fileURLToPath } from 'node:url';
import { dirname, resolve } from 'node:path';
import { exitWhenIdle } from '../exit-when-idle.mjs';

const HERE = dirname(fileURLToPath(import.meta.url));
const img = (r) => r.content.find((c) => c.type === 'image')?.data ?? '';
const png = (r) => { const i = r.content.find((c) => c.type === 'image'); return i ? Buffer.from(i.data, 'base64').length : 0; };
const txt = (r) => r.content.find((c) => c.type === 'text')?.text ?? '';
const assert = (c, m) => { if (!c) { console.error('FAIL:', m); process.exit(1); } };

// (the environment passes through, so ICAP_SIM_ENGINE=js tests it on rp2040js)
const transport = new StdioClientTransport({ command: 'node', args: [resolve(HERE, 'server.mjs')], env: process.env });
const client = new Client({ name: 'selftest', version: '1.0.0' });
await client.connect(transport);

const tools = (await client.listTools()).tools.map((t) => t.name);
assert(tools.includes('sim_boot') && tools.includes('sim_hold'), 'tools missing');

const boot = await client.callTool({ name: 'sim_boot', arguments: {} });
assert(png(boot) > 2000, 'boot screenshot too small (blank?)');
assert(!txt(boot).includes('FAULT'), 'boot faulted');

const hold = await client.callTool({ name: 'sim_hold', arguments: { ms: 1600 } });
assert(png(hold) > 1000, 'hold screenshot missing');
assert(img(hold) !== img(boot), 'hold did not change the screen (setup should open)');
const back = await client.callTool({ name: 'sim_hold', arguments: {} });
assert(img(back) !== img(hold), 'second hold did not go back');

// Analog inputs: an expression pedal sweep changes the home-screen state strip.
const exp = await client.callTool({ name: 'sim_exp', arguments: { pedal: 1, value: 127 } });
assert(img(exp) !== img(back), 'exp pedal move did not change the screen');
const pw = await client.callTool({ name: 'sim_power', arguments: { usb: false, battery_mv: 2400 } });
assert(txt(pw).includes('"usb":false'), 'power not applied');
const wt = await client.callTool({ name: 'sim_wait', arguments: { ms: 500 } });
assert(!txt(wt).includes('FAULT'), 'wait faulted');

// Second instance stays independent of the first.
const b2 = await client.callTool({ name: 'sim_tap', arguments: { sw: 1, instance: 'b' } });
assert(png(b2) > 2000, 'instance b tap failed');
const list = txt(await client.callTool({ name: 'sim_list', arguments: {} }));
assert(list.includes('default') && list.includes('"b"'), 'two instances not tracked');

console.error('OK: tools=' + tools.length + ' boot=' + png(boot) + 'B hold=' + png(hold) + 'B two-instance=ok');
await client.close();
exitWhenIdle(0);
