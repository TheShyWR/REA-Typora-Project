// WebKit updates the textarea selection without scrolling it into view.
// Measure the wrapped prefix using the same width and typography as the editor.
export function sourceLineCenter(source, from) {
  const style = getComputedStyle(source);
  const measure = document.createElement('textarea');
  measure.style.cssText = 'position:fixed;visibility:hidden;height:0;min-height:0;border:0;overflow:hidden;box-sizing:border-box;';
  measure.style.width = source.clientWidth + 'px';
  measure.style.font = style.font;
  measure.style.lineHeight = style.lineHeight;
  measure.style.padding = style.padding;
  measure.style.letterSpacing = style.letterSpacing;
  measure.style.tabSize = style.tabSize;
  measure.value = source.value.slice(0, from) + '\u200b';
  source.after(measure);
  const lineBottom = measure.scrollHeight - parseFloat(style.paddingBottom);
  measure.remove();
  return lineBottom - parseFloat(style.lineHeight) / 2;
}

export function sourceLineRange(text, line) {
  const lines = text.split('\n');
  if (!Number.isInteger(line) || line < 1 || line > lines.length) throw new Error('无效的源码行号');
  let from = 0;
  for (let i = 0; i < line - 1; i++) from += lines[i].length + 1;
  return { from, to: from + lines[line - 1].length };
}
