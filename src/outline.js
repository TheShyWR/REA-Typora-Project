import { sourceLineCenter } from './source-scroll.js';
import { parseSizedImage } from './image-size.js';

// Textarea offsets use UTF-16 with normalized line endings.
export function sourceHeadings(text, parse) {
  const bom = text.startsWith('\uFEFF') ? 1 : 0;
  const tree = parse(text.slice(bom));
  const headings = [];
  function label(node) {
    if (node.type === 'inlineMath') return '$' + node.value + '$';
    if (node.type === 'cellBreak') return ' ';
    if (node.type === 'html') return parseSizedImage(node.value)?.alt ?? node.value;
    return node.value ?? node.alt ?? (node.children || []).map(label).join('');
  }
  function visit(node) {
    if (node.type === 'footnoteDefinition') return;
    if (node.type === 'heading') {
      headings.push({ level: node.depth, title: label(node), from: node.position.start.offset + bom, to: node.position.end.offset + bom });
    } else if (node.children) {
      node.children.forEach(visit);
    }
  }
  visit(tree);
  return headings;
}

export function revealSourceHeading(source, from, to) {
  const center = sourceLineCenter(source, from);
  source.focus();
  source.setSelectionRange(from, to);
  source.scrollTop = Math.max(0, center - source.clientHeight / 2);
}
