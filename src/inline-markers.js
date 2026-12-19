import { shorthandTokens, styleTags } from './inline-styles.js';
import { Plugin, PluginKey, TextSelection } from '@milkdown/kit/prose/state';
import { Decoration, DecorationSet } from '@milkdown/kit/prose/view';

const key = new PluginKey('rea-inline-markers');
const delimiters = { link: '[', strong: '**', emphasis: '*', strike_through: '~~', inlineCode: '`' };

export function activeMarkRanges(state) {
  const positions = [state.selection.$anchor, state.selection.$head];
  const ranges = new Map();
  for (const position of positions) {
    if (!position.parent.isTextblock || position.parent.type.spec.code) continue;
    const parent = position.parent, children = [];
    parent.forEach((node, offset) => children.push({ node, from: position.start() + offset }));
    for (let i = 0; i < children.length; i++) {
      const item = children[i];
      if (!item.node.isText || position.pos < item.from || position.pos > item.from + item.node.nodeSize) continue;
      for (const mark of item.node.marks) {
        const type = mark.type.name;
        const tag = !mark.attrs.shorthand && styleTags[type];
        if (!styleTags[type] && !delimiters[type]) continue;
        let left = i, right = i;
        while (left > 0 && mark.isInSet(children[left - 1].node.marks)) left--;
        while (right + 1 < children.length && mark.isInSet(children[right + 1].node.marks)) right++;
        const from = children[left].from;
        const to = children[right].from + children[right].node.nodeSize;
        let token = tag ? '<' + tag + '>' : shorthandTokens[type] ?? delimiters[type];
        if (type === 'strong' || type === 'emphasis') token = (mark.attrs.marker || '*').repeat(type === 'strong' ? 2 : 1);
        if (type === 'inlineCode') {
          const text = parent.textBetween(from - position.start(), to - position.start(), '');
          token = '`'.repeat(Math.max(0, ...[...text.matchAll(/`+/g)].map(match => match[0].length)) + 1);
        }
        ranges.set(type + ':' + from + ':' + to, { from, to, token, ...(tag ? { close: '</' + tag + '>' } : {}) });
      }
    }
  }
  return [...ranges.values()];
}

export function showInlineField(view, span, field) {
  view.dispatch(view.state.tr.setMeta(key, field ? { ...span, field } : true).setMeta('addToHistory', false));
  if (field) field.focus({ preventScroll: true });
  else view.focus();
}

export function leaveInlineEdge(view, pos) {
  const { doc, tr } = view.state, edge = doc.resolve(pos);
  const shared = (edge.nodeBefore?.marks ?? []).filter(mark => mark.isInSet(edge.nodeAfter?.marks ?? []));
  view.dispatch(tr.setSelection(TextSelection.create(doc, pos)).setStoredMarks(shared)
    .setMeta(key, 'outside').setMeta('addToHistory', false).scrollIntoView());
}

function ranges(state, mapFor) {
  const active = activeMarkRanges(state);
  if (!active.length) return [];
  const map = mapFor(state.doc);
  if (!map) return active.filter(item => item.token !== '[');
  return map.activeSpans(state.selection).map(span => ({
    ...span, token: span.delimiter, close: span.close ?? span.delimiter
  }));
}

export function markerKey(view, event, mapFor, edit) {
  const { state } = view;
  if (view.composing || event.isComposing || event.keyCode === 229 || event.metaKey || event.ctrlKey ||
      event.altKey || event.shiftKey || !state.selection.empty || key.getState(state) !== true) return false;
  const side = { ArrowLeft: -1, ArrowRight: 1, Backspace: -1, Delete: 1 }[event.key];
  if (!side) return false;
  const range = ranges(state, mapFor).find(item => (side < 0 ? item.from : item.to) === state.selection.head);
  if (!range || range.token.startsWith('<')) return false;
  return edit(range, side, event.key);
}

export function inlineMarkers(edit, mapFor) {
  function visible(view, focused) {
    if (!key.getState(view.state)?.field) view.dispatch(view.state.tr.setMeta(key, focused).setMeta('addToHistory', false));
    return false;
  }
  return new Plugin({
    key,
    state: {
      init: () => false,
      apply: (tr, focused) => tr.getMeta(key) ??
        (focused === 'outside' && (tr.selectionSet || tr.docChanged) ? true : focused)
    },
    appendTransaction(transactions, previous, state) {
      // At a closed link edge, label-only styles must end along with the URL.
      const pos = state.selection.$cursor;
      if (!pos || state.storedMarks || !transactions.some(tr => tr.selectionSet)) return;
      const left = pos.nodeBefore?.marks ?? [], right = pos.nodeAfter?.marks ?? [];
      const link = state.schema.marks.link.isInSet(left.length ? left : right);
      if (!link || (link.isInSet(left) && link.isInSet(right))) return;
      const shared = left.filter(mark => mark.isInSet(right));
      return state.tr.ensureMarks(shared).setMeta('addToHistory', false);
    },
    props: {
      decorations(state) {
        const current = key.getState(state);
        if (!current || current === 'outside') return null;
        if (current.field) {
          const { from, to, field } = current;
          return DecorationSet.create(state.doc, [
            Decoration.inline(from, to, { class: 'rea-inline-hidden' }),
            Decoration.widget(from, field, { side: -1, marks: [], ignoreSelection: true, stopEvent: () => true })
          ]);
        }
        const decorations = [], items = ranges(state, mapFor);
        for (const [index, range] of items.entries()) {
          // Children come first. At coincident edges put the outer opening
          // marker first and its closing marker last.
          for (const [pos, side] of [[range.from, -1], [range.to, 1]]) {
            decorations.push(Decoration.widget(pos, () => {
              const span = document.createElement('span');
              span.className = 'rea-inline-marker'; span.textContent = side === 1 ? range.close ?? range.token : range.token;
              span.title = '编辑行内标记';
              span.onmousedown = event => { if (event.button === 0) event.preventDefault(); };
              span.onclick = event => { event.preventDefault(); edit(range, side); };
              span.setAttribute('aria-hidden', 'true'); return span;
            }, { side: side * (index + 1), marks: [], ignoreSelection: true, stopEvent: event => event.type === 'mousedown' || event.type === 'click' }));
          }
        }
        return DecorationSet.create(state.doc, decorations);
      },
      handleDOMEvents: {
        focus: view => visible(view, true),
        blur: view => visible(view, false),
        compositionstart: view => visible(view, false),
        compositionend: view => visible(view, true)
      }
    }
  });
}
