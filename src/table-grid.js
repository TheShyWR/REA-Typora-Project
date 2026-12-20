import { $node, $remark } from '@milkdown/kit/utils';
import { TextSelection } from '@milkdown/kit/prose/state';
import { CellSelection, TableMap, cellAround, inSameTable, selectedRect } from '@milkdown/kit/prose/tables';
import { literalContent, plainSelection } from './selection-clipboard.js';

// Milkdown folds a lone <br> into a blank paragraph before our inline
// parser runs. Recover it only from an exact, positioned GFM cell.
export const cellBreakRemark = $remark('reaCellBreak', () => () => (tree, file) => {
  const text = String(file);
  function visit(node) {
    if (node.type === 'tableCell' && !node.children.length && node.position) {
      const { start, end } = node.position;
      const match = /^\|?[ \t]*(<br(?: ?\/)?>)[ \t]*\|?$/.exec(text.slice(start.offset, end.offset));
      if (match) node.children.push({ type: 'cellBreak', value: match[1] });
    }
    node.children?.forEach(visit);
  }
  visit(tree);
});

export const cellBreak = $node('cell_break', () => ({
  inline: true, group: 'inline', selectable: false, attrs: { spelling: { default: '<br />' } },
  leafText: () => '\n', toDOM: () => ['br'],
  parseMarkdown: { match: node => node.type === 'cellBreak', runner(state, node, type) {
    state.addNode(type, { spelling: node.value });
  } },
  toMarkdown: { match: node => node.type.name === 'cell_break', runner(state, node) {
    state.addNode('html', undefined, node.attrs.spelling);
  } }
}));

// Spreadsheet text can contain escaped quotes and embedded newlines. A
// terminal newline ends the last record, while a terminal tab adds a cell.
export function parseGrid(input) {
  const text = input.replace(/\r\n?/g, '\n'), rows = [];
  let row = [], value = '', quoted = false, closed = false;
  for (let i = 0; i <= text.length; i++) {
    const c = text[i];
    if (quoted) {
      if (c === '"' && text[i + 1] === '"') { value += '"'; i++; }
      else if (c === '"') { quoted = false; closed = true; }
      else if (c == null) throw Error('剪贴板中的引号未闭合');
      else value += c;
    } else if (c === '\t' || c === '\n' || c == null) {
      if (c == null && i && text[i - 1] === '\n') break;
      row.push(value); value = ''; closed = false;
      if (row.length > 32 || rows.length >= 100) throw Error('粘贴区域最多 100 行、32 列');
      if (c !== '\t') {
        if (rows.length && row.length !== rows[0].length) throw Error('剪贴板各行列数不一致，请先核对空单元格');
        rows.push(row); row = [];
      }
    } else if (closed) throw Error('剪贴板中的引号后有多余字符');
    else if (c === '"' && !value) quoted = true;
    else value += c;
  }
  return rows;
}

function cellPosition(rect, row, col) {
  return rect.tableStart + rect.map.map[row * rect.map.width + col];
}

// Put the caret in the pressed cell before the table view schedules a
// delayed node selection. ProseMirror's native drag can then track the grid.
export function startCellDrag(view, event) {
  if (event.button || event.ctrlKey || event.metaKey || event.altKey || event.defaultPrevented ||
      !event.target.closest('td,th') || event.target.closest('button,input,.rea-inline-marker')) return;
  const hit = view.posAtCoords({ left: event.clientX, top: event.clientY });
  if (!hit) return;
  const { state } = view, pos = state.doc.resolve(hit.pos), cell = cellAround(pos);
  if (!cell || !pos.parent.inlineContent) return;
  const anchor = state.selection.$anchorCell ?? cellAround(state.selection.$anchor);
  if (event.shiftKey) {
    if (!anchor || !inSameTable(anchor, cell) || anchor.pos === cell.pos) return;
    event.preventDefault(); event.stopPropagation();
    view.dispatch(state.tr.setSelection(new CellSelection(anchor, cell)));
    view.focus();
  } else if (state.selection.$anchorCell || anchor?.pos !== cell.pos) {
    view.dispatch(state.tr.setSelection(TextSelection.create(state.doc, pos.pos)));
  }
}

export function selectCells(state, kind) {
  const rect = selectedRect(state);
  const horizontal = kind === 'Row' || kind === 'All', vertical = kind === 'Column' || kind === 'All';
  const from = cellPosition(rect, vertical ? 0 : rect.top, horizontal ? 0 : rect.left);
  const to = cellPosition(rect, vertical ? rect.map.height - 1 : rect.bottom - 1, horizontal ? rect.map.width - 1 : rect.right - 1);
  return state.tr.setSelection(CellSelection.create(state.doc, from, to));
}

export function gridText(state) {
  const { table, left, top, right, bottom } = selectedRect(state), lines = [];
  for (let r = top; r < bottom; r++) {
    const row = [];
    for (let c = left; c < right; c++) {
      const text = plainSelection(table.child(r).child(c));
      const quote = /["\t\n]/.test(text) || (!text && right === left + 1);
      row.push(quote ? '"' + text.replaceAll('"', '""') + '"' : text);
    }
    lines.push(row.join('\t'));
  }
  return lines.join('\n');
}

function cellContent(schema, text, syntax) {
  const parts = [];
  text.split('\n').forEach((line, i) => {
    if (i) parts.push(schema.nodes.cell_break.create());
    literalContent(schema, line, syntax).forEach(child => parts.push(child));
  });
  return parts;
}

export function pasteCellText(state, text, syntax) {
  return state.tr.replaceWith(state.selection.from, state.selection.to, cellContent(state.schema, text.replace(/\r\n?/g, '\n'), syntax));
}

export function fillCells(state, matrix, syntax) {
  const { schema } = state, { table, tableStart, map, left, top, right, bottom } = selectedRect(state);
  const fill = matrix.length === 1 && matrix[0].length === 1;
  const w = fill ? right - left : matrix[0].length, h = fill ? bottom - top : matrix.length;
  if ((right - left > 1 || bottom - top > 1) && (w !== right - left || h !== bottom - top)) {
    throw Error('粘贴尺寸与选区不一致，请选择相同大小的区域或一个起点');
  }
  if (left + w > 32 || top + h > 100) throw Error('粘贴后表格不能超过 100 行、32 列');
  const rows = [];
  for (let r = 0; r < Math.max(map.height, top + h); r++) {
    const row = table.maybeChild(r), cells = [];
    for (let c = 0; c < Math.max(map.width, left + w); c++) {
      const cell = row?.maybeChild(c);
      const type = r ? schema.nodes.table_cell : schema.nodes.table_header;
      const attrs = cell?.attrs ?? table.firstChild.maybeChild(c)?.attrs;
      if (r >= top && r < top + h && c >= left && c < left + w) {
        const value = fill ? matrix[0][0] : matrix[r - top][c - left];
        cells.push(type.create(attrs, schema.nodes.paragraph.create(null, cellContent(schema, value, syntax))));
      } else cells.push(cell ?? type.createAndFill(attrs));
    }
    rows.push((r ? schema.nodes.table_row : schema.nodes.table_header_row).create(null, cells));
  }
  const updated = schema.nodes.table.create(null, rows);
  const tr = state.tr.replaceWith(tableStart - 1, tableStart - 1 + table.nodeSize, updated);
  const rect = { map: TableMap.get(updated), tableStart };
  return tr.setSelection(CellSelection.create(tr.doc, cellPosition(rect, top, left), cellPosition(rect, top + h - 1, left + w - 1)));
}

export function tableKey(state, event) {
  if (event.metaKey || event.ctrlKey || event.isComposing || event.keyCode === 229) return;
  const { selection, schema } = state;
  const grid = selection instanceof CellSelection;
  const key = event.key;
  const arrows = { ArrowLeft: [0,-1], ArrowRight: [0,1], ArrowUp: [-1,0], ArrowDown: [1,0] };
  if (event.shiftKey && (event.altKey || grid) && arrows[key]) {
    const rect = selectedRect(state);
    const { tableStart, map } = rect;
    const anchor = grid ? selection.$anchorCell.pos : cellPosition(rect, rect.top, rect.left);
    const head = grid ? map.findCell(selection.$headCell.pos - tableStart) : rect;
    const [dr, dc] = arrows[key], r = head.top + dr, c = head.left + dc;
    if (r < 0 || c < 0 || r >= map.height || c >= map.width) return state.tr;
    return state.tr.setSelection(CellSelection.create(state.doc, anchor, cellPosition(rect, r, c)));
  }
  if (event.altKey) return;
  if (grid && (key === 'Backspace' || key === 'Delete')) return fillCells(state, [['']], {});
  if (grid && key === 'Escape') return state.tr.setSelection(TextSelection.create(state.doc, selection.$headCell.pos + 2));
  if (key !== 'Tab' && key !== 'Enter') return;
  if (key === 'Enter' && event.shiftKey) {
    if (!grid && selection.$from.sameParent(selection.$to)) return state.tr.replaceSelectionWith(schema.nodes.cell_break.create(), false);
    return;
  }
  const rect = selectedRect(state), { map, tableStart, table } = rect;
  const head = grid ? map.findCell(selection.$headCell.pos - tableStart) : rect;
  let r = head.top, c = head.left;
  if (key === 'Enter') r++;
  else {
    c += event.shiftKey ? -1 : 1;
    if (c === map.width) { r++; c = 0; }
    if (c < 0) { r--; c = map.width - 1; }
  }
  const tr = state.tr;
  if (r < 0) return tr;
  if (r === map.height) {
    if (r >= 100) throw Error('表格已达到 100 行');
    const cells = [];
    table.firstChild.forEach(cell => cells.push(schema.nodes.table_cell.createAndFill(cell.attrs)));
    tr.insert(tableStart + table.content.size, schema.nodes.table_row.create(null, cells));
    rect.map = TableMap.get(tr.doc.nodeAt(tableStart - 1));
  }
  const pos = cellPosition(rect, r, c);
  return tr.setSelection(TextSelection.create(tr.doc, pos + 2, pos + tr.doc.nodeAt(pos).nodeSize - 2));
}

export function gridMarkdownDoc(state) {
  const { table, left, top, right, bottom } = selectedRect(state);
  const { table_header_row, table_header } = state.schema.nodes;
  const rows = [];
  for (let r = top; r < bottom; r++) {
    const row = table.child(r), cells = [];
    for (let c = left; c < right; c++) {
      const cell = row.child(c);
      cells.push(r === top ? table_header.create(cell.attrs, cell.content) : cell);
    }
    rows.push((r === top ? table_header_row : row.type).create(null, cells));
  }
  return state.doc.type.create(null, table.type.create(null, rows));
}
