const path = require('path'), fs = require('fs');
// Random documents rendered by the TypeScript API's yaml (the fork
// al-the-bear/tom_yaml) at the widths 0, 80 and 120. Usage: node generate_random.js <tom_aiom_ts_api folder> <out json> <documents>
const [api, out, count] = process.argv.slice(2);
const yaml = require(path.join(api, 'node_modules/yaml'));
let seed = 12345;
const rnd = () => (seed = (seed * 1103515245 + 12345) % 2147483648) / 2147483648;
const pick = (a) => a[Math.floor(rnd() * a.length)];
const atoms = ['a', 'word', 'longerword', 'x'.repeat(30), ' ', ' ', ' ', '  ', '   ', '\t', '\n', '\n\n', '\n  ', ': ', '#', ' #', '"', "'", '-', '- ', '`', '{', '}', '[', ']', ',', '\\', 'é', '日本', '\u0007', '%', '---', '...', '? ', '|', '>', '*', '&', '!', '@', ' \n', '\n ', '0', '12', 'true', 'null', '~'];
const str = () => {
  const n = Math.floor(rnd() * (rnd() < 0.3 ? 200 : 40));
  let s = '';
  for (let i = 0; i < n; i++) s += rnd() < 0.55 ? pick(['a', 'bb', 'ccc', 'dddd', 'eeeee', ' ', ' ']) : pick(atoms);
  return s;
};
const val = (d) => {
  const r = rnd();
  if (d > 3 || r < 0.55) return str();
  if (r < 0.75) return Array.from({ length: 1 + Math.floor(rnd() * 4) }, () => val(d + 1));
  const o = {};
  for (let i = 0; i < 1 + Math.floor(rnd() * 4); i++) o['k' + i + (rnd() < 0.2 ? '-long-key-name-here' : '')] = val(d + 1);
  return o;
};
const cases = [];
for (let i = 0; i < Number(count); i++) {
  const doc = { root: val(0), other: val(1), list: [val(1), val(2)] };
  for (const w of [0, 80, 120]) cases.push({ w, doc, text: yaml.stringify(doc, { lineWidth: w }) });
}
fs.writeFileSync(out, JSON.stringify(cases));
console.log(cases.length, 'cases');
