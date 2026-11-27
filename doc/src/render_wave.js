// Renders WaveDrom sources to SVG in the document's style.
//   node render_wave.js in.json out.svg
// (needs: npm install wavedrom)
const fs = require('fs');
const wavedrom = require('wavedrom');
const onml = require('onml');
const src = eval('(' + fs.readFileSync(process.argv[2], 'utf8') + ')');
const skin = require('wavedrom/skins/default.js');
let svg = onml.stringify(wavedrom.renderAny(0, src, skin));
const id = require('path').basename(process.argv[3], '.svg').replace(/[^a-zA-Z0-9]/g, '_');
svg = svg
  .replace(/font-family:Helvetica/g, "font-family:'Roboto Condensed',Roboto,sans-serif")
  .replace(/text\{font-size:11pt/, 'text{font-size:10pt')
  .replace(/svgcontent_0/g, 'wd_' + id)          // unique ids when several SVGs share a page
  .replace(/socket_0/g, 'sk_' + id)
  .replace(/lanes_0/g, 'ln_' + id).replace(/gmarks_0/g, 'gm_' + id)
  .replace(/wavelane_/g, 'wl_' + id + '_').replace(/wavelanes_0/g, 'wls_' + id)
  .replace(/groups_0/g, 'gr_' + id).replace(/wavearcs_0/g, 'wa_' + id).replace(/wavegaps_0/g, 'wg_' + id);
if (src.reg) {                                         // bitfields: document pastels, Roboto
  const pastel = {'#ff0000': '#F8DCE3', '#ffbf00': '#FDE5CC', '#80ff00': '#DDF0DC', '#00ffd5': '#D6EEF0',
                  '#00bfff': '#DCE6F5', '#8000ff': '#E4DFF3', '#ff00bf': '#F8DCE3'};
  svg = svg.replace(/fill-opacity:0\.1;fill:(#[0-9a-f]{6})/g, (m, c) => 'fill:' + (pastel[c] || '#EEEEEE'))
           .replace(/font-family="sans-serif"/g, "font-family=\"'Roboto Condensed', Roboto, sans-serif\"");
}
fs.writeFileSync(process.argv[3], svg);
