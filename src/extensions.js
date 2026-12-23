import { defaultHandlers } from 'mdast-util-to-markdown';
import { Plugin, TextSelection, NodeSelection } from '@milkdown/kit/prose/state';
import { Decoration, DecorationSet } from '@milkdown/kit/prose/view';
import { closeHistory } from '@milkdown/kit/prose/history';

export function tocTextHandler(node, parent, state, info) {
  if (parent?.type === 'paragraph' && parent.children.length === 1 && /^\[toc\]$/i.test(node.value)) return node.value;
  // With singleTilde disabled, lone tildes are plain text. Keep escapes
  // around runs that could open a fence or a strikethrough.
  return defaultHandlers.text(node, parent, state, info)
    .replace(/(?<![\\~])\\~(?!\\?~)/g, '~')
    .replace(/(?<!\\)\\=(?==[^\s=])/, '=');
}

export function documentHeadings(doc) {
  const headings = [];
  doc.descendants((node, pos) => {
    if (node.type.name === 'footnote_definition') return false;
    if (node.type.name !== 'heading') return;
    let title = '';
    node.forEach(child => {
      if (child.type.name === 'math_inline') title += '$' + child.attrs.value + '$';
      else if (child.type.name === 'image') title += child.attrs.alt || '';
      else if (child.type.name === 'cell_break') title += ' ';
      else title += child.textContent;
    });
    headings.push({ title, level: node.attrs.level, pos });
    return false;
  });
  return headings;
}

export function tocMarker(node) {
  return node.type.name === 'paragraph' && node.childCount === 1 && node.firstChild.isText &&
    !node.firstChild.marks.length && /^\[toc\]$/i.test(node.firstChild.text);
}

export function extensionPlugin(follow) {
  return new Plugin({ props: {
    decorations(state) {
      const headings = documentHeadings(state.doc), decorations = [];
      state.doc.descendants((node, pos) => {
        if (!tocMarker(node)) return;
        decorations.push(Decoration.widget(pos + node.nodeSize, view => {
          const nav = document.createElement('nav'); nav.className = 'rea-toc'; nav.setAttribute('aria-label', '正文目录');
          if (!headings.length) nav.textContent = '添加标题后，目录将在这里显示。';
          for (const heading of headings) {
            const link = document.createElement('button'); link.textContent = heading.title || '无标题';
            link.style.paddingLeft = `${(heading.level - 1) * 16}px`;
            // A blur transaction can replace the widget before click fires.
            link.onmousedown = event => { if (event.button === 0) event.preventDefault(); };
            link.onclick = () => {
              if (view.composing) return;
              view.dispatch(view.state.tr.setSelection(TextSelection.create(view.state.doc, heading.pos + 1)).scrollIntoView().setMeta('addToHistory', false)); view.focus();
            };
            nav.append(link);
          }
          return nav;
        }, { side: 1, key: 'toc:' + JSON.stringify(headings), stopEvent: event => event.type === 'mousedown' || event.type === 'click' }));
        const active = state.selection.from < pos + node.nodeSize && state.selection.to > pos;
        decorations.push(Decoration.node(pos, pos + node.nodeSize, { class: active ? 'rea-toc-marker' : 'rea-toc-marker inactive' }));
      });
      return DecorationSet.create(state.doc, decorations);
    },
    handleClickOn(view, pos, node, nodePos, event, direct) {
      if (!direct || node.type.name !== 'footnote_reference' || view.composing) return false;
      let target;
      view.state.doc.descendants((child, at) => {
        if (target == null && child.type.name === 'footnote_definition' && child.attrs.label.toLowerCase() === node.attrs.label.toLowerCase()) target = at + 2;
      });
      if (target == null) return false;
      view.dispatch(view.state.tr.setSelection(TextSelection.near(view.state.doc.resolve(target))).scrollIntoView().setMeta('addToHistory', false)); view.focus(); return true;
    },
    handleDOMEvents: { click(view, event) {
      const reference = event.target.closest?.('span[data-ref-id]');
      if (reference && event.metaKey && !view.composing) {
        let target;
        view.state.doc.descendants((node, pos) => {
          if (target == null && node.type.name === 'reference_definition' && node.attrs.identifier === reference.dataset.refId) target = pos;
        });
        if (target != null) {
          event.preventDefault();
          view.dispatch(view.state.tr.setSelection(NodeSelection.create(view.state.doc, target)).scrollIntoView().setMeta('addToHistory', false));
          view.focus(); return true;
        }
      }
      const anchor = event.target.closest?.('a[href]');
      if (!anchor || view.composing) return false;
      const href = anchor.getAttribute('href');
      if (!event.metaKey && !href.startsWith('#')) return false;
      event.preventDefault();
      follow(href);
      return true;
    } }
  } });
}

function definitionPosition(doc) {
  // The final empty paragraph is the editor's typing area and is omitted on save.
  const last = doc.lastChild;
  return last?.type.name === 'paragraph' && !last.content.size ? doc.content.size - last.nodeSize : doc.content.size;
}

export function insertExtension(view, kind) {
  if (view.composing) return false;
  const { state } = view, { schema, selection } = state;
  if (selection.$from.parent.type.name === 'front_matter') return false;
  let tr = state.tr;
  if (kind === 'extensionReferenceLink') {
    const { $from, $to, from, to } = selection;
    if (!$from.sameParent($to) || !$from.parent.isTextblock || $from.parent.type.spec.code) return false;
    const markable = node => node.isText && !node.marks.some(m => ['link', 'reference_link', 'inlineCode'].includes(m.type.name));
    if (from !== to && $from.parent.content.cut($from.parentOffset, $to.parentOffset).content.some(node => !markable(node))) return false;
    const labels = new Set();
    state.doc.descendants(node => { if (node.type.name === 'reference_definition') labels.add(node.attrs.identifier); });
    let number = 1;
    while (labels.has('ref-' + number)) number++;
    const label = 'ref-' + number;
    const mark = schema.marks.reference_link.create({ label, identifier: label, referenceType: 'full' });
    if (from === to) tr.insert(from, schema.text('链接文字', [mark]));
    else tr.addMark(from, to, mark);
    const at = definitionPosition(tr.doc);
    tr.insert(at, schema.nodes.reference_definition.create({ label, identifier: label, url: '' }));
    tr.setSelection(NodeSelection.create(tr.doc, at));
  } else if (kind === 'extensionFootnote') {
    const labels = new Set(); state.doc.descendants(n => { if (n.attrs.label) labels.add(n.attrs.label); });
    let number = 1; while (labels.has(String(number))) number++;
    const label = String(number);
    if (!selection.$from.sameParent(selection.$to) || !selection.$from.parent.inlineContent || selection.$from.parent.type.spec.code) return false;
    tr.insert(selection.to, schema.nodes.footnote_reference.create({ label }));
    const at = definitionPosition(tr.doc);
    tr.insert(at, schema.nodes.footnote_definition.create({ label }, schema.nodes.paragraph.create(null, schema.text('脚注内容'))));
    tr.setSelection(TextSelection.create(tr.doc, at + 2, at + 6));
  } else if (kind === 'extensionMath') {
    if (!selection.$from.parent.inlineContent) return false;
    tr.replaceSelectionWith(schema.nodes.math_inline.create({ value: state.doc.textBetween(selection.from, selection.to) || 'x^2' }));
  } else {
    const values = {
      extensionTOC: ['paragraph', null, '[TOC]'],
      extensionMathBlock: ['code_block', { language: 'LaTeX' }, 'E = mc^2'],
      extensionDiagram: ['code_block', { language: 'mermaid' }, 'graph TD\n    A[开始] --> B[完成]'],
    };
    const entry = values[kind]; if (!entry) return false;
    tr.replaceSelectionWith(schema.nodes[entry[0]].create(entry[1], schema.text(entry[2])));
    if (entry[0] === 'code_block') {
      const after = tr.selection.$from.after(1);
      tr.insert(after, schema.nodes.paragraph.create());
      tr.setSelection(TextSelection.create(tr.doc, after + 1));
    }
  }
  view.dispatch(closeHistory(tr).scrollIntoView());
  view.dispatch(closeHistory(view.state.tr).setMeta('addToHistory', false)); view.focus(); return true;
}
