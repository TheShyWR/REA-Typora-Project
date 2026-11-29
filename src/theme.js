// The theme editor accepts color declarations only. No browser stylesheet is inserted.
export function themeColors(css) {
  if (!css.trim()) return {};
  const block = /^\s*:root\s*\{([^{}]*)\}\s*$/.exec(css);
  if (!block) throw Error('主题 CSS 需要一个 :root { … } 规则');
  const colors = {};
  for (const declaration of block[1].split(';').map(s => s.trim()).filter(Boolean)) {
    const m = /^--rea-(paper|ink|accent)\s*:\s*(#[a-f\d]{6})$/i.exec(declaration);
    if (!m) throw Error('仅支持 --rea-paper、--rea-ink、--rea-accent 和六位十六进制颜色');
    colors[m[1].toLowerCase()] = m[2];
  }
  return colors;
}
