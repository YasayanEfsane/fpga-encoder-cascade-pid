'use strict';
// Builds the project report as Word files, in Turkish and in English, from the
// content in report_tr.js and report_en.js:
//
//   node build_report.js        (normally through build_report.ps1)
//
// Figures come from figures/tr and figures/en (make_figures.ps1), screenshots
// from screenshots/. A screenshot that is not there yet becomes a labelled
// placeholder box naming the file to save; rebuild once it exists.
//
// Content markup, in any text: **bold**, *italic*, `code`, [[fill-in]]
// (highlighted), {fig:id} / {tab:id} / {lst:id} (the figure / table / listing
// number), {eq:id} ("(n)"). Equations use a small TeX-like syntax: x_{sub},
// x^{sup}, \frac{a}{b}.
//
// A listing, { lst: { id, cap, file, lines: [[from, to], ...] } }, quotes those
// line ranges of a source file (path from the repository root) as a numbered
// code block, so the report always shows the code as it is in the file. Each
// range loses its common indentation; "..." separates the ranges, and the
// caption ends with the file name and the line numbers.
//
// { h3: '...', pageBreak: true } starts the heading on a new page.
//
// { paste: 'text', height } is an empty dashed box, the width of the text, with that
// text in it: select the text in Word and paste a picture. The table has a
// fixed layout, so Word scales a pasted picture down to the box's width.
const fs = require('fs');
const path = require('path');
const d = require('docx');

const {
  AlignmentType, BorderStyle, Document, Footer, Header, HeadingLevel, HeightRule, ImageRun, LevelFormat,
  MathFraction, MathRun, MathSubScript, MathSubSuperScript, MathSuperScript, Packer, PageNumber,
  Paragraph, ShadingType, Table, TableCell, TableLayoutType, TableOfContents, TableRow, TextRun,
  VerticalAlign, WidthType,
} = d;
const OMath = d.Math;

const HERE = __dirname;
const PAGE_W = 11906, PAGE_H = 16838, MARGIN = 1417;   // A4, 2.5 cm margins
const TEXT_W = PAGE_W - 2 * MARGIN;                      // 9072 DXA = 16 cm
const PX_PER_DXA = 96 / 1440;                            // ImageRun sizes are in 96-dpi pixels
const MAX_IMG_H = 800;                                   // px, leaves room for the caption
const FONT = 'Calibri', CODE_FONT = 'Consolas';
const ACCENT = '1F3864', INK2 = '595959', RULE = 'BFBFBF', HEAD_FILL = 'E7ECF3', CODE_FILL = 'F3F4F6';
const BODY = 22;                                         // half-points: 11 pt

// ------------------------------------------------------------------ text runs
const UNITS = 'MHz|kHz|Hz|ms|µs|ns|s|V|W|mW|LSB|bit|bits|°C|Ω|mH|saat|sayım|dev|clocks?|counts?|rev|samples?|örnek';
const NBSP_UNIT = new RegExp(`(\\d) (?=(?:${UNITS})(?![\\p{L}]))`, 'gu');

function makeRuns(text, refs, base = {}) {
  // no line break inside "10 000" or between a number and its unit
  const s = refs(text).replace(/(\d) (?=\d{3}(?!\d))/g, '$1 ').replace(NBSP_UNIT, '$1 ');
  const out = [];
  const re = /(\*\*[^*]+\*\*|\*[^*\s][^*]*\*|`[^`]+`|\[\[[^\]]+\]\])/g;
  let last = 0, m;
  while ((m = re.exec(s))) {
    if (m.index > last) out.push(new TextRun({ text: s.slice(last, m.index), ...base }));
    const t = m[0];
    if (t.startsWith('**')) out.push(new TextRun({ text: t.slice(2, -2), ...base, bold: true }));
    else if (t.startsWith('`')) {
      out.push(new TextRun({ text: t.slice(1, -1), ...base, font: CODE_FONT, size: (base.size || BODY) - 2 }));
    } else if (t.startsWith('[[')) out.push(new TextRun({ text: t.slice(2, -2), ...base, highlight: 'yellow' }));
    else out.push(new TextRun({ text: t.slice(1, -1), ...base, italics: true }));
    last = re.lastIndex;
  }
  if (last < s.length) out.push(new TextRun({ text: s.slice(last), ...base }));
  return out;
}

// --------------------------------------------------------------------- math
function mathChildren(s) {
  const out = [];
  let i = 0, buf = '';
  const flush = () => { if (buf) { out.push(new MathRun(buf)); buf = ''; } };
  const group = () => {                       // s[i] is '{': returns its parsed content
    if (s[i] !== '{') throw new Error(`math: expected { at ${i} in ${s}`);
    let depth = 0;
    const start = i + 1;
    for (; i < s.length; i++) {
      if (s[i] === '{') depth++;
      else if (s[i] === '}' && --depth === 0) break;
    }
    const inner = s.slice(start, i);
    i++;
    return mathChildren(inner);
  };
  while (i < s.length) {
    if (s.startsWith('\\frac', i)) {
      flush();
      i += 5;
      const numerator = group();
      const denominator = group();
      out.push(new MathFraction({ numerator, denominator }));
      continue;
    }
    const c = s[i];
    if ((c === '_' || c === '^') && s[i + 1] === '{') {
      const m = buf.match(/[\p{L}\p{N}]+$/u);
      const baseText = m ? m[0] : buf.slice(-1);
      buf = buf.slice(0, buf.length - baseText.length);
      flush();
      i++;
      const first = group();
      const children = [new MathRun(baseText)];
      if (c === '_' && s[i] === '^' && s[i + 1] === '{') {
        i++;
        out.push(new MathSubSuperScript({ children, subScript: first, superScript: group() }));
      } else if (c === '_') out.push(new MathSubScript({ children, subScript: first }));
      else out.push(new MathSuperScript({ children, superScript: first }));
      continue;
    }
    buf += c;
    i++;
  }
  flush();
  return out;
}

// -------------------------------------------------------------------- images
function pngSize(buf) {
  if (buf.readUInt32BE(12) !== 0x49484452) throw new Error('not a PNG');
  return { w: buf.readUInt32BE(16), h: buf.readUInt32BE(20) };
}

// ------------------------------------------------------------------- builder
function build(spec) {
  const L = spec.labels;

  // Number figures, tables, listings and equations in order of appearance.
  const num = { fig: {}, tab: {}, lst: {}, eq: {} };
  const count = { fig: 0, tab: 0, lst: 0, eq: 0 };
  for (const b of spec.body) {
    const kind = b.fig || b.shot ? 'fig' : b.tbl ? 'tab' : b.lst ? 'lst' : b.eq ? 'eq' : null;
    if (!kind) continue;
    const o = b.fig || b.shot || b.tbl || b.lst || b.eq;
    o._n = ++count[kind];
    if (o.id) {
      if (num[kind][o.id]) throw new Error(`duplicate id ${kind}:${o.id}`);
      num[kind][o.id] = o._n;
    }
  }
  const refs = (s) => s.replace(/\{(fig|tab|lst|eq):([\w-]+)\}/g, (m, k, id) => {
    const n = num[k][id];
    if (n === undefined) throw new Error(`${spec.lang}: unknown reference ${m}`);
    return k === 'eq' ? `(${n})` : String(n);
  });
  const R = (text, base) => makeRuns(text, refs, base);

  let listInstance = 0;
  const missing = [];

  const para = (text, opt = {}) => new Paragraph({
    alignment: opt.align === 'left' ? AlignmentType.LEFT : AlignmentType.JUSTIFIED,
    spacing: { after: 120, line: 276 },
    keepNext: !!opt.keepNext,
    children: R(text),
  });

  const caption = (label, text, keepNext) => new Paragraph({
    alignment: AlignmentType.CENTER,
    keepNext,
    spacing: { before: 60, after: 240 },
    children: [new TextRun({ text: label, bold: true, size: 19, color: ACCENT }), ...R(text, { size: 19 })],
  });

  function imageBlock(o) {
    const file = path.join(HERE, o.src);
    if (!fs.existsSync(file)) {
      if (!o.placeholder) throw new Error(`missing figure ${o.src}`);
      missing.push(o.src);
      return placeholder(o);
    }
    const buf = fs.readFileSync(file);
    const { w, h } = pngSize(buf);
    let wpx = Math.round((o.w || 1) * TEXT_W * PX_PER_DXA);
    let hpx = Math.round(wpx * h / w);
    if (hpx > MAX_IMG_H) { wpx = Math.round(wpx * MAX_IMG_H / hpx); hpx = MAX_IMG_H; }
    return [
      new Paragraph({
        alignment: AlignmentType.CENTER,
        keepNext: true,
        spacing: { before: 120, after: 40 },
        children: [new ImageRun({
          type: 'png', data: buf, transformation: { width: wpx, height: hpx },
          altText: { title: `${L.fig} ${o._n}`, description: refs(o.cap).replace(/[*`]/g, ''), name: path.basename(o.src) },
        })],
      }),
      caption(`${L.fig} ${o._n}. `, o.cap, false),
    ];
  }

  function placeholder(o) {
    const dash = { style: BorderStyle.DASHED, size: 8, color: '8EA9C8' };
    const box = new Table({
      width: { size: TEXT_W, type: WidthType.DXA },
      columnWidths: [TEXT_W],
      rows: [new TableRow({
        cantSplit: true,
        children: [new TableCell({
          width: { size: TEXT_W, type: WidthType.DXA },
          borders: { top: dash, bottom: dash, left: dash, right: dash },
          shading: { fill: 'F5F8FC', type: ShadingType.CLEAR, color: 'auto' },
          margins: { top: 200, bottom: 200, left: 300, right: 300 },
          children: [
            new Paragraph({ alignment: AlignmentType.CENTER, spacing: { before: 900, after: 120 }, keepNext: true,
              children: [new TextRun({ text: L.placeholderTitle, bold: true, color: ACCENT, size: 24 })] }),
            new Paragraph({ alignment: AlignmentType.CENTER, spacing: { after: 120 }, keepNext: true,
              children: R(o.placeholder, { size: 20, color: INK2 }) }),
            new Paragraph({ alignment: AlignmentType.CENTER, spacing: { after: 900 }, keepNext: true,
              children: [new TextRun({ text: `${L.placeholderFile} `, size: 19, color: INK2 }),
                new TextRun({ text: `docs/report/${o.src}`, font: CODE_FONT, size: 18, color: INK2 })] }),
          ],
        })],
      })],
    });
    return [box, caption(`${L.fig} ${o._n}. `, o.cap, false)];
  }

  // An empty box to paste a picture into (see the header comment).
  function pasteBox(text, height = 2200) {
    const dash = { style: BorderStyle.DASHED, size: 8, color: '8EA9C8' };
    return [
      new Table({
        width: { size: TEXT_W, type: WidthType.DXA },
        columnWidths: [TEXT_W],
        layout: TableLayoutType.FIXED,
        rows: [new TableRow({
          height: { value: height, rule: HeightRule.ATLEAST },
          children: [new TableCell({
            width: { size: TEXT_W, type: WidthType.DXA },
            borders: { top: dash, bottom: dash, left: dash, right: dash },
            shading: { fill: 'F5F8FC', type: ShadingType.CLEAR, color: 'auto' },
            margins: { top: 80, bottom: 80, left: 80, right: 80 },
            verticalAlign: VerticalAlign.CENTER,
            children: [new Paragraph({ alignment: AlignmentType.CENTER,
              children: [new TextRun({ text, size: 19, color: INK2, italics: true })] })],
          })],
        })],
      }),
      new Paragraph({ spacing: { after: 120 }, children: [] }),
    ];
  }

  function table(t) {
    const sum = t.cols.reduce((a, b) => a + b, 0);
    const widths = t.cols.map((w) => Math.floor(w / sum * TEXT_W));
    widths[widths.length - 1] += TEXT_W - widths.reduce((a, b) => a + b, 0);
    const align = (c) => ({ l: AlignmentType.LEFT, r: AlignmentType.RIGHT, c: AlignmentType.CENTER })[(t.align || '')[c] || 'l'];
    const line = { style: BorderStyle.SINGLE, size: 4, color: RULE };
    const borders = { top: line, bottom: line, left: line, right: line };
    const size = t.small ? 17 : 19;
    // keepNext on every row but the last keeps the table on one page, with its caption
    const cell = (text, c, head, keepNext) => new TableCell({
      width: { size: widths[c], type: WidthType.DXA },
      borders,
      shading: head ? { fill: HEAD_FILL, type: ShadingType.CLEAR, color: 'auto' } : undefined,
      margins: { top: 45, bottom: 45, left: 90, right: 90 },
      verticalAlign: VerticalAlign.CENTER,
      children: String(text).split('\n').map((ln) => new Paragraph({
        alignment: head ? AlignmentType.LEFT : align(c),
        spacing: { after: 0, line: 240 },
        keepNext,
        children: R(ln, head ? { size, bold: true } : { size }),
      })),
    });
    const last = t.rows.length - 1;
    const rows = [
      new TableRow({ tableHeader: true, cantSplit: true, children: t.head.map((h, c) => cell(h, c, true, true)) }),
      // the last row keeps with the note below it, so a note never starts a page alone
      ...t.rows.map((r, k) => new TableRow({ cantSplit: true, children: r.map((x, c) => cell(x, c, false, k < last || !!t.note)) })),
    ];
    const out = [
      caption(`${L.tab} ${t._n}. `, t.cap, true),
      new Table({ width: { size: TEXT_W, type: WidthType.DXA }, columnWidths: widths, rows }),
    ];
    out.push(new Paragraph({
      spacing: { before: 80, after: 200 },
      children: t.note ? R(t.note, { size: 18, color: INK2 }) : [],
    }));
    return out;
  }

  // Consecutive equations share one borderless table: the equation alone in the
  // middle cell (so Word sets it in display style), its number on the right.
  function equations(list) {
    const none = { style: BorderStyle.NONE, size: 0, color: 'FFFFFF' };
    const borders = { top: none, bottom: none, left: none, right: none };
    const side = 900;
    const widths = [side, TEXT_W - 2 * side, side];
    const cell = (w, paragraph) => new TableCell({
      width: { size: w, type: WidthType.DXA }, borders, verticalAlign: VerticalAlign.CENTER,
      margins: { top: 30, bottom: 30, left: 0, right: 0 }, children: [paragraph],
    });
    const rows = list.map((o, k) => {
      const keepNext = k < list.length - 1;
      return new TableRow({
        cantSplit: true,
        children: [
          cell(widths[0], new Paragraph({ keepNext, children: [] })),
          cell(widths[1], new Paragraph({ alignment: AlignmentType.CENTER, keepNext,
            children: [new OMath({ children: mathChildren(o.m) })] })),
          cell(widths[2], new Paragraph({ alignment: AlignmentType.RIGHT, keepNext,
            children: [new TextRun(`(${o._n})`)] })),
        ],
      });
    });
    return [
      new Table({ width: { size: TEXT_W, type: WidthType.DXA }, columnWidths: widths, rows,
        borders: { top: none, bottom: none, left: none, right: none, insideHorizontal: none, insideVertical: none } }),
      new Paragraph({ spacing: { after: 60 }, children: [] }),
    ];
  }

  // A code block: one shaded cell, one paragraph per line. keep: never split
  // it across pages (listings, which are short).
  function code(lines, keep = false) {
    const line = { style: BorderStyle.SINGLE, size: 4, color: 'D9DCE1' };
    return [
      new Table({
        width: { size: TEXT_W, type: WidthType.DXA },
        columnWidths: [TEXT_W],
        rows: [new TableRow({ cantSplit: keep, children: [new TableCell({
          width: { size: TEXT_W, type: WidthType.DXA },
          borders: { top: line, bottom: line, left: line, right: line },
          shading: { fill: CODE_FILL, type: ShadingType.CLEAR, color: 'auto' },
          margins: { top: 100, bottom: 100, left: 160, right: 160 },
          children: lines.map((ln, k) => new Paragraph({
            spacing: { after: 0, line: 240 },
            keepNext: k < lines.length - 1,
            children: [new TextRun({ text: ln || ' ', font: CODE_FONT, size: 17 })],
          })),
        })] })],
      }),
      new Paragraph({ spacing: { after: 120 }, children: [] }),
    ];
  }

  // A numbered listing quoted from a source file (see the header comment).
  const MAX_CODE_CHARS = 92;   // what fits on one line of the code block
  function listing(o) {
    const src = fs.readFileSync(path.join(HERE, '..', '..', o.file), 'utf8').split(/\r?\n/);
    const out = [];
    o.lines.forEach(([from, to], k) => {
      if (!(from >= 1 && to >= from && to <= src.length)) {
        throw new Error(`${spec.lang}: listing ${o.id}: lines ${from}-${to} not in ${o.file}`);
      }
      const part = src.slice(from - 1, to);
      const indent = Math.min(...part.filter((s) => s.trim()).map((s) => s.match(/^ */)[0].length));
      if (k > 0) out.push('...');
      out.push(...part.map((s) => s.slice(indent).trimEnd()));
    });
    for (const s of out) {
      if (s.length > MAX_CODE_CHARS) console.warn(`${spec.lang}: listing ${o.id}: line longer than ${MAX_CODE_CHARS} characters: ${s}`);
    }
    const where = o.lines.map(([a, b]) => (a === b ? `${a}` : `${a}–${b}`)).join(', ');
    const cap = `${o.cap} \`${o.file}\`, ${L.lines} ${where}.`;
    return [caption(`${L.lst} ${o._n}. `, cap, true), ...code(out, true)];
  }

  function list(items, ordered) {
    const instance = ++listInstance;
    return items.map((it) => new Paragraph({
      numbering: { reference: ordered ? 'num' : 'bul', level: 0, instance },
      alignment: AlignmentType.LEFT,
      spacing: { after: 60, line: 264 },
      children: R(it),
    }));
  }

  // ---- body
  const body = [];
  for (let k = 0; k < spec.body.length; k++) {
    const b = spec.body[k];
    if (b.eq) {
      const group = [b.eq];
      while (spec.body[k + 1] && spec.body[k + 1].eq) group.push(spec.body[++k].eq);
      body.push(...equations(group));
    } else if (b.h1) {
      body.push(new Paragraph({ heading: HeadingLevel.HEADING_1, pageBreakBefore: !b.noBreak, children: R(b.h1) }));
    } else if (b.h2) body.push(new Paragraph({ heading: HeadingLevel.HEADING_2, children: R(b.h2) }));
    else if (b.h3) body.push(new Paragraph({ heading: HeadingLevel.HEADING_3, pageBreakBefore: !!b.pageBreak, children: R(b.h3) }));
    else if (b.p) body.push(para(b.p, b));
    else if (b.ul) body.push(...list(b.ul, false));
    else if (b.ol) body.push(...list(b.ol, true));
    else if (b.fig) body.push(...imageBlock(b.fig));
    else if (b.shot) body.push(...imageBlock(b.shot));
    else if (b.tbl) body.push(...table(b.tbl));
    else if (b.code) body.push(...code(b.code));
    else if (b.lst) body.push(...listing(b.lst));
    else if (b.paste) body.push(...pasteBox(b.paste, b.height));
    else if (b.refs) {
      body.push(...b.refs.map((r) => new Paragraph({
        alignment: AlignmentType.LEFT,
        indent: { left: 567, hanging: 567 },
        spacing: { after: 90, line: 264 },
        children: R(r),
      })));
    }
    else if (b.toc) {
      body.push(new Paragraph({ pageBreakBefore: true, spacing: { after: 240 },
        children: [new TextRun({ text: L.toc, bold: true, size: 32, color: ACCENT })] }));
      body.push(new TableOfContents(L.toc, { hyperlink: true, headingStyleRange: '1-2' }));
    } else if (b.unnumbered) {
      // a heading-looking title that stays out of the table of contents
      body.push(new Paragraph({ pageBreakBefore: !!b.pageBreak, spacing: { before: 120, after: 200 },
        children: [new TextRun({ text: b.unnumbered, bold: true, size: 32, color: ACCENT })] }));
    } else throw new Error(`${spec.lang}: unknown block ${JSON.stringify(b).slice(0, 80)}`);
  }

  // ---- cover page
  const c = spec.cover;
  const center = (children, before, after) => new Paragraph({ alignment: AlignmentType.CENTER, spacing: { before, after }, children });
  const cover = [
    ...c.top.map((t, k) => center(R(t, { size: 26, bold: k === 0 }), k === 0 ? 600 : 0, 60)),
    center([], 0, 1800),
    center(R(c.title, { size: 40, bold: true, color: ACCENT }), 0, 240),
    center(R(c.subtitle, { size: 26, color: INK2 }), 0, 600),
    center(R(c.kind, { size: 26, bold: true }), 0, 80),
    center(R(c.course, { size: 24 }), 0, 2200),
    ...c.people.map((t) => center(R(t, { size: 24 }), 0, 80)),
    center(R(c.date, { size: 24 }), 400, 0),
  ];

  const headerPara = new Paragraph({
    alignment: AlignmentType.RIGHT,
    border: { bottom: { style: BorderStyle.SINGLE, size: 4, color: RULE, space: 4 } },
    children: [new TextRun({ text: spec.meta.short, size: 17, color: INK2 })],
  });
  const footerPara = new Paragraph({
    alignment: AlignmentType.CENTER,
    children: [new TextRun({ children: [PageNumber.CURRENT], size: 18, color: INK2 })],
  });
  const page = { size: { width: PAGE_W, height: PAGE_H }, margin: { top: MARGIN, bottom: MARGIN, left: MARGIN, right: MARGIN, header: 708, footer: 708 } };

  const hstyle = (size, color, before, after) => ({
    run: { font: FONT, size, bold: true, color },
    paragraph: { spacing: { before, after }, keepNext: true, keepLines: true },
  });

  const doc = new Document({
    creator: spec.meta.author,
    title: spec.meta.title,
    description: spec.meta.description,
    styles: {
      default: {
        document: { run: { font: FONT, size: BODY, language: { value: spec.meta.langTag } } },
        heading1: hstyle(32, ACCENT, 0, 240),
        heading2: hstyle(26, ACCENT, 320, 120),
        heading3: hstyle(23, '262626', 240, 100),
      },
    },
    numbering: {
      config: [
        { reference: 'bul', levels: [{ level: 0, format: LevelFormat.BULLET, text: '•', alignment: AlignmentType.LEFT,
          style: { paragraph: { indent: { left: 567, hanging: 284 } } } }] },
        { reference: 'num', levels: [{ level: 0, format: LevelFormat.DECIMAL, text: '%1.', alignment: AlignmentType.LEFT,
          style: { paragraph: { indent: { left: 567, hanging: 340 } } } }] },
      ],
    },
    sections: [
      { properties: { page }, children: cover },
      {
        properties: { page: { ...page, pageNumbers: { start: 1 } } },
        headers: { default: new Header({ children: [headerPara] }) },
        footers: { default: new Footer({ children: [footerPara] }) },
        children: body,
      },
    ],
  });
  return { doc, missing, count };
}

async function main() {
  // optional: tr, en or ai. The AI usage document (report_ai.js) is built only
  // when named, because its user pastes screenshots into the .docx.
  const only = process.argv[2];
  for (const name of only ? [`report_${only}.js`] : ['report_tr.js', 'report_en.js']) {
    const spec = require(path.join(HERE, name));
    const { doc, missing, count } = build(spec);
    const out = path.join(HERE, spec.meta.file);
    fs.writeFileSync(out, await Packer.toBuffer(doc));
    console.log(`${spec.meta.file}: ${count.fig} figures, ${count.tab} tables, ${count.lst} listings, ${count.eq} equations`);
    for (const m of missing) console.log(`  placeholder for ${m} (screenshot not taken yet)`);
  }
}

main().catch((e) => { console.error(e.stack || e); process.exit(1); });
