import { styleTags } from './inline-styles.js';
import { Plugin, PluginKey } from '@milkdown/kit/prose/state';
import { Decoration, DecorationSet } from '@milkdown/kit/prose/view';

const key = new PluginKey('rea-inline-markers');
const delimiters = { strong: '**', emphasis: '*', strike_through: '~~', inlineCode: '`' };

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
        const tag = styleTags[type];
        if (!tag && !delimiters[type]) continue;
        let left = i, right = i;
        while (left > 0 && mark.isInSet(children[left - 1].node.marks)) left--;
        while (right + 1 < children.length && mark.isInSet(children[right + 1].node.marks)) right++;
        const from = children[left].from;
        const to = children[right].from + children[right].node.nodeSize;
        let token = tag ? '<' + tag + '>' : delimiters[type];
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

export function inlineMarkers(edit) {
  return new Plugin({
    key,
    state: {
      init: () => false,
      apply: (tr, focused) => tr.getMeta(key) ?? focused
    },
    props: {
      decorations(state) {
        if (!key.getState(state)) return null;
        const decorations = [];
        for (const range of activeMarkRanges(state)) {
          for (const [pos, side] of [[range.from, -1], [range.to, 1]]) {
            decorations.push(Decoration.widget(pos, () => {
              const span = document.createElement('span');
              span.className = 'rea-inline-marker'; span.textContent = side === 1 ? range.close ?? range.token : range.token;
              span.title = '编辑行内标记';
              span.onmousedown = event => { if (event.button === 0) event.preventDefault(); };
              span.onclick = event => { event.preventDefault(); edit(range, side); };
              span.setAttribute('aria-hidden', 'true'); return span;
            }, { side, ignoreSelection: true, stopEvent: event => event.type === 'mousedown' || event.type === 'click' }));
          }
        }
        return DecorationSet.create(state.doc, decorations);
      },
      handleDOMEvents: {
        focus(view) { view.dispatch(view.state.tr.setMeta(key, true).setMeta('addToHistory', false)); return false; },
        blur(view) { view.dispatch(view.state.tr.setMeta(key, false).setMeta('addToHistory', false)); return false; },
        compositionstart(view) { view.dispatch(view.state.tr.setMeta(key, false).setMeta('addToHistory', false)); return false; },
        compositionend(view) { view.dispatch(view.state.tr.setMeta(key, true).setMeta('addToHistory', false)); return false; }
      }
    }
  });
}
