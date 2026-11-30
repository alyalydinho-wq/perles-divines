// Recopie dans le catalogue le gujarati relu d’un fichier écrit par
// tools/extract-gujarati-phrases.mjs : une phrase du PDF par paragraphe,
// séparés par une ligne vide. L’arabe, le français et la translittération ne
// sont pas touchés.
//
//   node tools/apply-gujarati-phrases.mjs --in data/gujarati/alqamah.gu.json

import fs from 'node:fs';

const index = process.argv.indexOf('--in');
const input = index === -1 ? '' : process.argv[index + 1];
if (!input || !fs.existsSync(input)) throw new Error(`--in introuvable : ${input}`);

const payload = JSON.parse(fs.readFileSync(input, 'utf8'));
const title = payload.source.catalogTitle;
const catalogPath = 'apps/mobile/assets/content/catalog.json';
const items = JSON.parse(fs.readFileSync(catalogPath, 'utf8'));
const item = items.find((candidate) => candidate.title === title);
if (!item) throw new Error(`introuvable dans le catalogue : ${title}`);

const paragraphs = payload.blocks.map((block) => block.text.trim()).filter(Boolean);
item.gujarati = paragraphs.join('\n\n');
fs.writeFileSync(catalogPath, `${JSON.stringify(items, null, 2)}\n`);
console.log(`${title} : ${paragraphs.length} paragraphes, ${item.gujarati.length} caractères`);
