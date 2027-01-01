// The folding test data of tom_aibuild_base: inputs rendered by the TypeScript
// API's own writers (tom_aiom_ts_api, built: npm run build).
// Usage: node generate.js <tom_aiom_ts_api folder> <this folder>
const path = require('path');
const fs = require('fs');
const [api, out] = process.argv.slice(2);
const queue = require(path.join(api, 'dist/src/queue.js'));
const chat = require(path.join(api, 'dist/src/chatVariables.js'));
const yaml = require(path.join(api, 'node_modules/yaml')); // the fork al-the-bear/tom_yaml
const npmYaml = require(path.join(api, 'node_modules/yaml-npm')); // npm's yaml 2.9.1

let seed = 7;
const rnd = () => (seed = (seed * 1103515245 + 12345) % 2147483648) / 2147483648;
const word = () => {
  const n = 1 + Math.floor(rnd() * 11);
  let w = '';
  for (let i = 0; i < n; i++) w += 'abcdefghijklmnopqrstuvwxyz'[Math.floor(rnd() * 26)];
  return w;
};
const words = (n) => Array.from({ length: n }, word).join(' ');

const para = () => `${words(30)}. ${words(20)}.`;
const multi = [
  para(),
  '',
  `- **${words(2)}:** ${words(25)}`,
  `- ${words(28)}`,
  '',
  para(),
].join('\n');
const moreIndented = [para(), '', '    code line one that is indented', '    ' + words(30), '', para()].join('\n');
const noSpaces = 'x'.repeat(150) + ' and more ' + words(10);
const keepChomp = `${para()}\n\n`;
const leadingSpace = `  ${words(5)}\n${words(25)}`;
const backtick = '`' + words(30) + '` starts with a backtick';
const singleQ = `"${words(30)}" in double quotes`;
const ctrl = `bell\u0007 ${words(30)}`;
const colon = `${words(12)}: ${words(20)}`;
const hash = `${words(15)} #${words(15)}`;
const longPlain = words(45);
const trailingSpaceLine = `${words(20)} \n${words(20)}`;

const entry = {
  meta: { id: 'e1', quest: 'q', status: 'sent', created: '2027-01-01T08:00:00.000Z', 'main-prompt': 'P1', updated: '2027-01-01T09:00:00.000Z' },
  'prompt-queue': [
    { id: 'P1', name: 'Main Prompt', type: 'main', 'prompt-text': longPlain, 'expanded-text': multi, 'answer-text': moreIndented },
    { id: 'F1', name: 'Follow-up', type: 'followup', 'prompt-text': noSpaces, 'answer-text': keepChomp },
    { id: 'F2', name: 'Follow-up', type: 'followup', 'prompt-text': backtick, 'expanded-text': singleQ, 'answer-text': leadingSpace },
  ],
};
const inbox = {
  inbox: 1,
  from: { quest: 'build_tom', run: 'quest-keeper', host: 'host1', 'sent-at': '2027-01-01T09:00:00.000Z' },
  text: multi + '\n\n' + moreIndented,
  run: 'quest-keeper',
  template: longPlain,
};
const generic = {
  plain: longPlain,
  colon, hash, ctrl, trailingSpaceLine,
  nested: { deeper: { text: multi, list: [longPlain, multi, backtick, singleQ, [longPlain, words(3)]] } },
  items: [{ a: longPlain, b: noSpaces }, moreIndented, keepChomp],
  empty: [],
  emptyMap: {},
  short: 'ok',
  number: 3,
};
const chatvars = {
  quest: 'ai_runtime', role: '', activeProjects: [longPlain], todo: '', todoFile: 'all',
  custom: { subject: longPlain, notes: multi },
  changeLog: [{ timestamp: '2027-01-01T09:00:00.000Z', key: 'subject', oldValue: '', newValue: longPlain, source: 'agent' }],
};

fs.mkdirSync(out, { recursive: true });
const write = (name, json, text) => {
  fs.writeFileSync(path.join(out, `${name}.json`), JSON.stringify(json, null, 2) + '\n');
  fs.writeFileSync(path.join(out, name), text);
};
write('entry.entry.queue.yaml', entry, queue.renderQueueEntry(entry));
write('inbox.inbox.queue.yaml', inbox, queue.renderQueueInboxItem(inbox));
write('generic.prompt-panel.yaml', generic, chat.LOCAL_STATE_KINDS.promptPanel.render(generic));
write('chat.chatvariable.yaml', chatvars, chat.renderChatVariables(chatvars));
// Where npm's yaml 2.9.1 writes a text that reads back as another string
// (`npm`), and the fork's text (`fork`), which the POM writes.
const departures = [
  { t: `  ${words(40)}\n${words(5)}` }, // folded block, first line starts with spaces
  { t: `\ta"\n  \n*      ${words(40)}` }, // a whitespace-only line in a folded block
  { t: `bell\u0007 ${'word '.repeat(10)}  \n \nend of it` }, // double quotes, spaces around line breaks
].map((doc) => ({ doc, npm: npmYaml.stringify(doc, { lineWidth: 120 }), fork: yaml.stringify(doc, { lineWidth: 120 }) }));
fs.writeFileSync(path.join(out, 'departures.json'), JSON.stringify(departures, null, 2) + '\n');
// lineWidth 0: the document edits' width (nothing folds).
write('generic.width0.yaml', generic, yaml.stringify(generic, { lineWidth: 0 }));
console.log('written to', out);
