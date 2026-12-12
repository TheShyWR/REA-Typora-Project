import { AllSelection, TextSelection } from '@milkdown/kit/prose/state';
import { splitListItem } from '@milkdown/kit/prose/schema-list';
import { closeHistory } from '@milkdown/kit/prose/history';

const pairs = { '(': ')', '[': ']', '{': '}', '"': '"', "'": "'" };
const closers = Object.values(pairs);

function plainKey(event) {
  return !event.defaultPrevented && !event.isComposing && event.keyCode !== 229 &&
    !event.metaKey && !event.ctrlKey && !event.altKey;
}

export function pairAction(key, left, right, selected) {
  if (!selected) {
    if (left === '\\') return;
    if (key === 'Backspace' && right && pairs[left] === right) return 'delete';
    if (key === right && closers.includes(key)) return 'skip';
    if (right && !/\s/.test(right) && !closers.includes(right)) return;
    if ((key === "'" || key === '"') && left && /[\p{L}\p{N}_]/u.test(left)) return;
  }
  if (Object.hasOwn(pairs, key)) return 'wrap';
}

function commit(view, tr) {
  view.dispatch(closeHistory(tr).scrollIntoView());
  view.dispatch(closeHistory(view.state.tr).setMeta('addToHistory', false));
  return true;
}

export function richKey(view, event) {
  if (!plainKey(event) || view.composing) return false;
  const { state } = view, { doc } = state;
  let selection = state.selection;
  if (selection instanceof AllSelection && doc.childCount === 1 && doc.firstChild.isTextblock) {
    selection = TextSelection.create(doc, 1, doc.content.size - 1);
  }
  if (!(selection instanceof TextSelection)) return false;
  const { $from, $to, from, to, anchor, head, empty } = selection;
  if (!$from.sameParent($to) || $from.parent.type.spec.code) return false;
  if (event.key === 'Enter' && !event.shiftKey && empty && $from.depth >= 2 && $from.parent.content.size &&
      ($from.parentOffset === 0 || from === $from.end()) &&
      $from.node(-1).type === state.schema.nodes.list_item && $from.node(-1).attrs.checked === true) {
    return splitListItem(state.schema.nodes.list_item)(state, tr => {
      // Only the new empty item loses its check; at the start it is the first half.
      const pos = $from.parentOffset === 0 ? $from.before(-1) : tr.selection.$from.before(-1);
      tr.setNodeMarkup(pos, undefined, { ...tr.doc.nodeAt(pos).attrs, checked: false });
      commit(view, tr);
    });
  }
  const key = event.key;
  if (key !== 'Backspace' && !Object.hasOwn(pairs, key) && !closers.includes(key)) return false;
  const left = $from.nodeBefore?.text?.at(-1), right = $to.nodeAfter?.text?.[0];
  const action = pairAction(key, left, right, !empty);
  if (action === 'skip') {
    view.dispatch(state.tr.setSelection(TextSelection.create(doc, to + 1)).scrollIntoView());
    return true;
  }
  if (action === 'delete') return commit(view, state.tr.delete(from - 1, to + 1));
  if (action !== 'wrap') return false;
  const tr = state.tr;
  if (empty) tr.insertText(key + pairs[key]);
  else {
    // Insert only at the edges so that mixed marks and selection direction survive.
    const shared = pos => pos.nodeBefore?.marks.filter(mark => mark.isInSet(pos.nodeAfter?.marks ?? []));
    tr.insert(to, state.schema.text(pairs[key], shared($to)));
    tr.insert(from, state.schema.text(key, shared($from)));
  }
  tr.setSelection(TextSelection.create(tr.doc, anchor + 1, head + 1));
  return commit(view, tr);
}

export function indentLines(value, start, end, outdent) {
  const from = start ? value.lastIndexOf('\n', start - 1) + 1 : 0;
  const last = value.indexOf('\n', Math.max(start, end - 1));
  const to = last < 0 ? value.length : last;
  let offset = from, a = start, b = end;
  const text = value.slice(from, to).split('\n').map(line => {
    const next = outdent ? line.replace(/^(?:\t| {1,2})/, '') : line ? '  ' + line : line;
    const delta = next.length - line.length;
    if (start >= offset) a += Math.max(delta, offset - start);
    if (end >= offset) b += Math.max(delta, offset - end);
    offset += line.length + 1;
    return next;
  }).join('\n');
  return { from, to, text, start: a, end: b };
}

export function sourceKey(field, event) {
  if (!plainKey(event)) return;
  const { value, selectionStart: start, selectionEnd: end, selectionDirection } = field;
  const { key } = event;
  function replace(from, to, text, a, b) {
    event.preventDefault();
    if (text === value.slice(from, to)) return;
    field.setSelectionRange(from, to);
    // Preserve WebKit's native undo stack and the normal source input handler.
    if (document.execCommand('insertText', false, text)) field.setSelectionRange(a, b, selectionDirection);
    else field.setSelectionRange(start, end, selectionDirection);
  }
  if (key === 'Tab') {
    if (!event.shiftKey && start === end) return replace(start, end, '  ', start + 2, end + 2);
    const edit = indentLines(value, start, end, event.shiftKey);
    return replace(edit.from, edit.to, edit.text, edit.start, edit.end);
  }
  const action = pairAction(key, value[start - 1], value[end], start !== end);
  if (action === 'skip') {
    event.preventDefault();
    field.setSelectionRange(end + 1, end + 1);
  } else if (action === 'delete') replace(start - 1, end + 1, '', start - 1, start - 1);
  else if (action === 'wrap' && !value.slice(start, end).includes('\n')) {
    replace(start, end, key + value.slice(start, end) + pairs[key], start + 1, end + 1);
  }
}
