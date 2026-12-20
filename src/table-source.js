import { markdownTable } from 'markdown-table';

// Use parser positions, not splitting on pipes or serializing inline content.
// This preserves escapes, code spans, entities and the spelling of link targets.
function tableCells(text, table) {
  return table.children.map(row => {
    if (row.children.length !== table.align.length) throw Error('表格各行列数不一致，请先核对缺少或多出的单元格');
    return row.children.map(cell => {
      const { children } = cell;
      return children.length ? text.slice(children[0].position.start.offset, children.at(-1).position.end.offset) : '';
    });
  });
}

export function formatSourceTable(text, start, end, parse) {
  const node = parse(text).children.find(n => n.type === 'table' && n.position.start.offset <= start && n.position.end.offset >= end);
  if (!node || node.position.start.column !== 1) throw Error('请把光标或选区放在同一张顶层表格内');
  const from = node.position.start.offset, to = node.position.end.offset;
  const cells = tableCells(text, node);
  const value = markdownTable(cells, { align: node.align });
  const next = text.slice(0, from) + value + text.slice(to);
  const check = parse(next).children.find(n => n.type === 'table' && n.position.start.offset === from);
  if (check?.position.end.offset !== from + value.length ||
      JSON.stringify(node.align) !== JSON.stringify(check.align) ||
      JSON.stringify(cells) !== JSON.stringify(tableCells(next, check)) ||
      value.split('\n').length !== text.slice(from, to).split('\n').length) {
    throw Error('格式化会改变单元格或对齐，已保留原表');
  }
  return { from, to, value, start: from, end: from + value.length };
}
