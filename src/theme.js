// Treat theme files as color data. Never insert user CSS into a document.
export const palettes = {
  sage: { name: '素纸', paper: '#faf9f6', ink: '#30342f', accent: '#52684c' },
  wheat: { name: '麦田', paper: '#f9f1df', ink: '#3f3329', accent: '#8a4827' },
  mist: { name: '海盐', paper: '#f2f7fa', ink: '#263746', accent: '#216484' },
  pine: { name: '松夜', paper: '#20241f', ink: '#d9dfd5', accent: '#a6c09b' },
  ocean: { name: '夜航', paper: '#192431', ink: '#dee8f3', accent: '#89c6ee' },
  graphite: { name: '墨灰', paper: '#242329', ink: '#ebe8f0', accent: '#cab2ef' }
};

export const paletteNames = { light: ['sage','wheat','mist'], dark: ['pine','ocean','graphite'] };

const properties = {
  ':root': { '--rea-paper':'paper', '--rea-ink':'ink', '--rea-accent':'accent',
    '--bg-color':'paper', '--text-color':'ink', '--primary-color':'accent' },
  body: { 'background-color':'paper', color:'ink' },
  '#write': { 'background-color':'paper', color:'ink' },
  a: { color:'accent' },
  '#write a': { color:'accent' }
};

export function themeColors(css) {
  if (!css.trim()) return {};
  const colors = {};
  let rest = css.replace(/\/\*[\s\S]*?\*\//g, ' ').trim();
  while (rest) {
    const block = /^([^{}]+)\{([^{}]*)\}/.exec(rest);
    const selector = block?.[1].trim().replace(/\s+/g, ' ');
    if (!Object.hasOwn(properties, selector)) throw Error('仅支持 :root、body、#write、a 和 #write a 配色规则');
    for (const declaration of block[2].split(';').map(s => s.trim()).filter(Boolean)) {
      const m = /^([a-z-]+)\s*:\s*(#[a-f\d]{6})$/i.exec(declaration);
      const key = m && properties[selector][m[1].toLowerCase()];
      if (typeof key !== 'string') throw Error('仅支持纸张、文字和链接的六位十六进制颜色');
      colors[key] = m[2];
    }
    rest = rest.slice(block[0].length).trim();
  }
  if (!Object.keys(colors).length) throw Error('未找到主题颜色');
  return colors;
}

function luminance(hex) {
  const channels = hex.slice(1).match(/../g).map(pair => {
    const c = parseInt(pair, 16) / 255;
    return c <= 0.04045 ? c / 12.92 : ((c + 0.055) / 1.055) ** 2.4;
  });
  return 0.2126 * channels[0] + 0.7152 * channels[1] + 0.0722 * channels[2];
}

export function customPalette(mode, css) {
  if (!css.trim()) throw Error('请填写或导入主题颜色');
  if (new TextEncoder().encode(css).length > 4096) throw Error('主题文件不能超过 4 KiB');
  const colors = { ...palettes[paletteNames[mode][0]], ...themeColors(css), name:'自定义' };
  const paper = luminance(colors.paper);
  for (const key of ['ink','accent']) {
    const foreground = luminance(colors[key]);
    const ratio = (Math.max(paper, foreground) + 0.05) / (Math.min(paper, foreground) + 0.05);
    if (ratio < 4.5) throw Error((key === 'ink' ? '正文' : '链接') + '与纸张对比度不足，请调整颜色（至少 4.5:1）');
  }
  return colors;
}

export function paletteFor(settings, mode) {
  const key = settings[mode + 'Palette'];
  if (key === 'custom') return customPalette(mode, mode === 'light' ? settings.themeCSS : settings.darkThemeCSS);
  return palettes[paletteNames[mode].includes(key) ? key : paletteNames[mode][0]];
}

export function paletteCSS({ paper, ink, accent }) {
  return ':root {\n  --rea-paper: ' + paper + ';\n  --rea-ink: ' + ink + ';\n  --rea-accent: ' + accent + ';\n}\n';
}
