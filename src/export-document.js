import { DOMSerializer } from '@milkdown/kit/prose/model';
import { exportReferenceLinks } from './references.js';
import { documentHeadings, tocMarker } from './extensions.js';
import { headingTargets } from './document-links.js';
import { exportMetadata } from './front-matter.js';
import { isMathBlock } from './fenced-code.js';
import { equationCounter, renderFormula } from './diagram-preview.js';

export async function createExport(view, name, readImage, format) {
  const { doc, schema } = view.state;
  const metadata = exportMetadata(doc);
  const serializers = DOMSerializer.nodesFromSchema(schema);
  const headings = headingTargets(documentHeadings(doc));
  const paragraph = serializers.paragraph;
  serializers.paragraph = node => {
    if (!tocMarker(node)) return paragraph(node);
    const nav = document.createElement('nav');
    nav.setAttribute('aria-label', '正文目录');
    for (const { id, title, level } of headings) {
      const a = document.createElement('a'); a.textContent = title || '无标题'; a.href = '#' + encodeURIComponent(id);
      if (format !== 'htmlPlain') a.style.marginLeft = (level - 1) + 'em';
      nav.append(a);
    }
    return nav;
  };
  const code = serializers.code_block;
  const nextNumber = equationCounter();
  const diagrams = [...view.dom.querySelectorAll('.rea-diagram > svg')];
  let diagram = 0;
  serializers.code_block = node => {
    const lang = node.attrs.language.toLowerCase();
    if (isMathBlock(node.attrs)) return renderFormula(node.textContent, true, nextNumber(node.textContent), 'mathml');
    if (lang !== 'mermaid') return code(node);
    const svg = diagrams[diagram++];
    if (!svg) throw Error('图表尚未就绪');
    return svg.cloneNode(true);
  };
  serializers.math_inline = node => renderFormula(node.attrs.value, false, '', 'mathml');
  const article = document.createElement('article');
  article.id = 'rea-output';
  article.append(new DOMSerializer(serializers, DOMSerializer.marksFromSchema(schema)).serializeFragment(doc.content));
  exportReferenceLinks(article, doc);
  article.querySelectorAll('pre[data-rea-frontmatter]').forEach(node => node.remove());
  const elements = [...article.querySelectorAll('h1,h2,h3,h4,h5,h6')].filter(h => !h.closest('svg,dl[data-type="footnote_definition"]'));
  headings.forEach(({ id }, index) => { elements[index].id = id; });
  for (const a of article.querySelectorAll('a[href]')) {
    const href = a.getAttribute('href');
    try { if (!['https:','http:','mailto:'].includes(new URL(href,'https://document.invalid/').protocol)) a.removeAttribute('href'); }
    catch { a.removeAttribute('href'); }
  }
  for (const table of article.querySelectorAll('table')) {
    const first = table.rows[0];
    if (first?.cells.length && [...first.cells].every(cell => cell.tagName === 'TH')) table.createTHead().append(first);
  }
  const images = new Map();
  let total = 0;
  for (const img of article.querySelectorAll('img')) {
    const source = img.getAttribute('src');
    const data = images.get(source) || await readImage(source);
    total += data.length;
    if (total > 64 * 1024 * 1024) throw Error('内嵌图片总量超过 64 MiB');
    images.set(source, data); img.src = data;
    await img.decode();
  }
  if (format !== 'html') {
    // WebKit's PDF drawing displaces MathML inside inline SVG foreignObjects.
    const diagramsToRasterize = ['pdf','png','print'].includes(format) ? 'svg:has(foreignObject math)' : 'svg';
    for (const svg of article.querySelectorAll(diagramsToRasterize)) {
      const picture = new Image();
      picture.src = 'data:image/svg+xml;charset=utf-8,' + encodeURIComponent(new XMLSerializer().serializeToString(svg));
      await picture.decode();
      const box = svg.viewBox.baseVal;
      const canvas = document.createElement('canvas');
      const scale = Math.min(2, 2048 / Math.max(1,box.width,box.height));
      canvas.width = Math.max(1,Math.ceil(box.width * scale)); canvas.height = Math.max(1,Math.ceil(box.height * scale));
      canvas.getContext('2d').drawImage(picture,0,0,canvas.width,canvas.height);
      const image = document.createElement('img'); image.src = canvas.toDataURL('image/png');
      image.width = Math.ceil(box.width);
      image.alt = svg.querySelector(':scope > title')?.textContent || '图表';
      svg.replaceWith(image);
    }
  }
  if (format !== 'htmlPlain') {
    const style = getComputedStyle(view.dom);
    article.style.fontFamily = style.fontFamily;
    article.style.fontSize = style.getPropertyValue('--export-size').trim() || style.fontSize;
    article.style.lineHeight = String(parseFloat(style.lineHeight) / parseFloat(style.fontSize));
    article.style.color = style.color;
    article.style.backgroundColor = getComputedStyle(view.dom.closest('.milkdown')).backgroundColor;
    article.style.setProperty('--accent', getComputedStyle(view.dom).getPropertyValue('--crepe-color-primary'));
  }
  const css = `
    #rea-output {box-sizing:border-box;margin:0 auto;padding:32px;max-width:${getComputedStyle(document.querySelector('#editor')).maxWidth};overflow-wrap:anywhere}
    #rea-output :is(p,ul,ol,pre,blockquote,table,nav){margin-block:.7em}
    #rea-output :is(h1,h2,h3,h4,h5,h6){line-height:1.3;break-after:avoid}
    #rea-output pre{white-space:pre-wrap;overflow-wrap:anywhere;padding:.65em;background:#80808018}
    #rea-output :is(img,svg,math){max-width:100%;height:auto}
    #rea-output .rea-math{display:flex;align-items:center;break-inside:avoid}
    #rea-output .rea-math .katex{margin-inline:auto;min-width:0}
    #rea-output kbd{border:1px solid #8888;border-radius:3px;padding:.1em .3em}
    #rea-output table{border-collapse:collapse;width:100%;table-layout:fixed}
    #rea-output td,#rea-output th{border:1px solid #888;padding:.25em .45em}
    #rea-output :is(td,th)>p{margin:0} #rea-output tr{break-inside:avoid} #rea-output thead{display:table-header-group}
    #rea-output nav{display:block} #rea-output nav a{display:block}
    #rea-output a{color:var(--accent)} #rea-output li[data-checked="true"]::marker{content:"☑ "} #rea-output li[data-checked="false"]::marker{content:"☐ "}
    @media print{#rea-output{color:black!important;background:white!important;max-width:none;padding:0} #rea-output img,#rea-output svg{max-height:8in;object-fit:contain} #rea-output a{color:inherit}}
  `;
  // The ODT and RTF writers otherwise insert the filename as an extra heading.
  const page = document.implementation.createHTMLDocument(['odt','rtf'].includes(format) ? '' : metadata.title || name);
  if (metadata.lang) page.documentElement.lang = article.lang = metadata.lang;
  for (const key of ['author', 'description']) {
    if (!metadata[key]) continue;
    const field = page.createElement('meta'); field.name = key; field.content = metadata[key]; page.head.append(field);
  }
  const meta = page.createElement('meta'); meta.setAttribute('charset','utf-8'); page.head.prepend(meta);
  const policy = page.createElement('meta'); policy.httpEquiv = 'Content-Security-Policy';
  policy.content = "default-src 'none'; img-src data:; style-src 'unsafe-inline'; base-uri 'none'; form-action 'none'";
  page.head.append(policy);
  if (format === 'htmlPlain') {
    article.querySelectorAll('[style]').forEach(node => node.removeAttribute('style'));
    article.querySelectorAll('style').forEach(node => node.remove());
    article.querySelectorAll('nav a + a').forEach(link => link.before(document.createElement('br')));
    for (const item of article.querySelectorAll('li[data-checked]')) {
      (item.querySelector('p') || item).prepend(item.dataset.checked === 'true' ? '☑ ' : '☐ ');
    }
    policy.content = "default-src 'none'; img-src data:; base-uri 'none'; form-action 'none'";
  } else {
    const sheet = page.createElement('style'); sheet.textContent = css; page.head.append(sheet);
  }
  page.body.append(article);
  if (view.state.doc !== doc) throw Error('生成输出期间文稿已变化，请重新导出');
  return { html: '<!doctype html>\n' + page.documentElement.outerHTML, article, css, title: metadata.title };
}

// Plan cuts in the laid-out article. Keep text lines, table rows and figures intact
// when they fit, and reserve space for the original header on continuation pages.
export function pdfPages(article, paper) {
  const scale = .75, margin = 36;
  const width = Math.floor((paper.width - 2 * margin) / scale);
  const capacity = Math.floor((paper.height - 2 * margin) / scale);
  if (width < 100 || capacity < 100) throw Error('纸张太小，请选择 A4 或 Letter');
  article.classList.add('pdf-layout');
  article.style.display = 'flow-root';
  Object.assign(article.style,{maxWidth:'none',width:width+'px',padding:'0',margin:'0',color:'black',backgroundColor:'white'});
  article.style.setProperty('--figure-height', Math.floor(capacity * .8) + 'px');
  const rect = el => el.getBoundingClientRect();
  const keep = [];
  const add = r => { if (r.height > 0 && r.height < capacity) keep.push([Math.round(r.top),Math.round(r.bottom)]); };
  for (const el of article.querySelectorAll('img,svg,math,tr,.rea-math')) add(rect(el));
  for (const heading of article.querySelectorAll('h1,h2,h3,h4,h5,h6')) {
    const next = heading.nextElementSibling;
    if (!next) continue;
    const figure = next.matches('svg,img') ? next : next.querySelector(':scope > img:only-child');
    const top = rect(heading).top;
    const bottom = figure ? rect(figure).bottom : Math.min(rect(next).bottom,rect(next).top + 23);
    add({top,bottom,height:bottom-top});
  }
  const walker = document.createTreeWalker(article,NodeFilter.SHOW_TEXT);
  const range = document.createRange();
  while (walker.nextNode()) {
    const node = walker.currentNode;
    if (node.parentElement.closest('svg,math,style')) continue;
    range.selectNodeContents(node); for (const r of range.getClientRects()) add(r);
  }
  const headers = [...article.querySelectorAll('table')].filter(t=>t.tHead).map(t=>({head:rect(t.tHead), table:rect(t)}));
  const bottom = Math.ceil(rect(article).bottom), pages = [];
  let y = 0;
  do {
    const table = headers.find(t => y >= Math.floor(t.head.bottom) && y < Math.floor(t.table.bottom));
    const head = table && table.head.height < capacity / 2 ? {y:table.head.top,height:Math.ceil(table.head.height)} : null;
    const limit = Math.min(bottom, y + capacity - (head?.height || 0));
    let end = limit;
    if (end < bottom) {
      for (;;) {
        const cut = keep.reduce((at,[top,base]) => top < end && base > end + 0.5 && top > y ? Math.min(at,top) : at,end);
        if (cut === end) break;
        end = cut;
      }
    }
    pages.push({y,height:Math.max(1,end-y),head});
    y = end;
  } while (y < bottom);
  const links = [...article.querySelectorAll('a[href]')].flatMap(a => {
    const href = a.getAttribute('href');
    if (!/^(?:#|https?:|mailto:)/i.test(href)) return [];
    return [...a.getClientRects()].map(r=>({href,x:r.x,y:r.y,width:r.width,height:r.height}));
  });
  const anchors = [...article.querySelectorAll('h1[id],h2[id],h3[id],h4[id],h5[id],h6[id]')].map(el=>({id:el.id,y:rect(el).top}));
  return {width,pages,links,anchors};
}
