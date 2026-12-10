// Spawns the icap-sim MCP server as a real client would, exercises the tools, and
// asserts boot + input work and screenshots come back. Run: node mcp/selftest.mjs
import { Client } from '@modelcontextprotocol/sdk/client/index.js';
import { StdioClientTransport } from '@modelcontextprotocol/sdk/client/stdio.js';
import { fileURLToPath } from 'node:url';
import { dirname, resolve } from 'node:path';

const HERE = dirname(fileURLToPath(import.meta.url));
const png = (r) => { const i = r.content.find((c) => c.type === 'image'); return i ? Buffer.from(i.data, 'base64').length : 0; };
const txt = (r) => r.content.find((c) => c.type === 'text')?.text ?? '';
const assert = (c, m) => { if (!c) { console.error('FAIL:', m); process.exit(1); } };

const transport = new StdioClientTransport({ command: 'node', args: [resolve(HERE, 'server.mjs')] });
const client = new Client({ name: 'selftest', version: '1.0.0' });
await client.connect(transport);

const tools = (await client.listTools()).tools.map((t) => t.name);
assert(tools.includes('sim_boot') && tools.includes('sim_hold'), 'tools missing');

const boot = await client.callTool({ name: 'sim_boot', arguments: {} });
assert(png(boot) > 2000, 'boot screenshot too small (blank?)');
assert(!txt(boot).includes('FAULT'), 'boot faulted');

const hold = await client.callTool({ name: 'sim_hold', arguments: { ms: 1600 } });
assert(png(hold) > 1000, 'hold screenshot missing');

// Second instance stays independent of the first.
const b2 = await client.callTool({ name: 'sim_tap', arguments: { sw: 1, instance: 'b' } });
assert(png(b2) > 2000, 'instance b tap failed');
const list = txt(await client.callTool({ name: 'sim_list', arguments: {} }));
assert(list.includes('default') && list.includes('"b"'), 'two instances not tracked');

console.error('OK: tools=' + tools.length + ' boot=' + png(boot) + 'B hold=' + png(hold) + 'B two-instance=ok');
await client.close();
process.exit(0);
