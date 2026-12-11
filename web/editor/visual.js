// The visual rules editor: Blockly blocks for the DSL (dsl/schema.md) and a
// two-way conversion between a DSL document and a Blockly workspace. The
// blocks only ever build the same JSON document the text editor holds, so the
// compiler, the simulated pedal and the upload don't change.
//
//   icapnVisual.define()          register the blocks (needs window.Blockly)
//   icapnVisual.to_state(doc)     document -> Blockly workspace JSON
//   icapnVisual.from_state(st)    Blockly workspace JSON -> document
//   icapnVisual.toolbox           the toolbox definition
//
// Anything a block has no field for (rare keys, a `script` node) rides along
// in the block's `data` or in a raw-JSON block, so a document survives a trip
// through the blocks.

(function (root) {
'use strict';
const V = {};
root.icapnVisual = V;

// --- colours (hue or hex) ---------------------------------------------------------
const C = {
  pedal: '#2f4a7a', control: '#2f81ff', standard: '#6b7a90', event: '#3f6fbf',
  state: '#7a52c7', value: '#5b67a8', logic: '#3a9a5b', midi: '#c7672e',
  scene: '#b3478f', timer: '#a8892b', bridge: '#2a9aa0', raw: '#666666',
};

const STD_MODES = {
  switch: ['momentary', 'toggle', 'pad', 'disabled'],
  encoder: ['absolute', 'relative'],
  expression: ['continuous', 'momentary', 'toggle'],
};
const ADVANCED_KEYS = ['on', 'color', 'label', 'blink', 'params', 'exp_mode'];
const is_standard = c => {
  const modes = STD_MODES[c.kind] || [];
  return modes.includes(c.mode) && !ADVANCED_KEYS.some(k => k in c);
};
const EVENTS = {
  switch: [['PRESS', 'press', 'press'], ['RELEASE', 'release', 'release'], ['HOLD', 'hold', 'hold'], ['DOUBLETAP', 'doubletap', 'double-tap']],
  encoder: [['ROTATE', 'rotate', 'turn'], ['CLICK', 'click', 'click'], ['HOLD', 'hold', 'hold']],
  expression: [['CHANGE', 'change', 'move'], ['PRESS', 'press', 'press'], ['RELEASE', 'release', 'release']],
};
const INBOUND = ['cc', 'pc', 'note', 'switch'];
const is_hex = s => typeof s === 'string' && /^#?[0-9a-fA-F]{6}$/.test(s);
const shown = hex => {
  // A colour block wears its colour, darkened when it's too light for white text.
  const n = parseInt(hex, 16), r = n >> 16, g = (n >> 8) & 255, b = n & 255;
  const lum = (0.299 * r + 0.587 * g + 0.114 * b) / 255;
  const k = lum > 0.55 ? 0.55 / lum : 1;
  return '#' + [r, g, b].map(x => Math.round(x * k).toString(16).padStart(2, '0')).join('');
};
const truthy = v => v === true || v === 'TRUE';
const omit = (o, keys) => { const r = {}; for (const k in o) if (!keys.includes(k)) r[k] = o[k]; return r; };
const empty = o => !o || Object.keys(o).length === 0;

// --- references: dropdowns of the ids the document declares ------------------------
// Which block declares each kind of name, and in which field.
const DECLS = {
  state: [['state_decl', 'ID']], binding: [['binding', 'ID']], group: [['group', 'ID']],
  scene: [['scene', 'ID']], snapshot: [['snapshot', 'ID']], timer: [['a_after', 'TIMER']],
  control: [['switch', 'ID'], ['encoder', 'ID'], ['expression', 'ID']],
};
V.preload = {};   // names from the document being loaded, before its blocks exist

function names_of(kind, ws) {
  const out = new Set(V.preload[kind] || []);
  if (ws) for (const [type, field] of DECLS[kind])
    for (const b of ws.getBlocksByType(type, false)) { const v = b.getFieldValue(field); if (v) out.add(v); }
  return [...out].sort();
}

let FieldRef = null;
function make_ref_field() {
  const B = root.Blockly;
  FieldRef = class extends B.FieldDropdown {
    constructor(kind, value = '') {
      super(function () { return this.ref_options(); });
      this.kind = kind;
      this.value_ = value;
      this.selectedOption = [value || '?', value];
    }
    ref_options() {
      const blk = this.getSourceBlock && this.getSourceBlock();
      const ids = names_of(this.kind, blk ? blk.workspace : null);
      const cur = this.value_ || '';
      if (cur && !ids.includes(cur)) ids.unshift(cur);
      return ids.length ? ids.map(x => [x, x]) : [['?', '']];
    }
    doClassValidation_(v) { return typeof v === 'string' ? v : null; }
    doValueUpdate_(v) {
      B.Field.prototype.doValueUpdate_.call(this, v);
      this.selectedOption = [v || '?', v];
    }
  };
}
const ref = (kind, v) => new FieldRef(kind, v);

// --- block definitions --------------------------------------------------------------
function define() {
  const B = root.Blockly;
  if (B.Blocks.pedal) return;
  make_ref_field();
  const text = (v = '') => new B.FieldTextInput(v);
  const num = (v = 0, min, max) => new B.FieldNumber(v, min, max, 1);
  const drop = opts => new B.FieldDropdown(opts.map(o => Array.isArray(o) ? o : [o, o]));
  const check = (v = false) => new B.FieldCheckbox(v ? 'TRUE' : 'FALSE');
  const def = (type, colour, build, extra = {}) => {
    B.Blocks[type] = Object.assign({
      init() { this.setColour(colour); build.call(this, this); },
    }, extra);
  };
  const action = b => { b.setPreviousStatement(true, 'Action'); b.setNextStatement(true, 'Action'); };
  const item = (b, kind) => { b.setPreviousStatement(true, kind); b.setNextStatement(true, kind); };
  const value = (b, check) => b.setOutput(true, check === undefined ? null : check);

  // -- the pedal ------------------------------------------------------------------
  def('pedal', C.pedal, function () {
    this.appendDummyInput().appendField('pedal').appendField(text('My pedal'), 'NAME')
      .appendField('default channel').appendField(num(1, 1, 16), 'CHANNEL');
    this.appendDummyInput().appendField('hold for param edit').appendField(check(true), 'PE_ON')
      .appendField('hold ms').appendField(num(2000, 300, 10000), 'HOLD_MS');
    this.appendStatementInput('STATE').setCheck('State').appendField('state');
    this.appendStatementInput('BINDINGS').setCheck('Binding').appendField('effects');
    this.appendStatementInput('GROUPS').setCheck('Group').appendField('radio groups');
    this.appendStatementInput('SCENES').setCheck('Scene').appendField('scenes');
    this.appendStatementInput('SNAPSHOTS').setCheck('Snapshot').appendField('snapshots');
    this.appendStatementInput('ON_MIDI').setCheck('OnMidi').appendField('incoming MIDI');
    this.setDeletable(false);
    this.setTooltip('The pedal\'s settings and what its controls share. Each control is its own block.');
  });

  // -- controls --------------------------------------------------------------------
  def('std_control', C.standard, function () {
    this.appendDummyInput()
      .appendField(drop([['switch', 'switch'], ['encoder', 'encoder'], ['pedal', 'expression']]), 'KIND')
      .appendField(num(1, 1, 16), 'INDEX').appendField(text('Name'), 'NAME')
      .appendField('short').appendField(text(''), 'SHORT');
    this.appendDummyInput().appendField('standard')
      .appendField(drop(['momentary', 'toggle', 'pad', 'disabled', 'absolute', 'relative', 'continuous']), 'MODE')
      .appendField('channel').appendField(text('default'), 'CHANNEL')
      .appendField('CC').appendField(num(0, 0, 127), 'CC');
    this.setTooltip('A standard control: the pedal\'s own settings can edit it.');
  });
  for (const kind of ['switch', 'encoder', 'expression']) {
    def(kind, C.control, function () {
      const head = this.appendDummyInput().appendField(kind === 'expression' ? 'pedal' : kind);
      if (kind !== 'encoder') head.appendField(num(1, 1, 16), 'INDEX');
      head.appendField(text(''), 'ID')
        .appendField('name').appendField(text(''), 'NAME')
        .appendField('short').appendField(text(''), 'SHORT');
      if (kind === 'expression')
        this.appendDummyInput().appendField('acts as').appendField(drop(['continuous', 'toggle', 'momentary']), 'EXP_MODE');
      this.appendStatementInput('HANDLERS').setCheck('Handler');
      if (kind === 'switch') {
        this.appendValueInput('COLOR').appendField('colour');
        this.appendValueInput('LABEL').appendField('label');
        this.appendValueInput('BLINK').appendField('blink');
        this.appendStatementInput('PARAMS').setCheck('Param').appendField('params');
      }
      this.setTooltip('An advanced control: it runs as a rules program. Its id (blank: sw1, enc, exp1…) is how other blocks refer to it.');
    });
  }
  def('on_event', C.event, function () {
    this.appendDummyInput().appendField('when')
      .appendField(drop([['pressed', 'press'], ['released', 'release'], ['held', 'hold'], ['double-tapped', 'doubletap'],
                         ['turned', 'rotate'], ['clicked', 'click'], ['moved', 'change']]), 'EVENT');
    this.appendStatementInput('DO').setCheck('Action');
    item(this, 'Handler');
    this.setTooltip('Switches: pressed, released, held, double-tapped. Encoder: turned, clicked, held. Pedals: moved, pressed, released.');
  });
  def('inbound', C.event, function () {
    this.appendDummyInput().appendField('when it hears')
      .appendField(drop([['CC', 'cc'], ['PC', 'pc'], ['note', 'note'], ['standard switch', 'switch']]), 'EVENT')
      .appendField('number').appendField(text(''), 'MATCH');
    this.appendStatementInput('DO').setCheck('Action');
    item(this, 'Handler');
    this.setTooltip('Incoming MIDI with this number, or a standard switch changing (number blank: any switch).');
  });
  def('param', C.control, function () {
    this.appendDummyInput().appendField('param').appendField(text('p'), 'ID')
      .appendField('label').appendField(text(''), 'LABEL');
    this.appendValueInput('MIDI').setCheck('Midi').appendField('sends');
    this.appendDummyInput().appendField('min').appendField(num(0, 0, 127), 'MIN')
      .appendField('max').appendField(num(127, 0, 127), 'MAX')
      .appendField('start').appendField(num(64, 0, 127), 'DEFAULT')
      .appendField('step').appendField(num(1, 1, 127), 'STEP');
    item(this, 'Param');
  });

  // -- declarations ----------------------------------------------------------------
  def('state_decl', C.state, function () {
    const self = this;
    const type = new B.FieldDropdown([['on/off', 'bool'], ['number', 'int'], ['one of', 'enum']], function (t) { self.update_shape_(t); return t; });
    this.appendDummyInput().appendField('state').appendField(text('x'), 'ID').appendField(type, 'TYPE')
      .appendField(text(''), 'VALUES')
      .appendField('from', 'L_MIN').appendField(text(''), 'MIN').appendField('to', 'L_MAX').appendField(text(''), 'MAX')
      .appendField('starts').appendField(text(''), 'DEFAULT')
      .appendField('remember').appendField(check(), 'PERSIST');
    item(this, 'State');
    this.update_shape_('bool');
    this.setTooltip('Named state any control can read and change. For "one of", list its values, comma-separated.');
  }, {
    update_shape_(t) {
      this.getField('VALUES').setVisible(t === 'enum');
      for (const f of ['L_MIN', 'MIN', 'L_MAX', 'MAX']) this.getField(f).setVisible(t === 'int');
    },
  });
  def('binding', C.midi, function () {
    this.appendDummyInput().appendField('effect').appendField(text('fx'), 'ID')
      .appendField('mirrors state').appendField(ref('state'), 'STATE');
    this.appendValueInput('BYPASS').setCheck('Midi').appendField('on/off sends');
    this.appendDummyInput().appendField('on value').appendField(num(127, 0, 127), 'ON_VALUE')
      .appendField('off value').appendField(num(0, 0, 127), 'OFF_VALUE');
    this.appendValueInput('SELECT').setCheck('Midi').appendField('select sends');
    this.appendValueInput('POSITION').setCheck('Midi').appendField('position sends');
    this.appendStatementInput('PARAMS').setCheck('Param').appendField('params');
    this.setInputsInline(false);
    item(this, 'Binding');
  });
  def('group', C.scene, function () {
    this.appendDummyInput().appendField('radio group').appendField(text('g'), 'ID')
      .appendField('of state').appendField(ref('state'), 'STATE');
    this.appendStatementInput('MEMBERS').setCheck('Member').appendField('members');
    item(this, 'Group');
  });
  def('member', C.scene, function () {
    this.appendDummyInput().appendField(text('value'), 'VALUE').appendField('is effect')
      .appendField(ref('binding'), 'BINDING');
    item(this, 'Member');
  });
  def('scene', C.scene, function () {
    this.appendDummyInput().appendField('scene').appendField(text('s'), 'ID')
      .appendField('amp').appendField(text(''), 'AMP');
    this.appendDummyInput().appendField('effects on').appendField(text(''), 'EFFECTS');
    item(this, 'Scene');
    this.setTooltip('Effects on: comma-separated effect names. Applying it turns the other scene effects off.');
  });
  def('snapshot', C.scene, function () {
    this.appendDummyInput().appendField('snapshot').appendField(text('snap'), 'ID')
      .appendField('slots').appendField(num(1, 1, 8), 'SLOTS')
      .appendField('remember').appendField(check(), 'PERSIST');
    this.appendDummyInput().appendField('of states').appendField(text(''), 'STATES');
    item(this, 'Snapshot');
  });
  def('on_midi', C.event, function () {
    this.appendDummyInput().appendField('hearing')
      .appendField(drop([['CC', 'cc'], ['PC', 'pc'], ['note', 'note']]), 'EVENT')
      .appendField('on channel').appendField(num(0, 0, 16), 'CHANNEL');
    this.appendStatementInput('CASES').setCheck('Case').appendField('number');
    item(this, 'OnMidi');
    this.setTooltip('Channel 0: any channel.');
  });
  def('midi_case', C.event, function () {
    this.appendDummyInput().appendField('is').appendField(num(0, 0, 127), 'MATCH');
    this.appendStatementInput('DO').setCheck('Action').appendField('do');
    item(this, 'Case');
  });
  def('midi_msg', C.midi, function () {
    const self = this;
    const type = new B.FieldDropdown([['CC', 'cc'], ['PC', 'pc'], ['note', 'note']], function (t) { self.update_shape_(t); return t; });
    this.appendDummyInput()
      .appendField(type, 'TYPE')
      .appendField(num(0, 0, 127), 'NUM')
      .appendField('ch').appendField(text(''), 'CHANNEL');
    this.appendValueInput('VALUE').appendField('value', 'VLABEL');
    this.appendDummyInput('BANK').appendField('bank').appendField(text(''), 'MSB').appendField(text(''), 'LSB');
    this.setInputsInline(true);
    value(this, 'Midi');
    this.update_shape_('cc');
    this.setTooltip('A MIDI message. Channel blank: the pedal\'s default channel. Value: CC value or note velocity. Bank (PC only): MSB, LSB, blank for none.');
  }, {
    update_shape_(t) {
      this.getInput('VALUE').setVisible(t !== 'pc');
      this.getInput('BANK').setVisible(t === 'pc');
      this.setFieldValue(t === 'note' ? 'velocity' : 'value', 'VLABEL');
    },
  });

  // -- actions ---------------------------------------------------------------------
  def('a_set', C.state, function () {
    this.appendValueInput('VALUE').appendField('set').appendField(ref('state'), 'TARGET').appendField('to');
    action(this);
  });
  def('a_toggle', C.state, function () {
    this.appendDummyInput().appendField('toggle').appendField(ref('state'), 'TARGET'); action(this);
  });
  def('a_cycle', C.state, function () {
    this.appendDummyInput().appendField('next value of').appendField(ref('state'), 'TARGET'); action(this);
  });
  def('a_select', C.scene, function () {
    this.appendValueInput('VALUE').appendField('select in').appendField(ref('group'), 'GROUP');
    action(this);
  });
  def('a_send', C.midi, function () {
    this.appendValueInput('MIDI').setCheck('Midi').appendField('send'); action(this);
  });
  def('a_effect', C.midi, function () {
    this.appendValueInput('ON').appendField('turn effect').appendField(ref('binding'), 'REF').appendField('on?');
    action(this);
  });
  def('a_apply_scene', C.scene, function () {
    this.appendValueInput('SCENE').appendField('apply scene');
    this.appendDummyInput().appendField('and its amp').appendField(check(true), 'TOUCH_AMP');
    this.setInputsInline(true); action(this);
  });
  def('a_clear_scene', C.scene, function () {
    this.appendValueInput('SCENE').appendField('turn off scene'); action(this);
  });
  def('a_if', C.logic, function () {
    this.appendValueInput('COND').appendField('if');
    this.appendStatementInput('THEN').setCheck('Action').appendField('then');
    this.appendStatementInput('ELSE').setCheck('Action').appendField('else');
    action(this);
  });
  def('a_match', C.logic, function () {
    this.appendValueInput('VALUE').appendField('depending on');
    this.appendStatementInput('CASES').setCheck('MatchCase').appendField('when');
    this.appendStatementInput('ELSE').setCheck('Action').appendField('otherwise');
    action(this);
  });
  def('match_case', C.logic, function () {
    this.appendDummyInput().appendField('is').appendField(text('value'), 'KEY');
    this.appendStatementInput('DO').setCheck('Action').appendField('do');
    item(this, 'MatchCase');
  });
  def('a_after', C.timer, function () {
    this.appendDummyInput().appendField('after').appendField(num(500, 10, 600000), 'MS')
      .appendField('ms (timer').appendField(text('t'), 'TIMER').appendField(')');
    this.appendStatementInput('DO').setCheck('Action').appendField('do');
    action(this);
    this.setTooltip('Starts (or restarts) the named timer.');
  });
  def('a_cancel', C.timer, function () {
    this.appendDummyInput().appendField('cancel timer').appendField(ref('timer'), 'TIMER'); action(this);
  });
  for (const op of ['store', 'recall']) def('a_' + op, C.scene, function () {
    this.appendValueInput('SLOT').appendField(op).appendField(ref('snapshot'), 'SNAPSHOT').appendField('slot');
    action(this);
  });
  def('a_set_switch', C.bridge, function () {
    this.appendValueInput('VALUE').appendField('set standard switch').appendField(num(1, 1, 16), 'SWITCH')
      .appendField(drop([['on?', 'on'], ['value', 'value']]), 'WHAT');
    action(this);
    this.setTooltip('Puts a standard switch in that state as if pressed: it sends its own messages.');
  });
  def('a_raw', C.raw, function () {
    this.appendDummyInput().appendField('JSON').appendField(text('{}'), 'JSON'); action(this);
  });

  // -- values ----------------------------------------------------------------------
  def('e_number', C.value, function () { this.appendDummyInput().appendField(new B.FieldNumber(0), 'NUM'); value(this); });
  def('e_text', C.value, function () { this.appendDummyInput().appendField('"').appendField(text(''), 'TEXT').appendField('"'); value(this); });
  def('e_bool', C.value, function () { this.appendDummyInput().appendField(drop([['true', 'true'], ['false', 'false']]), 'BOOL'); value(this); });
  def('e_color', C.value, function () {
    const f = new B.FieldTextInput('00FF00', function (v) {
      const hex = String(v).replace(/^#/, '');
      if (!/^[0-9a-fA-F]{6}$/.test(hex)) return null;
      const blk = this.getSourceBlock();
      if (blk) blk.setColour(shown(hex));
      return hex.toUpperCase();
    });
    this.appendDummyInput().appendField('colour #').appendField(f, 'COLOR');
    value(this);
  }, { onchange() { const v = this.getFieldValue('COLOR'); if (/^[0-9A-F]{6}$/i.test(v)) this.setColour(shown(v)); } });
  def('e_get', C.state, function () { this.appendDummyInput().appendField(ref('state'), 'STATE'); value(this); });
  def('e_ctl', C.control, function () {
    this.appendDummyInput().appendField('control').appendField(ref('control'), 'CTL').appendField('is')
      .appendField(drop(['held', 'pressed', 'down']), 'PROP');
    value(this);
  });
  def('e_group', C.scene, function () { this.appendDummyInput().appendField('active in').appendField(ref('group'), 'GROUP'); value(this); });
  def('e_input', C.event, function () {
    this.appendDummyInput().appendField('event\'s').appendField(drop([['pedal position', 'position'], ['MIDI value', 'value'], ['turn', 'rotate'], ['switch number', 'switch']]), 'INPUT');
    value(this);
  });
  def('e_switch', C.bridge, function () {
    this.appendDummyInput().appendField('standard switch').appendField(num(1, 1, 16), 'SWITCH')
      .appendField(drop([['is on', 'on'], ['value', 'value']]), 'PROP');
    value(this);
  });
  def('e_compare', C.logic, function () {
    this.appendValueInput('A');
    this.appendValueInput('B').appendField(drop([['=', 'eq'], ['≠', 'ne'], ['<', 'lt'], ['≤', 'le'], ['>', 'gt'], ['≥', 'ge']]), 'OP');
    this.setInputsInline(true); value(this);
  });
  def('e_not', C.logic, function () { this.appendValueInput('A').appendField('not'); value(this); });
  def('e_arith', C.logic, function () {
    this.appendValueInput('A');
    this.appendValueInput('B').appendField(drop([['+', 'add'], ['−', 'sub']]), 'OP');
    this.setInputsInline(true); value(this);
  });
  def('e_timer', C.timer, function () { this.appendDummyInput().appendField('timer').appendField(ref('timer'), 'TIMER').appendField('running'); value(this); });
  def('e_raw', C.raw, function () { this.appendDummyInput().appendField('JSON').appendField(text('0'), 'JSON'); value(this); });

  // Blocks with a variable number of inputs: a count field rebuilds them.
  const counted = (type, colour, head, row, tail) => def(type, colour, function () {
    this.n_ = 0;
    const self = this;
    const count = new B.FieldNumber(2, 1, 16, 1, function (v) { self.update_shape_(Math.round(v)); return v; });
    head.call(this, count);
    this.update_shape_(2);
    value(this);
  }, {
    saveExtraState() { return { n: this.n_ }; },
    loadExtraState(s) { this.update_shape_(s.n); this.setFieldValue(s.n, 'N'); },
    update_shape_(n) {
      n = Math.max(1, Math.min(16, n | 0));
      if (n === this.n_) return;
      if (tail && this.getInput('ELSE')) this.removeInput('ELSE');
      while (this.n_ < n) { row.call(this, this.n_); this.n_++; }
      while (this.n_ > n) {
        this.n_--;
        for (const name of ['I', 'W', 'T', 'K']) if (this.getInput(name + this.n_)) this.removeInput(name + this.n_);
      }
      if (tail) tail.call(this);
    },
  });
  counted('e_logic', C.logic,
    function (count) {
      this.appendDummyInput().appendField(drop([['all of', 'and'], ['any of', 'or']]), 'OP').appendField(count, 'N');
    },
    function (i) { this.appendValueInput('I' + i); });
  counted('e_concat', C.value,
    function (count) { this.appendDummyInput().appendField('join').appendField(count, 'N'); },
    function (i) { this.appendValueInput('I' + i); });
  counted('e_cond', C.logic,
    function (count) { this.appendDummyInput().appendField('first match of').appendField(count, 'N'); },
    function (i) { this.appendValueInput('W' + i).appendField('when'); this.appendValueInput('T' + i).appendField('then'); },
    function () { this.appendValueInput('ELSE').appendField('else'); });
  counted('e_match', C.logic,
    function (count) { this.appendValueInput('VALUE').appendField('depending on').appendField(count, 'N'); },
    function (i) { this.appendValueInput('K' + i).appendField('is').appendField(text('value'), 'KEY' + i).appendField('→'); },
    function () { this.appendValueInput('ELSE').appendField('else'); });
}
V.define = define;

// --- document -> blocks ---------------------------------------------------------------
const blk = (type, fields, inputs, data) => {
  const b = { type };
  if (fields && !empty(fields)) b.fields = fields;
  if (inputs) {
    const ins = {};
    for (const k in inputs) if (inputs[k]) ins[k] = { block: inputs[k] };
    if (!empty(ins)) b.inputs = ins;
  }
  if (data && !empty(data)) b.data = JSON.stringify(data);
  return b;
};
const chain = list => {
  const xs = (list || []).filter(Boolean);
  for (let i = xs.length - 2; i >= 0; i--) xs[i].next = { block: xs[i + 1] };
  return xs[0] || null;
};
const tf = v => (v ? 'TRUE' : 'FALSE');
const str = v => (v === undefined || v === null ? '' : String(v));
const raw_action = a => blk('a_raw', { JSON: JSON.stringify(a) });
const raw_expr = e => blk('e_raw', { JSON: JSON.stringify(e) });
const only = (o, keys) => Object.keys(o).every(k => keys.includes(k));

function expr(e) {
  if (e === undefined || e === null) return null;
  if (typeof e === 'boolean') return blk('e_bool', { BOOL: String(e) });
  if (typeof e === 'number') return blk('e_number', { NUM: e });
  if (typeof e === 'string') return is_hex(e) ? blk('e_color', { COLOR: e.replace(/^#/, '').toUpperCase() }, null, e.startsWith('#') || e !== e.toUpperCase() ? { raw: e } : null)
                                              : blk('e_text', { TEXT: e });
  if (typeof e !== 'object' || Array.isArray(e)) return raw_expr(e);
  const k = Object.keys(e);
  if ('get' in e && only(e, ['get'])) return blk('e_get', { STATE: e.get });
  if ('ctl' in e && only(e, ['ctl', 'prop'])) return blk('e_ctl', { CTL: e.ctl, PROP: e.prop || 'down' }, null, e.prop ? null : { noprop: 1 });
  if ('group' in e && only(e, ['group', 'prop'])) return blk('e_group', { GROUP: e.group }, null, e.prop ? null : { noprop: 1 });
  if ('input' in e && only(e, ['input'])) return blk('e_input', { INPUT: e.input });
  if ('switch' in e && only(e, ['switch', 'prop']) && typeof e.switch === 'number')
    return blk('e_switch', { SWITCH: e.switch, PROP: e.prop || 'on' }, null, e.prop ? null : { noprop: 1 });
  if ('timer' in e && only(e, ['timer', 'prop'])) return blk('e_timer', { TIMER: e.timer }, null, e.prop ? null : { noprop: 1 });
  for (const op of ['eq', 'ne', 'lt', 'le', 'gt', 'ge'])
    if (op in e && k.length === 1 && Array.isArray(e[op]) && e[op].length === 2)
      return blk('e_compare', { OP: op }, { A: expr(e[op][0]), B: expr(e[op][1]) });
  for (const op of ['add', 'sub'])
    if (op in e && k.length === 1 && Array.isArray(e[op]) && e[op].length === 2)
      return blk('e_arith', { OP: op }, { A: expr(e[op][0]), B: expr(e[op][1]) });
  if ('not' in e && k.length === 1) return blk('e_not', null, { A: expr(e.not) });
  for (const op of ['and', 'or', 'concat'])
    if (op in e && k.length === 1 && Array.isArray(e[op]) && e[op].length >= 1 && e[op].length <= 16) {
      const ins = {};
      e[op].forEach((x, i) => { ins['I' + i] = expr(x); });
      const b = blk(op === 'concat' ? 'e_concat' : 'e_logic', op === 'concat' ? { N: e[op].length } : { OP: op, N: e[op].length }, ins);
      b.extraState = { n: e[op].length };
      return b;
    }
  if ('cond' in e && only(e, ['cond', 'else']) && Array.isArray(e.cond) && e.cond.length >= 1 && e.cond.length <= 16 &&
      e.cond.every(c => only(c, ['when', 'then']))) {
    const ins = { ELSE: expr(e.else) };
    e.cond.forEach((c, i) => { ins['W' + i] = expr(c.when); ins['T' + i] = expr(c.then); });
    const b = blk('e_cond', { N: e.cond.length }, ins);
    b.extraState = { n: e.cond.length };
    return b;
  }
  if ('match' in e && only(e, ['match', 'cases', 'else']) && e.cases && typeof e.cases === 'object') {
    const keys = Object.keys(e.cases);
    if (keys.length >= 1 && keys.length <= 16) {
      const fields = { N: keys.length }, ins = { VALUE: expr(e.match), ELSE: expr(e.else) };
      keys.forEach((key, i) => { fields['KEY' + i] = key; ins['K' + i] = expr(e.cases[key]); });
      const b = blk('e_match', fields, ins);
      b.extraState = { n: keys.length };
      return b;
    }
  }
  return raw_expr(e);
}

function midi(m) {
  if (!m) return null;
  if (typeof m !== 'object' || !['cc', 'pc', 'note'].includes(m.type)) return null;
  const n = m.type === 'cc' ? m.cc : m.type === 'pc' ? m.program : m.note;
  const val = m.type === 'note' ? m.velocity : m.value;
  const known = ['type', 'channel', 'cc', 'program', 'note', 'value', 'velocity', 'bank'];
  const extra = omit(m, known);
  const bank = m.bank && typeof m.bank === 'object' ? m.bank : null;
  if (bank) { if (!only(bank, ['msb', 'lsb'])) extra.bank = m.bank; }
  return blk('midi_msg', {
    TYPE: m.type, NUM: n || 0, CHANNEL: m.channel === undefined || m.channel === null ? '' : str(m.channel),
    MSB: bank ? str(bank.msb) : '', LSB: bank ? str(bank.lsb) : '',
  }, { VALUE: expr(val) }, extra);
}

function act(a) {
  if (!a || typeof a !== 'object') return raw_action(a);
  const A = (type, keys, fields, inputs) => only(a, ['op', ...keys]) ? blk(type, fields, inputs) : raw_action(a);
  switch (a.op) {
    case 'set': return A('a_set', ['target', 'value'], { TARGET: a.target }, { VALUE: expr(a.value) });
    case 'toggle': return A('a_toggle', ['target'], { TARGET: a.target });
    case 'cycle': return A('a_cycle', ['target'], { TARGET: a.target });
    case 'select': return A('a_select', ['group', 'value'], { GROUP: a.group }, { VALUE: expr(a.value) });
    case 'send': return midi(a.midi) ? A('a_send', ['midi'], null, { MIDI: midi(a.midi) }) : raw_action(a);
    case 'effect': return A('a_effect', ['ref', 'on'], { REF: a.ref }, { ON: expr(a.on) });
    case 'apply_scene': return A('a_apply_scene', ['scene', 'touch_amp'], { TOUCH_AMP: tf(a.touch_amp !== false) }, { SCENE: expr(a.scene) });
    case 'clear_scene': return A('a_clear_scene', ['scene'], null, { SCENE: expr(a.scene) });
    case 'if': return A('a_if', ['cond', 'then', 'else'], null, { COND: expr(a.cond), THEN: chain((a.then || []).map(act)), ELSE: chain((a.else || []).map(act)) });
    case 'match':
      if (!a.cases || typeof a.cases !== 'object') return raw_action(a);
      return A('a_match', ['value', 'cases', 'else'], null, {
        VALUE: expr(a.value),
        CASES: chain(Object.keys(a.cases).map(k => blk('match_case', { KEY: k }, { DO: chain((a.cases[k] || []).map(act)) }))),
        ELSE: chain((a.else || []).map(act)),
      });
    case 'after': return A('a_after', ['timer', 'ms', 'do'], { TIMER: a.timer, MS: a.ms }, { DO: chain((a.do || []).map(act)) });
    case 'cancel': return A('a_cancel', ['timer'], { TIMER: a.timer });
    case 'store': case 'recall':
      return A('a_' + a.op, ['snapshot', 'slot'], { SNAPSHOT: a.snapshot }, { SLOT: expr(a.slot) });
    case 'set_switch':
      if ('on' in a === 'value' in a) return raw_action(a);
      return A('a_set_switch', ['switch', 'on', 'value'], { SWITCH: a.switch, WHAT: 'on' in a ? 'on' : 'value' }, { VALUE: expr('on' in a ? a.on : a.value) });
    default: return raw_action(a);
  }
}
const acts = list => chain((list || []).map(act));

function param(p) {
  return blk('param', {
    ID: str(p.id), LABEL: str(p.label), MIN: p.min ?? 0, MAX: p.max ?? 127, DEFAULT: p.default ?? 64, STEP: p.step ?? 1,
  }, { MIDI: midi(p.midi) }, Object.assign(omit(p, ['id', 'label', 'midi', 'min', 'max', 'default', 'step']),
       { had: ['min', 'max', 'default', 'step'].filter(k => k in p) }));
}
const PARAM_DEFAULTS = { min: 0, max: 127, default: 64, step: 1 };

function control(c) {
  if (is_standard(c)) {
    return blk('std_control', {
      KIND: c.kind, INDEX: c.index || 1, NAME: str(c.name), SHORT: str(c.short), MODE: c.mode,
      CHANNEL: c.channel === undefined ? 'default' : str(c.channel), CC: c.cc || 0,
    }, null, omit(c, ['kind', 'index', 'name', 'short', 'mode', 'channel', 'cc']));
  }
  const kind = EVENTS[c.kind] ? c.kind : null;
  if (!kind) return null;
  const on = c.on || {};
  const fields = { ID: str(c.id), NAME: str(c.name), SHORT: str(c.short) };
  if (kind !== 'encoder') fields.INDEX = c.index || 1;
  if (kind === 'expression') fields.EXP_MODE = c.exp_mode || 'continuous';
  const inputs = {};
  const handlers = [];
  for (const [, ev] of EVENTS[kind]) if (on[ev]) handlers.push(blk('on_event', { EVENT: ev }, { DO: acts(on[ev]) }));
  const on_extra = {};
  for (const ev of INBOUND) for (const h of on[ev] || []) {
    handlers.push(blk('inbound', { EVENT: ev, MATCH: h.match === undefined ? '' : str(h.match) },
                      { DO: acts(h.do) }, omit(h, ['match', 'do'])));
  }
  inputs.HANDLERS = chain(handlers);
  for (const ev in on) if (!EVENTS[kind].some(e => e[1] === ev) && !INBOUND.includes(ev)) on_extra[ev] = on[ev];
  if (kind === 'switch') {
    inputs.COLOR = expr(c.color); inputs.LABEL = expr(c.label); inputs.BLINK = expr(c.blink);
    inputs.PARAMS = chain((c.params || []).map(param));
  }
  const extra = omit(c, ['kind', 'index', 'id', 'name', 'short', 'on', 'exp_mode',
                         ...(kind === 'switch' ? ['color', 'label', 'blink', 'params'] : [])]);
  if (!empty(on_extra)) extra.on_extra = on_extra;
  if (c.exp_mode === undefined && kind === 'expression') extra.no_exp_mode = 1;
  return blk(kind, fields, inputs, extra);
}

function to_state(doc) {
  doc = doc || {};
  const device = doc.device || {};
  const pe = doc.param_edit;
  const bindings = doc.bindings || {};
  // Names first, so the reference dropdowns accept them while loading.
  const ids = (xs, k = 'id') => (xs || []).map(x => x && x[k]).filter(Boolean);
  const timers = [];
  JSON.stringify(doc, (k, v) => { if (v && v.op === 'after' && v.timer) timers.push(v.timer); return v; });
  V.preload = {
    state: ids(doc.state), binding: Object.keys(bindings), group: ids(doc.groups),
    scene: Object.keys(doc.scenes || {}), snapshot: ids(doc.snapshots), timer: timers, control: ids(doc.controls),
  };
  const root_data = omit(doc, ['device', 'param_edit', 'controls', 'state', 'bindings', 'groups', 'scenes', 'snapshots', 'on_midi']);
  const dev_extra = omit(device, ['name', 'default_channel']);
  if (!empty(dev_extra)) root_data.device_extra = dev_extra;
  if (pe) root_data.param_edit = omit(pe, ['enabled', 'hold_ms']), root_data.has_pe = 1;
  if (pe && pe.enabled === undefined) root_data.pe_no_enabled = 1;
  if (pe && pe.hold_ms === undefined) root_data.pe_no_hold = 1;
  if (device.default_channel === undefined) root_data.no_channel = 1;

  const state = (doc.state || []).map(s => blk('state_decl', {
    ID: str(s.id), TYPE: s.type || 'bool', VALUES: (s.values || []).join(', '),
    DEFAULT: str(s.default), MIN: str(s.min), MAX: str(s.max), PERSIST: tf(s.persist),
  }, null, omit(s, ['id', 'type', 'values', 'default', 'min', 'max', 'persist'])));
  const binds = Object.keys(bindings).map(id => {
    const b = bindings[id] || {};
    return blk('binding', { ID: id, STATE: str(b.state), ON_VALUE: b.on_value ?? 127, OFF_VALUE: b.off_value ?? 0 },
      { BYPASS: midi(b.bypass), SELECT: midi(b.select), POSITION: midi(b.position), PARAMS: chain((b.params || []).map(param)) },
      omit(b, ['state', 'on_value', 'off_value', 'bypass', 'select', 'position', 'params']));
  });
  const groups = (doc.groups || []).map(g => blk('group', { ID: str(g.id), STATE: str(g.state) },
    { MEMBERS: chain(Object.keys(g.members || {}).map(v => blk('member', { VALUE: v, BINDING: str(g.members[v]) }))) },
    Object.assign(omit(g, ['id', 'state', 'members']), g.members ? {} : { no_members: 1 })));
  const scenes = Object.keys(doc.scenes || {}).map(id => {
    const s = doc.scenes[id] || {};
    return blk('scene', { ID: id, AMP: str(s.amp), EFFECTS: (s.effects_on || []).join(', ') }, null,
      omit(s, ['amp', 'effects_on']));
  });
  const snaps = (doc.snapshots || []).map(s => blk('snapshot', {
    ID: str(s.id), SLOTS: s.slots ?? 1, PERSIST: tf(s.persist), STATES: (s.states || []).join(', '),
  }, null, omit(s, ['id', 'slots', 'persist', 'states'])));
  const on_midi = (doc.on_midi || []).map(h => blk('on_midi', { EVENT: h.event || 'cc', CHANNEL: h.channel || 0 },
    { CASES: chain((h.cases || []).map(cs => blk('midi_case', { MATCH: cs.match ?? 0 }, { DO: acts(cs.do) }, omit(cs, ['match', 'do'])))) },
    omit(h, ['event', 'channel', 'cases'])));
  const controls = (doc.controls || []).map(control).filter(Boolean);
  controls.forEach((b, i) => {        // keep the document's order; laid out like the pedal by arrange()
    const d = b.data ? JSON.parse(b.data) : {};
    d.ord = i;
    b.data = JSON.stringify(d);
    b.x = 20 + (i % 5) * 420; b.y = 400 + Math.floor(i / 5) * 500;
  });

  const root_block = blk('pedal', {
    NAME: str(device.name), CHANNEL: device.default_channel || 1,
    PE_ON: tf(!pe || pe.enabled !== false), HOLD_MS: (pe && pe.hold_ms) || 2000,
  }, {
    STATE: chain(state), BINDINGS: chain(binds), GROUPS: chain(groups),
    SCENES: chain(scenes), SNAPSHOTS: chain(snaps), ON_MIDI: chain(on_midi),
  }, root_data);
  root_block.x = 20; root_block.y = 20;
  return { blocks: { languageVersion: 0, blocks: [root_block, ...controls] } };
}
V.to_state = to_state;

V.arrange = function (ws) {
  // Rows like the pedal: settings on top, switches 1-5, 6-10, then the
  // encoder and pedals. Each row is as tall as its tallest block.
  const tops = ws.getTopBlocks(false);
  const root_b = tops.find(b => b.type === 'pedal');
  const ctls = tops.filter(b => ['switch', 'std_control', 'encoder', 'expression'].includes(b.type));
  const kind = b => b.type === 'std_control' ? b.getFieldValue('KIND') : b.type;
  const index = b => +(b.getFieldValue('INDEX') || 0);
  const rows = [[], [], []];
  for (const b of ctls) {
    const k = kind(b);
    rows[k === 'switch' ? (index(b) <= 5 ? 0 : 1) : 2].push(b);
  }
  for (const r of rows) r.sort((a, b) => (kind(a) === kind(b) ? 0 : kind(a) === 'encoder' ? -1 : 1) || index(a) - index(b));
  const gap = 40;
  let y = 20;
  if (root_b) { root_b.moveTo(new root.Blockly.utils.Coordinate(20, y)); y += root_b.getHeightWidth().height + gap * 2; }
  for (const r of rows) {
    let x = 20, h = 0;
    for (const b of r) {
      b.moveTo(new root.Blockly.utils.Coordinate(x, y));
      const s = b.getHeightWidth();
      x += s.width + gap; h = Math.max(h, s.height);
    }
    if (r.length) y += h + gap * 2;
  }
};

// --- blocks -> document ---------------------------------------------------------------
const F = (b, k) => (b.fields || {})[k];
const IN = (b, k) => { const i = (b.inputs || {})[k]; return i && i.block ? i.block : null; };
const list_of = b => { const out = []; for (let x = b; x; x = x.next && x.next.block) out.push(x); return out; };
const D = b => { try { return b.data ? JSON.parse(b.data) : {}; } catch (e) { return {}; } };
const numish = s => { const t = String(s).trim(); return t === '' ? undefined : /^-?\d+$/.test(t) ? +t : t; };
const csv = s => String(s || '').split(',').map(x => x.trim()).filter(Boolean);
const put = (o, k, v) => { if (v !== undefined && v !== null) o[k] = v; return o; };

function e_of(b) {
  if (!b) return undefined;
  const d = D(b);
  switch (b.type) {
    case 'e_number': return +F(b, 'NUM');
    case 'e_text': return F(b, 'TEXT') ?? '';
    case 'e_bool': return F(b, 'BOOL') === 'true';
    case 'e_color': return d.raw && d.raw.replace(/^#/, '').toUpperCase() === F(b, 'COLOR') ? d.raw : F(b, 'COLOR');
    case 'e_get': return { get: F(b, 'STATE') };
    case 'e_ctl': return d.noprop && F(b, 'PROP') === 'down' ? { ctl: F(b, 'CTL') } : { ctl: F(b, 'CTL'), prop: F(b, 'PROP') };
    case 'e_group': return d.noprop ? { group: F(b, 'GROUP') } : { group: F(b, 'GROUP'), prop: 'active' };
    case 'e_input': return { input: F(b, 'INPUT') };
    case 'e_switch': return d.noprop && F(b, 'PROP') === 'on' ? { switch: +F(b, 'SWITCH') } : { switch: +F(b, 'SWITCH'), prop: F(b, 'PROP') };
    case 'e_timer': return d.noprop ? { timer: F(b, 'TIMER') } : { timer: F(b, 'TIMER'), prop: 'running' };
    case 'e_compare': case 'e_arith': return { [F(b, 'OP')]: [e_of(IN(b, 'A')), e_of(IN(b, 'B'))] };
    case 'e_not': return { not: e_of(IN(b, 'A')) };
    case 'e_logic': case 'e_concat': {
      const n = (b.extraState && b.extraState.n) || 2, xs = [];
      for (let i = 0; i < n; i++) { const x = e_of(IN(b, 'I' + i)); if (x !== undefined) xs.push(x); }
      return { [b.type === 'e_concat' ? 'concat' : F(b, 'OP')]: xs };
    }
    case 'e_cond': {
      const n = (b.extraState && b.extraState.n) || 2, cs = [];
      for (let i = 0; i < n; i++) {
        const w = e_of(IN(b, 'W' + i)), t = e_of(IN(b, 'T' + i));
        if (w !== undefined || t !== undefined) cs.push({ when: w, then: t });
      }
      return put({ cond: cs }, 'else', e_of(IN(b, 'ELSE')));
    }
    case 'e_match': {
      const n = (b.extraState && b.extraState.n) || 2, cases = {};
      for (let i = 0; i < n; i++) cases[F(b, 'KEY' + i)] = e_of(IN(b, 'K' + i));
      return put({ match: e_of(IN(b, 'VALUE')), cases }, 'else', e_of(IN(b, 'ELSE')));
    }
    case 'e_raw': try { return JSON.parse(F(b, 'JSON')); } catch (e) { return F(b, 'JSON'); }
    default: return undefined;
  }
}

function midi_of(b) {
  if (!b || b.type !== 'midi_msg') return undefined;
  const t = F(b, 'TYPE'), m = { type: t };
  const ch = numish(F(b, 'CHANNEL'));
  if (ch !== undefined) m.channel = ch;
  m[t === 'cc' ? 'cc' : t === 'pc' ? 'program' : 'note'] = +F(b, 'NUM');
  const v = e_of(IN(b, 'VALUE'));
  if (t !== 'pc' && v !== undefined) m[t === 'note' ? 'velocity' : 'value'] = v;
  const msb = numish(F(b, 'MSB')), lsb = numish(F(b, 'LSB'));
  if (t === 'pc' && (msb !== undefined || lsb !== undefined)) m.bank = put(put({}, 'msb', msb), 'lsb', lsb);
  return Object.assign(m, D(b));
}

function a_of(b) {
  const body = k => acts_of(IN(b, k));
  switch (b.type) {
    case 'a_set': return { op: 'set', target: F(b, 'TARGET'), value: e_of(IN(b, 'VALUE')) };
    case 'a_toggle': return { op: 'toggle', target: F(b, 'TARGET') };
    case 'a_cycle': return { op: 'cycle', target: F(b, 'TARGET') };
    case 'a_select': return { op: 'select', group: F(b, 'GROUP'), value: e_of(IN(b, 'VALUE')) };
    case 'a_send': return { op: 'send', midi: midi_of(IN(b, 'MIDI')) };
    case 'a_effect': return { op: 'effect', ref: F(b, 'REF'), on: e_of(IN(b, 'ON')) };
    case 'a_apply_scene': {
      const a = { op: 'apply_scene', scene: e_of(IN(b, 'SCENE')) };
      if (!truthy(F(b, 'TOUCH_AMP'))) a.touch_amp = false;
      return a;
    }
    case 'a_clear_scene': return { op: 'clear_scene', scene: e_of(IN(b, 'SCENE')) };
    case 'a_if': {
      const a = { op: 'if', cond: e_of(IN(b, 'COND')), then: body('THEN') };
      const e = body('ELSE');
      if (e.length) a.else = e;
      return a;
    }
    case 'a_match': {
      const cases = {};
      for (const c of list_of(IN(b, 'CASES'))) cases[F(c, 'KEY')] = acts_of(IN(c, 'DO'));
      const a = { op: 'match', value: e_of(IN(b, 'VALUE')), cases };
      const e = body('ELSE');
      if (e.length) a.else = e;
      return a;
    }
    case 'a_after': return { op: 'after', timer: F(b, 'TIMER'), ms: +F(b, 'MS'), do: body('DO') };
    case 'a_cancel': return { op: 'cancel', timer: F(b, 'TIMER') };
    case 'a_store': case 'a_recall':
      return put({ op: b.type.slice(2), snapshot: F(b, 'SNAPSHOT') }, 'slot', e_of(IN(b, 'SLOT')));
    case 'a_set_switch': return { op: 'set_switch', switch: +F(b, 'SWITCH'), [F(b, 'WHAT')]: e_of(IN(b, 'VALUE')) };
    case 'a_raw': try { return JSON.parse(F(b, 'JSON')); } catch (e) { return { op: 'script', src: F(b, 'JSON') }; }
    default: return undefined;
  }
}
function acts_of(b) { return list_of(b).map(a_of).filter(Boolean); }

function param_of(b) {
  const d = D(b), had = d.had || [];
  const p = { id: F(b, 'ID') };
  if (F(b, 'LABEL')) p.label = F(b, 'LABEL');
  put(p, 'midi', midi_of(IN(b, 'MIDI')));
  for (const k of ['min', 'max', 'default', 'step']) {
    const v = +F(b, k.toUpperCase());
    if (had.includes(k) || v !== PARAM_DEFAULTS[k]) p[k] = v;
  }
  return Object.assign(p, omit(d, ['had']));
}

function control_of(b) {
  const d = D(b);
  if (b.type === 'std_control') {
    const c = { kind: F(b, 'KIND'), index: +F(b, 'INDEX') };
    if (F(b, 'NAME')) c.name = F(b, 'NAME');
    if (F(b, 'SHORT')) c.short = F(b, 'SHORT');
    c.mode = F(b, 'MODE');
    const ch = numish(F(b, 'CHANNEL'));
    c.channel = ch === undefined ? 'default' : ch;
    c.cc = +F(b, 'CC');
    if (c.kind === 'encoder' && !('index' in d)) delete c.index;
    return Object.assign(c, omit(d, ['ord']));
  }
  const kind = b.type;
  const id = F(b, 'ID') || (kind === 'switch' ? 'sw' + F(b, 'INDEX') : kind === 'encoder' ? 'enc' : 'exp' + F(b, 'INDEX'));
  const c = { id, kind };
  if (kind !== 'encoder') c.index = +F(b, 'INDEX');
  if (F(b, 'NAME')) c.name = F(b, 'NAME');
  if (F(b, 'SHORT')) c.short = F(b, 'SHORT');
  if (kind === 'expression' && !(d.no_exp_mode && F(b, 'EXP_MODE') === 'continuous')) c.exp_mode = F(b, 'EXP_MODE');
  const on = {};
  for (const h of list_of(IN(b, 'HANDLERS'))) {
    if (h.type === 'on_event') { const ev = F(h, 'EVENT'); on[ev] = (on[ev] || []).concat(acts_of(IN(h, 'DO'))); continue; }
    if (h.type !== 'inbound') continue;
    const ev = F(h, 'EVENT');
    const rec = {};
    const m = numish(F(h, 'MATCH'));
    if (m !== undefined) rec.match = m;
    Object.assign(rec, D(h));
    rec.do = acts_of(IN(h, 'DO'));
    (on[ev] = on[ev] || []).push(rec);
  }
  Object.assign(on, d.on_extra || {});
  if (!empty(on)) c.on = on;
  if (kind === 'switch') {
    put(c, 'color', e_of(IN(b, 'COLOR')));
    put(c, 'label', e_of(IN(b, 'LABEL')));
    put(c, 'blink', e_of(IN(b, 'BLINK')));
    const ps = list_of(IN(b, 'PARAMS')).map(param_of);
    if (ps.length) c.params = ps;
  }
  return Object.assign(c, omit(d, ['on_extra', 'no_exp_mode', 'ord']));
}

function from_state(st) {
  const tops = (st && st.blocks && st.blocks.blocks) || [];
  const root_b = tops.find(b => b.type === 'pedal');
  if (!root_b) return null;
  const d = D(root_b);
  const doc = {};
  for (const k in d) if (!['device_extra', 'param_edit', 'has_pe', 'pe_no_enabled', 'pe_no_hold', 'no_channel'].includes(k)) doc[k] = d[k];
  if (!doc.icapn_dsl) doc.icapn_dsl = '0.2';
  const device = { name: F(root_b, 'NAME') };
  if (!(d.no_channel && +F(root_b, 'CHANNEL') === 1)) device.default_channel = +F(root_b, 'CHANNEL');
  doc.device = Object.assign(device, d.device_extra || {});

  const binds = list_of(IN(root_b, 'BINDINGS'));
  if (binds.length) {
    doc.bindings = {};
    for (const b of binds) {
      const r = {};
      put(r, 'bypass', midi_of(IN(b, 'BYPASS')));
      put(r, 'select', midi_of(IN(b, 'SELECT')));
      put(r, 'position', midi_of(IN(b, 'POSITION')));
      if (F(b, 'STATE')) r.state = F(b, 'STATE');
      if (+F(b, 'ON_VALUE') !== 127) r.on_value = +F(b, 'ON_VALUE');
      if (+F(b, 'OFF_VALUE') !== 0) r.off_value = +F(b, 'OFF_VALUE');
      const ps = list_of(IN(b, 'PARAMS')).map(param_of);
      if (ps.length) r.params = ps;
      doc.bindings[F(b, 'ID')] = Object.assign(r, D(b));
    }
  }
  const state = list_of(IN(root_b, 'STATE')).map(b => {
    const t = F(b, 'TYPE'), s = { id: F(b, 'ID'), type: t };
    if (t === 'enum') s.values = csv(F(b, 'VALUES'));
    const def = String(F(b, 'DEFAULT') ?? '').trim();
    if (def !== '') s.default = t === 'bool' ? def === 'true' : t === 'int' ? +def : def;
    if (t === 'int') { put(s, 'min', numish(F(b, 'MIN'))); put(s, 'max', numish(F(b, 'MAX'))); }
    if (truthy(F(b, 'PERSIST'))) s.persist = true;
    return Object.assign(s, D(b));
  });
  if (state.length) doc.state = state;
  const groups = list_of(IN(root_b, 'GROUPS')).map(b => {
    const dg = D(b);
    const g = { id: F(b, 'ID') };
    Object.assign(g, omit(dg, ['no_members']));
    g.state = F(b, 'STATE');
    const ms = list_of(IN(b, 'MEMBERS'));
    if (ms.length || !dg.no_members) { g.members = {}; for (const m of ms) g.members[F(m, 'VALUE')] = F(m, 'BINDING'); }
    return g;
  });
  if (groups.length) doc.groups = groups;
  const scenes = list_of(IN(root_b, 'SCENES'));
  if (scenes.length) {
    doc.scenes = {};
    for (const b of scenes) {
      const s = {};
      if (F(b, 'AMP')) s.amp = F(b, 'AMP');
      s.effects_on = csv(F(b, 'EFFECTS'));
      doc.scenes[F(b, 'ID')] = Object.assign(s, D(b));
    }
  }
  if (d.has_pe || !truthy(F(root_b, 'PE_ON')) || +F(root_b, 'HOLD_MS') !== 2000) {
    const pe = {};
    if (!(d.pe_no_enabled && truthy(F(root_b, 'PE_ON')))) pe.enabled = truthy(F(root_b, 'PE_ON'));
    Object.assign(pe, d.param_edit || {});
    if (!(d.pe_no_hold && +F(root_b, 'HOLD_MS') === 2000)) pe.hold_ms = +F(root_b, 'HOLD_MS');
    doc.param_edit = pe;
  }
  // Controls: every control block on the workspace, in the document's order;
  // new ones after, by kind and number.
  const KORDER = { switch: 0, std_control: 0, encoder: 1, expression: 2 };
  const ctl_blocks = tops.filter(b => b.type in KORDER).map(b => {
    const d = D(b);
    return { b, ord: d.ord ?? 1e9, k: KORDER[b.type === 'std_control' ? F(b, 'KIND') : b.type] ?? 0, i: +(F(b, 'INDEX') ?? 0) };
  });
  ctl_blocks.sort((x, y) => x.ord - y.ord || x.k - y.k || x.i - y.i);
  doc.controls = ctl_blocks.map(x => control_of(x.b));
  const on_midi = list_of(IN(root_b, 'ON_MIDI')).map(b => {
    const h = { event: F(b, 'EVENT') };
    if (+F(b, 'CHANNEL')) h.channel = +F(b, 'CHANNEL');
    h.cases = list_of(IN(b, 'CASES')).map(c => Object.assign({ match: +F(c, 'MATCH') }, D(c), { do: acts_of(IN(c, 'DO')) }));
    return Object.assign(h, D(b));
  });
  if (on_midi.length) doc.on_midi = on_midi;
  const snaps = list_of(IN(root_b, 'SNAPSHOTS')).map(b => {
    const s = { id: F(b, 'ID'), states: csv(F(b, 'STATES')) };
    if (+F(b, 'SLOTS') !== 1 || 'slots' in D(b)) s.slots = +F(b, 'SLOTS');
    if (truthy(F(b, 'PERSIST'))) s.persist = true;
    return Object.assign(s, omit(D(b), ['slots']));
  });
  if (snaps.length) doc.snapshots = snaps;
  return doc;
}
V.from_state = from_state;

// --- toolbox ----------------------------------------------------------------------------
const B = (type, inputs, fields) => {
  const b = { kind: 'block', type };
  if (inputs) b.inputs = inputs;
  if (fields) b.fields = fields;
  return b;
};
const sh = (type, fields) => ({ shadow: { type, fields } });
const blk_in = (type, fields) => ({ block: { type, fields } });
V.toolbox = {
  kind: 'categoryToolbox',
  contents: [
    { kind: 'category', name: 'Controls', colour: C.control, contents: [
      B('switch'), B('std_control'), B('encoder'), B('expression'), B('on_event'), B('inbound'),
      B('param', { MIDI: blk_in('midi_msg', { TYPE: 'cc', NUM: 70 }) }),
    ] },
    { kind: 'category', name: 'State', colour: C.state, contents: [
      B('state_decl'), B('a_set', { VALUE: sh('e_bool', { BOOL: 'true' }) }), B('a_toggle'), B('a_cycle'), B('e_get'),
    ] },
    { kind: 'category', name: 'MIDI', colour: C.midi, contents: [
      B('a_send', { MIDI: blk_in('midi_msg', { TYPE: 'cc', NUM: 20 }) }),
      B('midi_msg', { VALUE: sh('e_number', { NUM: 127 }) }, { TYPE: 'cc', NUM: 20 }),
      B('binding', { BYPASS: blk_in('midi_msg', { TYPE: 'cc', NUM: 40 }) }),
      B('a_effect', { ON: sh('e_bool', { BOOL: 'true' }) }),
      B('on_midi'), B('midi_case'),
    ] },
    { kind: 'category', name: 'Logic', colour: C.logic, contents: [
      B('a_if'), B('a_match'), B('match_case'), B('e_compare'), B('e_logic'), B('e_not'), B('e_cond'), B('e_match'), B('e_arith'),
    ] },
    { kind: 'category', name: 'Values', colour: C.value, contents: [
      B('e_number'), B('e_bool'), B('e_text'), B('e_color'), B('e_concat'), B('e_input'), B('e_ctl'),
    ] },
    { kind: 'category', name: 'Standard switches', colour: C.bridge, contents: [
      B('e_switch'), B('a_set_switch', { VALUE: sh('e_bool', { BOOL: 'true' }) }),
    ] },
    { kind: 'category', name: 'Scenes and groups', colour: C.scene, contents: [
      B('scene'), B('a_apply_scene', { SCENE: sh('e_text', { TEXT: 'scene' }) }), B('a_clear_scene', { SCENE: sh('e_text', { TEXT: 'scene' }) }),
      B('group'), B('member'), B('a_select'), B('e_group'),
      B('snapshot'), B('a_store'), B('a_recall'),
    ] },
    { kind: 'category', name: 'Timers', colour: C.timer, contents: [
      B('a_after'), B('a_cancel'), B('e_timer'),
    ] },
    { kind: 'category', name: 'Raw JSON', colour: C.raw, contents: [B('a_raw'), B('e_raw')] },
  ],
};
})(typeof window !== 'undefined' ? window : globalThis);
