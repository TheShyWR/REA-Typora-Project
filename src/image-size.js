import { $remark } from '@milkdown/kit/utils';
import { decodeString } from 'micromark-util-decode-string';

const escape = value => String(value || '').replaceAll('&', '&amp;').replaceAll('"', '&quot;').replaceAll('<', '&lt;').replaceAll('>', '&gt;');
export function sizedImageHTML(attrs) {
  return `<img src="${escape(attrs.src)}" alt="${escape(attrs.alt)}"${attrs.title ? ` title="${escape(attrs.title)}"` : ''} width="${attrs.width}" />`;
}
export function parseSizedImage(value) {
  const match = /^<img src="([^"<>]*)" alt="([^"<>]*)"(?: title="([^"<>]*)")? width="([0-9]+)" \/>$/.exec(value);
  if (!match || +match[4] < 16 || +match[4] > 4096) return null;
  return { src: decodeString(match[1]), alt: decodeString(match[2]), title: decodeString(match[3] || ''), width: +match[4] };
}
export function sizedImageSpec(spec) {
  return { ...spec, attrs: { ...spec.attrs, width: { default: null } },
    parseDOM: spec.parseDOM.map(rule => ({ ...rule, getAttrs(dom) {
      const attrs = rule.getAttrs(dom);
      if (attrs === false) return false;
      const width = Number(dom.getAttribute('width'));
      return { ...attrs, width: Number.isInteger(width) && width >= 16 && width <= 4096 ? width : null };
    } })),
    parseMarkdown: { ...spec.parseMarkdown, runner(state, node, type) {
      state.addNode(type, { src: node.url, alt: node.alt || '', title: node.title || '', width: node.width || null });
    } },
    toMarkdown: { ...spec.toMarkdown, runner(state, node) {
      if (node.attrs.width) state.addNode('html', undefined, sizedImageHTML(node.attrs));
      else spec.toMarkdown.runner(state, node);
    } }
  };
}
export const sizedImageRemark = $remark('reaSizedImage', () => () => tree => {
  function visit(node) {
    if (node.type === 'html') {
      const attrs = parseSizedImage(node.value);
      if (attrs) { node.type = 'image'; node.url = attrs.src; node.alt = attrs.alt; node.title = attrs.title; node.width = attrs.width; delete node.value; }
    }
    node.children?.forEach(visit);
  }
  visit(tree);
});
