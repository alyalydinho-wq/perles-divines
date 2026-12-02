// Extrait la traduction gujarati d’un PDF « arabe / français / gujarati »
// où chaque phrase est imprimée ainsi : arabe (bleu), translittération
// française (rouge), traduction française (noir), translittération gujarati
// (vert), traduction gujarati (noir, police Shruti-Bold).
//
// Seule la traduction gujarati est gardée : les lignes noires en Shruti, du
// corps du texte (taille 14). Les lignes qui se suivent sans autre ligne entre
// elles forment une phrase, même coupée par un changement de page.
//
// Le texte Unicode de la police Shruti est faux (« અ&લાહ », « :ૃપા= ») : il
// ne sert qu’à repérer les lignes et reste dans raw pour contrôle. Le texte
// retenu vient de l’OCR Tesseract (guj, tessdata_best) sur le rendu 300 dpi,
// puis des corrections relues sur les images (--edits).
//
//   node tools/extract-gujarati-phrases.mjs --pdf "<chemin.pdf>" --out data/gujarati/alqamah.gu.json --edits data/gujarati/alqamah.edits.json --catalog "Doua-e-Alqamah"
//   node tools/apply-gujarati-phrases.mjs --in data/gujarati/alqamah.gu.json
//
// Avec --ocr <fichier.gu.json>, l’OCR déjà faite est reprise telle quelle et
// seules les corrections sont réappliquées.

import fs from 'node:fs';
import path from 'node:path';
import { PNG } from 'pngjs';
import * as mupdf from 'mupdf';

const DPI = 300;
const BODY_SIZE = 14;
const MARGIN_TOP = 50;
const MARGIN_BOTTOM = 775;
const LANG_PATH = 'https://github.com/tesseract-ocr/tessdata_best/raw/main';

function arg(name, fallback) {
  const index = process.argv.indexOf(name);
  if (index === -1) return fallback;
  const value = process.argv[index + 1];
  if (!value || value.startsWith('--')) {
    throw new Error(`option ${name} : valeur manquante`);
  }
  return value;
}

const pdfPath = arg('--pdf');
const outPath = arg('--out');
const editsPath = arg('--edits', '');
const catalogTitle = arg('--catalog', '');
const cropsDir = arg('--crops', `tmp/gujarati-crops/${path.basename(outPath || 'x', '.gu.json')}`);
const reuse = arg('--ocr', '');

if (!pdfPath || !fs.existsSync(pdfPath)) {
  throw new Error(`PDF introuvable : ${pdfPath || '(--pdf manquant)'}`);
}
if (!outPath) throw new Error('--out manquant');

const doc = mupdf.Document.openDocument(fs.readFileSync(pdfPath), 'application/pdf');
const scale = DPI / 72;

function isBlack(color) {
  return color.every((channel) => channel < 0.05);
}

function pageLines(page) {
  const lines = [];
  let line = null;
  // Les objets MuPDF vivent dans la mémoire WebAssembly : les libérer à la
  // main, sinon un long PDF (le Jawshan, 109 pages) la sature.
  const stext = page.toStructuredText('preserve-whitespace');
  stext.walk({
    beginLine(bbox) {
      line = { bbox, chars: [], shruti: 0, black: 0, size: 0 };
    },
    onChar(c, origin, font, size, quad, color) {
      line.chars.push(c);
      if (/Shruti/.test(font.getName())) line.shruti += 1;
      if (isBlack(color)) line.black += 1;
      line.size = Math.max(line.size, size);
    },
    endLine() {
      const text = line.chars.join('').replace(/\s+/g, ' ').trim();
      const [x0, y0, x1, y1] = line.bbox;
      if (!text || y0 < MARGIN_TOP || y0 > MARGIN_BOTTOM) return;
      lines.push({
        x0,
        y0,
        x1,
        y1,
        text,
        gujarati:
          line.shruti > 0 &&
          line.black === line.chars.length &&
          Math.abs(line.size - BODY_SIZE) < 1,
      });
    },
  });
  stext.destroy();
  lines.sort((a, b) => a.y0 - b.y0 || a.x0 - b.x0);
  return lines;
}

function cropPng(pagePng, box) {
  const pad = 8;
  const left = Math.max(0, Math.floor(box.x0 * scale) - pad);
  const top = Math.max(0, Math.floor(box.y0 * scale) - pad);
  const right = Math.min(pagePng.width, Math.ceil(box.x1 * scale) + pad);
  const bottom = Math.min(pagePng.height, Math.ceil(box.y1 * scale) + pad);
  const width = Math.max(1, right - left);
  const height = Math.max(1, bottom - top);
  const cropped = new PNG({ width, height });
  PNG.bitblt(pagePng, cropped, left, top, width, height, 0, 0);
  const margin = 24;
  const framed = new PNG({ width: width + margin * 2, height: height + margin * 2 });
  framed.data.fill(255);
  PNG.bitblt(cropped, framed, 0, 0, width, height, margin, margin);
  return PNG.sync.write(framed);
}

function tidy(value) {
  return value
    .normalize('NFC')
    .replace(/\r/g, '')
    .split('\n')
    .map((line) => line.replace(/[ \t]+/g, ' ').trim())
    .filter((line) => line.length > 0)
    .join(' ')
    .replace(/[ \t]+/g, ' ')
    .trim();
}

// Phrases : suites de lignes gujarati noires sans autre ligne entre elles.
const phrases = [];
let current = null;
fs.mkdirSync(cropsDir, { recursive: true });
for (let pageNo = 1; pageNo <= doc.countPages(); pageNo += 1) {
  const page = doc.loadPage(pageNo - 1);
  const lines = pageLines(page);
  let pagePng = null;
  for (const line of lines) {
    if (!line.gujarati) {
      current = null;
      continue;
    }
    if (!current) {
      current = { segments: [] };
      phrases.push(current);
    }
    let segment = current.segments.at(-1);
    if (!segment || segment.pdf_page !== pageNo) {
      segment = { pdf_page: pageNo, x0: line.x0, y0: line.y0, x1: line.x1, y1: line.y1, raw: [] };
      current.segments.push(segment);
    }
    segment.x0 = Math.min(segment.x0, line.x0);
    segment.y0 = Math.min(segment.y0, line.y0);
    segment.x1 = Math.max(segment.x1, line.x1);
    segment.y1 = Math.max(segment.y1, line.y1);
    segment.raw.push(line.text);
  }
  for (const phrase of phrases) {
    for (const segment of phrase.segments) {
      if (segment.pdf_page !== pageNo || segment.file) continue;
      if (!pagePng) {
        const pixmap = page.toPixmap(
          mupdf.Matrix.scale(scale, scale),
          mupdf.ColorSpace.DeviceRGB,
          false,
        );
        const png = pixmap.asPNG();
        pixmap.destroy();
        pagePng = PNG.sync.read(Buffer.from(png));
      }
      segment.file = path.join(
        cropsDir,
        `p${pageNo}-${String(Math.round(segment.y0)).padStart(3, '0')}.png`,
      );
      fs.writeFileSync(segment.file, cropPng(pagePng, segment));
    }
  }
  page.destroy();
}

let previous = null;
if (reuse) {
  previous = JSON.parse(fs.readFileSync(reuse, 'utf8'));
  if (previous.blocks.length !== phrases.length) {
    throw new Error(`--ocr : ${previous.blocks.length} blocs, ${phrases.length} phrases dans le PDF`);
  }
}

let worker = null;
if (!previous) {
  const { createWorker, PSM } = await import('tesseract.js');
  fs.mkdirSync('tmp/tessdata', { recursive: true });
  worker = await createWorker('guj', 1, {
    langPath: LANG_PATH,
    cachePath: path.resolve('tmp/tessdata'),
    gzip: false,
  });
  await worker.setParameters({
    tessedit_pageseg_mode: PSM.SINGLE_BLOCK,
    preserve_interword_spaces: '1',
    user_defined_dpi: String(DPI),
  });
}

const blocks = [];
for (let index = 0; index < phrases.length; index += 1) {
  const phrase = phrases[index];
  let ocr;
  if (previous) {
    ocr = previous.blocks[index].ocr;
  } else {
    const parts = [];
    for (const segment of phrase.segments) {
      const result = await worker.recognize(segment.file);
      parts.push(tidy(result.data.text || ''));
    }
    ocr = parts.join(' ');
  }
  blocks.push({
    phrase: index + 1,
    pdf_pages: [...new Set(phrase.segments.map((segment) => segment.pdf_page))],
    role: 'body',
    text: ocr,
    ocr,
    raw: phrase.segments.flatMap((segment) => segment.raw).join(' '),
    crops: phrase.segments.map((segment) => segment.file.replaceAll('\\', '/')),
  });
  console.error(`  ${index + 1} p${blocks.at(-1).pdf_pages.join('-')} ${ocr.slice(0, 70)}`);
}
if (worker) await worker.terminate();

if (editsPath && fs.existsSync(editsPath)) {
  const edits = JSON.parse(fs.readFileSync(editsPath, 'utf8'));
  for (const edit of edits) {
    const targets = edit.phrase ? [blocks[edit.phrase - 1]] : blocks;
    let hits = 0;
    for (const block of targets) {
      if (block.text.includes(edit.from)) {
        block.text = block.text.replaceAll(edit.from, edit.to);
        hits += 1;
      }
    }
    if (hits === 0) console.error(`correction sans effet : ${edit.from}`);
  }
}

const payload = {
  source: {
    file: path.basename(pdfPath),
    catalogTitle,
    pdf_pages: [1, doc.countPages()],
    layout:
      'Par phrase : arabe, translittération et traduction françaises, translittération gujarati (vert), traduction gujarati (noir).',
  },
  method:
    'Lignes noires en police Shruti, taille 14, repérées dans la structure du PDF ; rendu MuPDF 300 dpi ; OCR Tesseract LSTM -l guj avec tessdata_best. raw est l’extraction Unicode fautive, ocr la sortie Tesseract, text le texte relu sur les images.',
  blocks,
};
fs.mkdirSync(path.dirname(outPath), { recursive: true });
fs.writeFileSync(outPath, `${JSON.stringify(payload, null, 2)}\n`);
console.error(`écrit ${outPath} (${blocks.length} phrases)`);
