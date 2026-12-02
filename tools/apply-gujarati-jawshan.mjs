// Recopie dans le catalogue le gujarati relu du Doua-e-Jawshan-e-Kabir
// (data/gujarati/jawshan.gu.json, écrit par tools/extract-gujarati-phrases.mjs).
//
// Le PDF donne, en noir : la basmala, « દરેક ફસ્લ પછી આ પઢવું : » et le
// refrain ; puis, pour chaque section, son but (sous « Section N ») et son
// texte ; enfin « અંતમાં આ પઢવું : » et le refrain. Le catalogue garde une
// section par paragraphe, le but sur la première ligne et le texte sur la
// seconde : c’est ce que lit parseJawshanGujarati dans l’application.
//
//   node tools/apply-gujarati-jawshan.mjs

import fs from 'node:fs';
import {JAWSHAN_ID, parseJawshanGujarati} from './jawshan-parts.mjs';

const OPENING = 3;
const CLOSING = 2;
const SECTIONS = 100;

const payload = JSON.parse(fs.readFileSync('data/gujarati/jawshan.gu.json', 'utf8'));
const texts = payload.blocks.map((block) => block.text.replace(/\s+/g, ' ').trim());
if (texts.length !== OPENING + SECTIONS * 2 + CLOSING) {
  throw new Error(`${texts.length} phrases, ${OPENING + SECTIONS * 2 + CLOSING} attendues`);
}
if (texts.some((text) => !text)) throw new Error('phrase vide');

const sections = [];
for (let i = 0; i < SECTIONS; i++) {
  const title = texts[OPENING + i * 2];
  const body = texts[OPENING + i * 2 + 1];
  // Le but est court (« … માટે પઢે »), le texte en est une longue suite d’appels.
  if (title.length > 60 || body.length < 80) {
    throw new Error(`section ${i + 1} : but ou texte mal placé`);
  }
  sections.push(`${title}\n${body}`);
}
const gujarati = [
  ...texts.slice(0, OPENING),
  ...sections,
  ...texts.slice(OPENING + SECTIONS * 2),
].join('\n\n');

const parsed = parseJawshanGujarati(gujarati);
if (!parsed || parsed.opening.length !== OPENING || parsed.closing.length !== CLOSING) {
  throw new Error('le découpage relu ne retrouve pas ouverture, 100 sections et clôture');
}

const catalogPath = 'apps/mobile/assets/content/catalog.json';
const items = JSON.parse(fs.readFileSync(catalogPath, 'utf8'));
const item = items.find((candidate) => candidate.id === JAWSHAN_ID);
if (!item) throw new Error('Doua-e-Jawshan-e-Kabir absent du catalogue');
item.gujarati = gujarati;
fs.writeFileSync(catalogPath, `${JSON.stringify(items, null, 2)}\n`);
console.log(`${item.title} : ${SECTIONS} sections, ${gujarati.length} caractères`);
