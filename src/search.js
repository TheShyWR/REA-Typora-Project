import { Plugin, PluginKey } from '@milkdown/kit/prose/state';
import { Decoration, DecorationSet } from '@milkdown/kit/prose/view';

const words = new Intl.Segmenter('zh', { granularity: 'word' });

export function textMatches(text, query, caseSensitive = false, wholeWord = false) {
  if (!query) return [];
  const expression = new RegExp(query.replace(/[.*+?^${}()|[\]\\]/g, '\\$&'), caseSensitive ? 'gu' : 'giu');
  const matches = [];
  let boundaries;
  for (let match; (match = expression.exec(text));) {
    const from = match.index, to = expression.lastIndex;
    if (wholeWord) {
      if (!boundaries) {
        boundaries = new Set([text.length]);
        for (const segment of words.segment(text)) boundaries.add(segment.index);
      }
      if (!boundaries.has(from) || !boundaries.has(to)) {
        // A rejected phrase can overlap the next valid match.
        expression.lastIndex = from + (text.codePointAt(from) > 0xffff ? 2 : 1);
        continue;
      }
    }
    matches.push({ from, to });
  }
  return matches;
}

// Adjacent text nodes may have different marks. Never join across blocks or images.
export function documentRuns(doc) {
  const runs = [];
  doc.descendants((node, pos) => {
    if (!node.isTextblock) return;
    let start = pos + 1, text = '';
    node.forEach((child, offset) => {
      if (child.isText) {
        if (!text) start = pos + 1 + offset;
        text += child.text;
      } else {
        if (text) runs.push({ start, text });
        text = '';
      }
    });
    if (text || !node.content.size) runs.push({ start, text });
    return false;
  });
  return runs;
}

export function documentMatches(doc, query, caseSensitive = false, wholeWord = false) {
  if (!query) return [];
  return documentRuns(doc).flatMap(({ text, start }) =>
    textMatches(text, query, caseSensitive, wholeWord).map(({ from, to }) => ({ from: start + from, to: start + to })));
}

export function replaceTextMatches(text, matches, replacement) {
  const parts = [];
  let cursor = 0;
  for (const match of matches) {
    parts.push(text.slice(cursor, match.from), match.value ?? replacement);
    cursor = match.to;
  }
  parts.push(text.slice(cursor));
  return parts.join('');
}

export function replaceDocumentMatches(state, matches, replacement) {
  const tr = state.tr;
  for (const match of [...matches].reverse()) tr.insertText(match.value ?? replacement, match.from, match.to);
  return tr;
}

export const searchKey = new PluginKey('rea-search');
export function searchPlugin(changed) {
  return new Plugin({
    key: searchKey,
    state: {
      init: () => ({ query: '', caseSensitive: false, wholeWord: false, matches: [], index: 0 }),
      apply(tr, previous) {
        const update = tr.getMeta(searchKey);
        if (!update && !tr.docChanged) return previous;
        const next = { ...previous, ...update };
        if (update?.matches) next.matches = update.matches;
        else if (tr.docChanged || update?.query !== undefined) next.matches = documentMatches(tr.doc, next.query, next.caseSensitive, next.wholeWord);
        next.index = Math.max(0, Math.min(next.index, next.matches.length - 1));
        return next;
      }
    },
    props: {
      decorations(state) {
        const { matches, index } = searchKey.getState(state);
        return DecorationSet.create(state.doc, matches.map((match, i) => Decoration.inline(match.from, match.to, { class: i === index ? 'search-match search-current' : 'search-match' })));
      }
    },
    view: () => ({ update: () => changed() })
  });
}
