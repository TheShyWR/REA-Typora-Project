import { addRowAfter, addColumnAfter, addColumnBefore, deleteRow, deleteColumn, deleteTable, selectedRect } from '@milkdown/kit/prose/tables';
import { addBodyRow, moveTableLine, indentCode } from './block-tools.js';
import { setBlockType, toggleMark, wrapIn, lift } from '@milkdown/kit/prose/commands';
import { wrapInList, sinkListItem, liftListItem } from '@milkdown/kit/prose/schema-list';
import { closeHistory } from '@milkdown/kit/prose/history';

function alignTableColumn(alignment) {
  return (state, dispatch) => {
    const { $from } = state.selection;
    let depth = $from.depth;
    while (depth > 0 && $from.node(depth).type.name !== 'table') depth--;
    if (!depth) return false;
    const { table, left, right } = selectedRect(state), tr = state.tr;
    table.forEach((row, rowOffset) => {
      row.forEach((cell, cellOffset, index) => {
        if (index >= left && index < right) tr.setNodeMarkup($from.start(depth) + rowOffset + 1 + cellOffset, undefined, { ...cell.attrs, alignment });
      });
    });
    dispatch?.(tr); return true;
  };
}

function listRange(selection, itemType) {
  return selection.$from.blockRange(selection.$to, node => node.firstChild?.type === itemType);
}

function setList(type, tasks) {
  return (state, dispatch) => {
    const itemType = state.schema.nodes.list_item;
    let tr = state.tr;
    let range = listRange(tr.selection, itemType);
    if (!range) {
      if (!wrapInList(type)(state, wrapped => { tr = wrapped; })) return false;
      range = listRange(tr.selection, itemType);
    } else if (range.parent.type !== type) {
      tr.setNodeMarkup(range.$from.before(range.depth), type);
      range.parent.forEach((item, offset, index) => {
        const ordered = type.name === 'ordered_list';
        tr.setNodeMarkup(range.$from.start(range.depth) + offset, undefined, {
          ...item.attrs, listType: ordered ? 'ordered' : 'bullet', label: ordered ? `${index + 1}.` : '•',
        });
      });
    }
    if (!range) return false;
    const selected = [];
    let pos = range.start;
    for (let i = range.startIndex; i < range.endIndex; i++) {
      const item = range.parent.child(i);
      selected.push({ item, pos }); pos += item.nodeSize;
    }
    const checked = tasks && !selected.every(({ item }) => item.attrs.checked != null) ? false : null;
    // Keep item metadata aligned with its actual list wrapper for Markdown output.
    const ordered = type.name === 'ordered_list';
    for (const [index, { item, pos }] of selected.entries()) {
      tr.setNodeMarkup(pos, undefined, {
        ...item.attrs, checked: checked === false ? (item.attrs.checked ?? false) : null,
        listType: ordered ? 'ordered' : 'bullet', label: ordered ? `${range.startIndex + index + 1}.` : '•',
      });
    }
    dispatch?.(tr.scrollIntoView());
    return true;
  };
}

function inlineCode(state, dispatch) {
  const mark = state.schema.marks.inlineCode;
  if (state.selection.empty) {
    if (!state.selection.$from.parent.type.allowsMarkType(mark)) return false;
    const current = state.storedMarks || state.selection.$from.marks();
    const next = mark.isInSet(current) ? current.filter(item => item.type !== mark) : [mark.create()];
    dispatch?.(state.tr.setStoredMarks(next));
    return true;
  }
  const { from, to } = state.selection;
  if (state.doc.rangeHasMark(from, to, mark)) return toggleMark(mark)(state, dispatch);
  const tr = state.tr;
  for (const other of Object.values(state.schema.marks)) tr.removeMark(from, to, other);
  tr.addMark(from, to, mark.create());
  dispatch?.(tr.scrollIntoView());
  return true;
}

function clearInlineStyles(state, dispatch) {
  const { from, to, empty, $from } = state.selection;
  const types = ['strong','emphasis','strike_through','inlineCode','underline','highlight','superscript','subscript']
    .map(name => state.schema.marks[name]).filter(Boolean);
  const tr = state.tr;
  if (empty) {
    const current = state.storedMarks ?? $from.marks();
    const keep = current.filter(mark => !types.includes(mark.type));
    if (keep.length === current.length) return false;
    tr.setStoredMarks(keep);
  } else {
    for (const type of types) tr.removeMark(from, to, type);
    if (!tr.docChanged) return false;
  }
  dispatch?.(tr);
  return true;
}

export function formattingCommand(kind, schema, ctx, syntax = {}) {
  const { nodes, marks } = schema;
  const style = name => (state, dispatch) => {
    const { from, to } = state.selection;
    const shorthand = !!syntax[name] && (name === 'highlight' || !/\s/.test(state.doc.textBetween(from, to, '\n')));
    return toggleMark(marks[name], { shorthand })(state, dispatch);
  };
  const heading = /^formatHeading([1-6])$/.exec(kind);
  if (heading) return setBlockType(nodes.heading, { level: Number(heading[1]) });
  const commands = {
    formatTableRow: () => ctx ? addBodyRow(ctx, false) : addRowAfter,
    formatTableRowBefore: () => addBodyRow(ctx, true),
    formatTableColumnBefore: () => addColumnBefore,
    formatTableUp: () => moveTableLine(true, -1),
    formatTableDown: () => moveTableLine(true, 1),
    formatTableMoveLeft: () => moveTableLine(false, -1),
    formatTableMoveRight: () => moveTableLine(false, 1),
    formatTableDelete: () => deleteTable,
    formatCodeIndent: () => indentCode(false, false),
    formatCodeOutdent: () => indentCode(false, true),
    formatCodeIndentAll: () => indentCode(true, false),
    formatCodeOutdentAll: () => indentCode(true, true),
    formatTableColumn: () => addColumnAfter,
    formatTableDeleteRow: () => deleteRow,
    formatTableDeleteColumn: () => deleteColumn,
    formatTableLeft: () => alignTableColumn('left'),
    formatTableCenter: () => alignTableColumn('center'),
    formatTableRight: () => alignTableColumn('right'),
    formatUnderline: () => toggleMark(marks.underline),
    formatHighlight: () => style('highlight'),
    formatSuperscript: () => style('superscript'),
    formatSubscript: () => style('subscript'),
    formatClear: () => clearInlineStyles,
    formatBold: () => toggleMark(marks.strong),
    formatItalic: () => toggleMark(marks.emphasis),
    formatStrike: () => toggleMark(marks.strike_through),
    formatInlineCode: () => inlineCode,
    formatParagraph: () => setBlockType(nodes.paragraph),
    formatCodeBlock: () => setBlockType(nodes.code_block, { language: '' }),
    formatQuote: () => wrapIn(nodes.blockquote),
    formatBulletList: () => setList(nodes.bullet_list, false),
    formatOrderedList: () => setList(nodes.ordered_list, false),
    formatTaskList: () => setList(nodes.bullet_list, true),
    formatIndent: () => sinkListItem(nodes.list_item),
    formatOutdent: () => (state, dispatch, view) => liftListItem(nodes.list_item)(state, dispatch, view) || lift(state, dispatch),
  };
  return commands[kind]?.();
}

export function runFormatting(view, kind, ctx, syntax) {
  if (view.composing) return false;
  const { state } = view;
  const { from, to, $from } = state.selection;
  let metadata = $from.parent.type.name === 'front_matter';
  state.doc.nodesBetween(from, to, node => { if (node.type.name === 'front_matter') metadata = true; });
  if (metadata) return false;
  const command = formattingCommand(kind, state.schema, ctx, syntax);
  if (!command) return false;
  const applied = command(state, tr => view.dispatch(closeHistory(tr)), view);
  if (applied) {
    view.dispatch(closeHistory(view.state.tr).setMeta('addToHistory', false));
    view.focus();
  }
  return applied;
}
