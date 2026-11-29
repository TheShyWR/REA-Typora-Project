// Run matching in a disposable worker. Offsets use the same UTF-16 units as
// textarea selections and ProseMirror text positions.
const words = new Intl.Segmenter('zh', { granularity: 'word' });

export function regexMatches(runs, query, caseSensitive, wholeWord) {
  const expression = new RegExp(query, caseSensitive ? 'gmu' : 'gimu');
  const matches = [];
  let captureSize = 0;
  for (const { text, start } of runs) {
    let boundaries;
    expression.lastIndex = 0;
    for (let hit; (hit = expression.exec(text));) {
      const from = hit.index, to = expression.lastIndex;
      if (wholeWord && !boundaries) {
        boundaries = new Set([text.length]);
        for (const segment of words.segment(text)) boundaries.add(segment.index);
      }
      if (from === to || (boundaries && (!boundaries.has(from) || !boundaries.has(to)))) {
        expression.lastIndex = from + (text.codePointAt(from) > 0xffff ? 2 : 1);
        if (boundaries && (!boundaries.has(from) || !boundaries.has(to))) continue;
      }
      for (const group of hit) captureSize += 1 + (group?.length || 0);
      if (matches.length >= 10000 || captureSize > 4 * 1024 * 1024) throw new Error('匹配过多，请缩小查询范围');
      matches.push({ from: start + from, to: start + to, groups: Array.from(hit) });
    }
  }
  return matches;
}

export function regexEdits(matches, template) {
  const parts = template.match(/[^$]+|\$\$|\$\d+|\$/g) || [];
  const groups = matches[0].groups.length;
  const tokens = parts.map(part => {
    if (part === '$$') return '$';
    if (!part.startsWith('$')) return part;
    if (!/^\$\d{1,2}$/.test(part) || Number(part.slice(1)) >= groups) {
      throw new Error('替换模板无效，请使用 $0、已有的 $1–$99 或 $$');
    }
    return Number(part.slice(1));
  });
  let size = 0;
  return matches.map(match => {
    let value = '';
    for (const token of tokens) {
      const piece = typeof token === 'string' ? token : match.groups[token] || '';
      size += piece.length;
      if (size > 4 * 1024 * 1024) throw new Error('替换结果过大，请缩小范围');
      value += piece;
    }
    return { ...match, value };
  });
}
