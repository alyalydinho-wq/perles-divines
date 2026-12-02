// Ajoute au catalogue (ou y remet à jour) un texte préparé à la main dans
// data/texts/*.json : arabe, traduction, phonétique et introduction en
// tableaux de lignes (une ligne vide sépare deux blocs), plus le gujarati
// relu d’un fichier écrit par tools/extract-gujarati-phrases.mjs.
//
// Le texte se place juste après source.after ; relancé, il remplace celui
// qui a le même id sans le déplacer.
//
//   node tools/add-text.mjs --in data/texts/zamana-soubh.json

import fs from 'node:fs';

const index = process.argv.indexOf('--in');
const input = index === -1 ? '' : process.argv[index + 1];
if (!input || !fs.existsSync(input)) throw new Error(`--in introuvable : ${input}`);

const { source, item: draft } = JSON.parse(fs.readFileSync(input, 'utf8'));
const lines = (value) => (Array.isArray(value) ? value.join('\n') : value ?? '').trim();

let gujarati = '';
if (source.gujarati) {
  const payload = JSON.parse(fs.readFileSync(source.gujarati, 'utf8'));
  gujarati = payload.blocks.map((block) => block.text.trim()).filter(Boolean).join('\n\n');
}

const item = {
  id: draft.id,
  kind: draft.kind,
  title: draft.title,
  arabic: lines(draft.arabic),
  translation: lines(draft.translation),
  transliteration: lines(draft.transliteration),
  introduction: lines(draft.introduction),
  references: draft.references ?? [],
  audioIds: draft.audioIds ?? [],
  sourceUrl: draft.sourceUrl ?? '',
  pagePath: draft.pagePath ?? '',
  ...(gujarati ? { gujarati } : {}),
};

const catalogPath = 'apps/mobile/assets/content/catalog.json';
const items = JSON.parse(fs.readFileSync(catalogPath, 'utf8'));
const existing = items.findIndex((candidate) => candidate.id === item.id);
if (existing >= 0) {
  items[existing] = item;
} else {
  const anchor = items.findIndex((candidate) => candidate.title === source.after);
  if (anchor < 0) throw new Error(`introuvable dans le catalogue : ${source.after}`);
  items.splice(anchor + 1, 0, item);
}
fs.writeFileSync(catalogPath, `${JSON.stringify(items, null, 2)}\n`);
console.log(`${item.title} : ${existing >= 0 ? 'mis à jour' : `ajouté après « ${source.after} »`}`);
