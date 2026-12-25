const fs = require('node:fs');
const vm = require('node:vm');
const assert = require('node:assert/strict');
const swift = fs.readFileSync('ios/AnkiPad/ReviewerWebView.swift', 'utf8');
const source = swift.match(/static let reviewTapScript = #"""\n([\s\S]*?)\n\s*"""#/)[1];
const listeners = {}, timers = new Map(), delivered = [];
let nextTimer = 0, collapsed = true, now = 0, hit = null, cleared = 0;
class Element {
  constructor(interactive = false) { this.interactive = interactive; }
  matches() { return this.interactive; }
  closest() { return this.interactive ? this : null; }
}
const context = {
  Element, innerWidth: 1000, innerHeight: 500,
  document: {addEventListener(name, handler) { listeners[name] = handler; }, elementFromPoint: () => hit},
  performance: {now: () => now},
  getSelection: () => ({isCollapsed: collapsed, removeAllRanges() { cleared += 1; collapsed = true; }}),
  clearTimeout: id => timers.delete(id),
  setTimeout: callback => { timers.set(++nextTimer, callback); return nextTimer; },
  window: {__ankiPadTapToken: 'first', webkit: {messageHandlers: {reviewTap: {postMessage: body => delivered.push(body)}}}},
};
vm.runInNewContext(source, context);
const click = (overrides = {}) => listeners.click({
  isTrusted: true, defaultPrevented: false, detail: 1, button: 0,
  clientX: 250, clientY: 400, composedPath: () => [new Element()], ...overrides,
});
const flush = () => { const pending = [...timers.values()]; timers.clear(); pending.forEach(fn => fn()); };
click(); flush();
assert.equal(delivered.length, 1);
assert.equal(delivered[0].x, 0.25); assert.equal(delivered[0].y, 0.8);
for (const event of [{isTrusted:false}, {defaultPrevented:true}, {detail:2}, {button:1}, {composedPath:()=>[new Element(true)]}]) {
  click(event); flush();
}
assert.equal(delivered.length, 1);
collapsed = false; click(); flush(); collapsed = true;
click(); collapsed = false; flush(); collapsed = true;
click(); listeners.pointerdown(); flush();
click(); context.window.__ankiPadTapToken = 'second'; flush();
assert.equal(delivered.length, 1);
click(); click({detail:2}); click({detail:3}); flush();
assert.equal(delivered.length, 1);
// Whole-card gestures: never on a control; a double tap silences the single taps it consists of.
const gesture = context.window.__ankiPadCardGesture;
hit = new Element(true); assert.equal(gesture(0.5, 0.5, false), false); assert.equal(gesture(0.5, 0.5, true), false);
hit = new Element(); assert.equal(gesture(0.5, 0.5, false), true);
collapsed = false; assert.equal(gesture(0.5, 0.5, false), false); assert.equal(gesture(0.5, 0.5, true), true);
assert.equal(cleared, 1); assert.equal(collapsed, true);
click(); now += 400; flush(); assert.equal(delivered.length, 1);
now += 400; click(); now += 400; flush(); assert.equal(delivered.length, 2);
click(); assert.equal(gesture(0.5, 0.5, true), true); flush(); assert.equal(delivered.length, 2);
hit = null; assert.equal(gesture(0.5, 0.5, false), true);
// A zoomed card: the point belongs to the part which is on screen.
let asked = null;
context.document.elementFromPoint = (x, y) => { asked = [x, y]; return null; };
context.window.visualViewport = {offsetLeft: 200, offsetTop: 100, width: 500, height: 250};
gesture(0.5, 0.2, true); assert.deepEqual(asked, [450, 150]);
now += 800; click({clientX: 325, clientY: 300}); now += 400; flush();
assert.equal(delivered.at(-1).x, 0.25); assert.equal(delivered.at(-1).y, 0.8);
console.log('PASS: actual touch bridge filtering, selection, delayed cancellation and render token');
