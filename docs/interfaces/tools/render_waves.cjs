/* Render checked-in WaveJSON to standalone SVG (no browser/network needed). */
const fs = require('fs');
const path = require('path');
const WaveDrom = require('wavedrom');
const onml = require('onml');
const dir = path.resolve(__dirname, '../waves');
let count = 0;
for (const file of fs.readdirSync(dir).filter(x => x.endsWith('.json')).sort()) {
  const source = JSON.parse(fs.readFileSync(path.join(dir, file), 'utf8'));
  const tree = WaveDrom.renderAny(0, source, WaveDrom.waveSkin);
  let svg = onml.stringify(tree);
  // WaveDrom otherwise renders transparent, which obscures dark lines in dark UIs.
  svg = svg.replace(/(<svg[^>]*>)/, '$1<rect width="100%" height="100%" fill="#ffffff"/>');
  fs.writeFileSync(path.join(dir, file.replace(/\.json$/, '.svg')), svg + '\n');
  count++;
}
console.log(`Rendered ${count} standalone SVG timing diagrams`);
