import remarkFrontmatter from 'remark-frontmatter';
import { isMap, parseDocument } from 'yaml';
import { $node, $remark } from '@milkdown/kit/utils';
import { Plugin } from '@milkdown/kit/prose/state';

// Recognize only closed, document-leading YAML. Other formats remain protected.
export function frontMatterPrefix(text) {
  return text.match(/^---[ \t]*\n(?:[\s\S]*?\n)?---[ \t]*(?:\n|$)/)?.[0] || '';
}

// Read only scalar export settings. Never expand aliases or serialize the YAML back.
export function exportMetadata(doc) {
  const node = doc.firstChild;
  if (node?.type.name !== 'front_matter' || node.content.size > 65536) return {};
  const data = parseDocument(node.textContent, { schema: 'failsafe', resolveKnownTags: false, logLevel: 'error' });
  if (!isMap(data.contents) || data.errors.length || data.warnings.length) return {};
  const metadata = {};
  for (const key of ['title', 'author', 'description', 'lang']) {
    const value = data.get(key);
    if (typeof value !== 'string' || !value.trim()) continue;
    const text = value.trim().replace(/\s+/g, ' ');
    if (key === 'lang' && !/^[a-z]{2,8}(?:-[a-z\d]{1,8})*$/i.test(text)) continue;
    metadata[key] = text;
  }
  return metadata;
}
export const frontMatterSpec = {
  group: 'block', content: 'text*', marks: '', code: true, defining: true, isolating: true,
  parseDOM: [{ tag: 'pre[data-rea-frontmatter]', preserveWhitespace: 'full' }],
  toDOM: () => ['pre', { 'data-rea-frontmatter': '', 'aria-label': 'YAML Front Matter' }, ['code', 0]],
  parseMarkdown: {
    match: node => node.type === 'yaml',
    runner: (state, node, type) => { state.openNode(type); if (node.value) state.addText(node.value); state.closeNode(); }
  },
  toMarkdown: {
    match: node => node.type.name === 'front_matter',
    runner: (state, node) => state.addNode('yaml', undefined, node.textContent)
  }
};
export const frontMatterNode = $node('front_matter', () => frontMatterSpec);
export const frontMatterRemark = $remark('reaFrontMatter', () => remarkFrontmatter, ['yaml']);
export const frontMatterError = 'YAML 元数据须保持在文首且仅有一块；块内独立的 --- 或 ... 请在源码模式编辑。';
export function validFrontMatter(doc) {
  let found = false, valid = true;
  doc.descendants((node, pos) => {
    if (node.type.name !== 'front_matter') return;
    if (found || pos !== 0 || doc.firstChild !== node || /^(?:---|\.\.\.)[ \t]*$/m.test(node.textContent)) valid = false;
    found = true; return false;
  });
  return valid;
}
export function frontMatterGuard(report) {
  return new Plugin({ filterTransaction: tr => {
    if (!tr.docChanged || validFrontMatter(tr.doc)) return true;
    report(frontMatterError); return false;
  } });
}
