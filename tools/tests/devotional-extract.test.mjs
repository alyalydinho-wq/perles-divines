import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs/promises';
import { extractSections, indexButtons } from '../import-site/devotional.mjs';

test('extrait titre, introduction, translittération et traduction sans inventer l’arabe', () => {
  const html = `<body>
    <p>Naad-e-Ali</p>
    <p>En cas de difficulté sérieuse, cet appel est recommandé.</p>
    <img src="arabe.gif">
    <p>TRANSLITTERATION</p>
    <p>NAADE A'LIYYAN</p>
    <p>TRADUCTION</p>
    <p>Faites appel à Ali.</p>
  </body>`;
  const sections = extractSections(html);
  assert.equal(sections.title, 'Naad-e-Ali');
  assert.match(sections.introduction, /difficulté sérieuse/);
  assert.equal(sections.transliteration, "NAADE A'LIYYAN");
  assert.equal(sections.translation, 'Faites appel à Ali.');
  assert.equal(sections.arabic, '');
});

test('conserve l’arabe Unicode déjà présent dans la page', () => {
  const sections = extractSections('<body><p lang="ar">بِسْمِ اللَّهِ</p><p>TRADUCTION</p><p>Au nom de Dieu</p></body>');
  assert.match(sections.arabic, /بِسْمِ اللَّهِ/);
  assert.equal(sections.translation, 'Au nom de Dieu');
});

test('les titres d’index gardent les retours à la ligne comme espaces', () => {
  const buttons = indexButtons(
    '<a class="button white" href="tafsir.html">Tafsir du Qur\'an<br>en ligne</a><a class="button green" href="sommaire.html">Retour au sommaire</a>',
  );
  assert.deepEqual(buttons.map(b => b.title), ["Tafsir du Qur'an en ligne"]);
});

test('le catalogue embarqué reprend les pages importées et lit l’arabe de duas.org en natif', async () => {
  const items = JSON.parse(
    await fs.readFile('apps/mobile/assets/content/catalog.json', 'utf8'),
  );
  assert.equal(items.filter(item => item.kind === 'dua').length, 32);
  assert.equal(items.filter(item => item.kind === 'ziyarat').length, 14);
  const kumail = items.find(item => item.title === 'Doua-e-Kumayl');
  assert.ok(kumail);
  assert.match(kumail.introduction, /Kumayl/);
  assert.match(kumail.translation, /Miséricorde/);
  assert.match(kumail.arabic, /[؀-ۿ]/);
  assert.equal(kumail.pagePath, '');
  assert.equal(kumail.sourceUrl, 'https://www.perlesdivines.fr/fr/kumail.html');
  assert.deepEqual(kumail.audioIds, ['758bc928-c06f-5fc2-999a-793464bb5c91']);
});

test('Naad-e-Ali et Naad-e-Ali (Kabeer) sont deux textes, chacun avec sa traduction', async () => {
  const items = JSON.parse(
    await fs.readFile('apps/mobile/assets/content/catalog.json', 'utf8'),
  );
  const titles = items.filter(item => item.kind === 'dua').map(item => item.title);
  const short = items.find(item => item.title === 'Naad-e-Ali');
  const kabeer = items.find(item => item.title === 'Naad-e-Ali (Kabeer)');
  assert.ok(short && kabeer);
  assert.equal(titles.indexOf('Naad-e-Ali (Kabeer)'), titles.indexOf('Naad-e-Ali') + 1);
  const lines = text => text.split('\n');
  // Version courte : cinq lignes, sans la suite du Kabeer.
  assert.equal(lines(short.arabic).length, 5);
  assert.equal(lines(short.transliteration).length, 5);
  assert.doesNotMatch(short.arabic, /اَللّٰهُ اَكْبَرُ/);
  assert.match(short.translation, /Ô Ali! Ô Ali! Ô Ali!/);
  // Kabeer : une ligne de traduction et de phonétique par ligne d'arabe.
  assert.equal(lines(kabeer.arabic).length, 19);
  assert.equal(lines(kabeer.transliteration).length, 19);
  assert.equal(lines(kabeer.translation).length, 19);
  assert.match(kabeer.arabic, /اَللّٰهُمَّ صَلِّ عَلٰی مُحَمَّدٍ/);
  assert.match(kabeer.translation, /Allàh me suffit/);
});

test('la Zyaarat Imame Zamana après le Soubh a ses quatre lectures et finit sur la prière de ziyârat', async () => {
  const items = JSON.parse(
    await fs.readFile('apps/mobile/assets/content/catalog.json', 'utf8'),
  );
  const ziyarat = items.filter(item => item.kind === 'ziyarat').map(item => item.title);
  const title = 'Zyaarat Imame Zamana (as) (Après la prière du Soubh)';
  assert.equal(ziyarat.at(-2), title);
  const item = items.find(entry => entry.title === title);
  assert.match(item.introduction, /^Le Saint Prophète \(saw\) a dit :/);
  assert.match(item.arabic, /^بِسْمِ اللَّهِ/);
  assert.match(item.arabic, /إِلَى يَوْمِ الْقِيَامَةِ\./);
  assert.match(item.transliteration, /^Bi-smi-llâhi/);
  assert.match(item.gujarati, /ત્યાર બાદ ઝિયારતની બે રકાત નમાઝ પઢો\.$/);
  const rakaat = 'Accomplir ensuite deux raka‘ats de namâz-é ziyârat.';
  for (const reading of ['arabic', 'translation', 'transliteration']) {
    assert.ok(item[reading].endsWith(`\n\n${rakaat}`), reading);
  }
  assert.ok(item.gujarati.includes(rakaat));
});

test('la Zyaarat Oummoul Banine a ses quatre lectures, son encadré et la seconde ziyârat', async () => {
  const items = JSON.parse(
    await fs.readFile('apps/mobile/assets/content/catalog.json', 'utf8'),
  );
  const ziyarat = items.filter(item => item.kind === 'ziyarat').map(item => item.title);
  const title = 'Zyaarat Oummoul Banine (as)';
  assert.equal(ziyarat.at(-1), title);
  const item = items.find(entry => entry.title === title);
  assert.match(item.introduction, /^Hazrat Oummoul Banine \(as\), mère de Hazrat ‘Abbâs \(as\)/);
  assert.match(item.introduction, /Jamâdioul Âkhir de l’an 64 de l’Hégire\.$/);
  assert.match(item.arabic, /^بِسْمِ اللَّهِ/);
  assert.match(item.transliteration, /^Bi-smi-llâhi/);
  const heading = 'Autre zyàrate de Hazrat Oummoul Banine (as) (telle qu’on la trouve dans les livres)';
  for (const reading of ['arabic', 'translation', 'transliteration', 'gujarati']) {
    assert.equal(item[reading].split(heading).length, 2, reading);
  }
  assert.match(item.gujarati, /ઉમ્મુલ બનીન \(અ\.સ\.\)ની બીજી ઝિયારત/);
  assert.match(item.arabic, /اللَّهُمَّ صَلِّ عَلَى مُحَمَّدٍ وَآلِ مُحَمَّدٍ$/);
  assert.match(item.gujarati, /અય અલ્લાહ! મુહમ્મદ અને આલે મુહમ્મદ પર રહમત નાઝિલ કર\.$/);
});
