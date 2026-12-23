import { indentCodeLines, isMathBlock, safeFence } from './fenced-code.js';
import { Selection, TextSelection, NodeSelection } from '@milkdown/kit/prose/state';
import { addRowWithAlignment, createTable } from '@milkdown/kit/preset/gfm';
import { findTable, isInTable, selectedRect, moveTableRow, moveTableColumn } from '@milkdown/kit/prose/tables';

export function inOneTable(state) {
  const { $from, $to } = state.selection;
  const table = findTable($from);
  return table != null && table.pos === findTable($to)?.pos;
}

export function addBodyRow(ctx, before) {
  return (state, dispatch) => {
    if (!isInTable(state)) return false;
    const rect = selectedRect(state), row = before ? rect.top : rect.bottom;
    if (row === 0) return false;
    if (dispatch) dispatch(addRowWithAlignment(ctx, state.tr, rect, row));
    return true;
  };
}

export function moveTableLine(row, delta) {
  return (state, dispatch) => {
    if (!isInTable(state)) return false;
    const rect = selectedRect(state);
    const from = row ? rect.top : rect.left, to = from + delta;
    const end = row ? rect.bottom : rect.right, limit = row ? rect.map.height : rect.map.width;
    if (end !== from + 1 || to < 0 || to >= limit || (row && (from === 0 || to === 0))) return false;
    const command = row ? moveTableRow : moveTableColumn;
    return command({ from, to })(state, dispatch);
  };
}

export function insertSizedTable(ctx, state, rows, columns) {
  if (!Number.isInteger(rows) || rows < 2 || rows > 100 || !Number.isInteger(columns) || columns < 1 || columns > 32) {
    throw Error('请输入 2–100 行（含表头）和 1–32 列');
  }
  const { $from, $to } = state.selection;
  if (!$from.sameParent($to) || !$from.parent.isTextblock || $from.parent.type.spec.code || isInTable(state)) {
    throw Error('请先将光标放在表格外的正文段落');
  }
  const parent = $from.node(-1), empty = !$from.parent.content.size;
  const index = $from.index(-1);
  if (!parent.canReplaceWith(index + (empty ? 0 : 1), index + 1, state.schema.nodes.table)) {
    throw Error('当前位置不能插入表格');
  }
  const start = empty ? $from.before() : $from.after();
  const tr = state.tr.replaceWith(start, $from.after(), createTable(ctx, rows, columns));
  return tr.setSelection(Selection.findFrom(tr.doc.resolve(start + 1), 1, true)).scrollIntoView();
}

export function currentCodeBlock(state) {
  const { $from, $to } = state.selection;
  if ($from.sameParent($to) && $from.parent.type.name === 'code_block') return { node: $from.parent, pos: $from.before() };
  if (state.selection.node?.type.name === 'code_block') return { node: state.selection.node, pos: state.selection.from };
  return null;
}

export function indentCode(whole, remove) {
  return (state, dispatch) => {
    const block = currentCodeBlock(state);
    if (!block) return false;
    const { node, pos } = block, start = pos + 1, text = node.textContent;
    const { from, to, anchor, head } = state.selection;
    const result = indentCodeLines({ body: text, bodyStart: start, bodyEnd: start + text.length }, from, to, whole, remove);
    const body = result.value;
    if (body === text) return false;
    const tr = state.tr.insertText(body, start, start + text.length);
    tr.setSelection(state.selection.node ? NodeSelection.create(tr.doc, pos) : TextSelection.create(tr.doc, anchor > head ? result.end : result.start, anchor > head ? result.start : result.end));
    dispatch?.(tr.scrollIntoView()); return true;
  };
}

export function editCode(state, language, body, marker, meta) {
  const block = currentCodeBlock(state);
  if (!block) throw Error('请先将光标放在代码块中');
  if (/\s/u.test(language)) throw Error('语言标记须为单个名称，例如 js、c++ 或 objective-c');
  const { node, pos } = block;
  const attrs = { ...node.attrs, language };
  if (attrs.fence) {
    const char = marker || attrs.fence[0];
    attrs.meta = meta ?? attrs.meta;
    attrs.fenced = !isMathBlock(node.attrs) || !isMathBlock(attrs) || char !== attrs.fence[0];
    if (!language && attrs.meta) throw Error('请先填写语言，或移除附加信息');
    if (/[\r\n]/.test(attrs.meta) || (char === '`' && (language + attrs.meta).includes('`'))) {
      throw Error('反引号围栏的信息行不能包含反引号或换行');
    }
    if (char === '~' && language.startsWith('~') && !attrs.gap) attrs.gap = ' ';
    attrs.fence = safeFence(char.repeat(attrs.fence.length), body);
  }
  const updated = node.type.create(attrs, body ? state.schema.text(body) : null, node.marks);
  if (updated.eq(node)) return null;
  const tr = state.tr.replaceWith(pos, pos + node.nodeSize, updated);
  const caret = Math.max(pos + 1, Math.min(state.selection.from, pos + 1 + body.length));
  return tr.setSelection(TextSelection.create(tr.doc, caret));
}
