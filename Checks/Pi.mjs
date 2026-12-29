// Execute the local Pi editor and paste handler with a synthetic PNG.
// The two clipboard adapters never access the system pasteboard.
import { mock } from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import {pathToFileURL} from 'node:url';
const agent=path.join(os.homedir(),'.pi/agent');
const v=fs.readFileSync(path.join(agent,'install/current-version'),'utf8').trim();
const base=pathToFileURL(path.join(agent,'install/releases',v,'node_modules/@earendil-works/pi-coding-agent/dist')+'/');
const url=s=>new URL(s,base);
const png=fs.readFileSync(new URL('../private/theme-玻璃-0.png', import.meta.url));
const files = await import(url('utils/clipboard.js'));
const images = await import(url('utils/clipboard-image.js'));
mock.module(url('utils/clipboard.js'), {exports:{...files,readClipboardFilePaths:async()=>null,readClipboardText:async()=>assert.fail('unexpected text fallback')}});
mock.module(url('utils/clipboard-image.js'), {exports:{...images,readClipboardImage:async()=>({mimeType:'image/png',bytes:png})}});
const {InteractiveMode}=await import(url('modes/interactive/interactive-mode.js'));
const {CustomEditor}=await import(url('modes/interactive/components/custom-editor.js'));
const {KeybindingsManager}=await import(url('core/keybindings.js'));
const {APP_TITLE}=await import(url('config.js'));
const dir=fs.mkdtempSync(path.join(os.tmpdir(),'oh-my-clipboard-pi-'));
try {
process.env.TMPDIR=dir;
const keybindings=KeybindingsManager.create(agent);
let pending, result;
const receiver={editor:{insertTextAtCursor:p=>{result=p}}, ui:{requestRender(){}},showError:msg=>assert.fail(msg)};
const editor={keybindings,isShowingAutocomplete:()=>false,onPasteImage(){pending=InteractiveMode.prototype.handleClipboardPaste.call(receiver)}};
CustomEditor.prototype.handleInput.call(editor,'\x16');
assert(pending);
await pending;
assert.equal(path.dirname(result),dir);
assert.match(path.basename(result),/^pi-clipboard-[a-f0-9-]+\.png$/);
assert(fs.readFileSync(result).equals(png));
console.log('PASS Pi',v,APP_TITLE,'Ctrl+V -> synthetic PNG -> local editor path, no submit');
} finally {
  for (const name of fs.readdirSync(dir)) {
    if (/^pi-clipboard-[a-f0-9-]+\.png$/.test(name)) fs.unlinkSync(path.join(dir, name));
  }
  fs.rmdirSync(dir);
}
