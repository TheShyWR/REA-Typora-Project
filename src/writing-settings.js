export const defaultWritingSettings = { theme: 'light', lightPalette: 'sage', darkPalette: 'pine', darkThemeCSS: '', fontFamily: 'system', sourceFont: 'mono', zoom: 100, focus: false, highlight: false, superscript: false, subscript: false, fontSize: 16, lineHeight: 1.9, contentWidth: 900, typewriter: false, themeCSS: '', paper: 'system', pdfHeader: false, pdfFooter: false };
export function createWritingSettings({ read, write, apply, report }) {
  let value = { ...defaultWritingSettings }, saving = false, generation = 0;
  return {
    get value() { return value; },
    async load() {
      const request = ++generation;
      try {
        const saved = await read();
        if (request !== generation) return;
        value = { ...defaultWritingSettings, ...saved };
      }
      catch (error) { report('读取写作设置失败：' + error.message); }
      apply(value);
    },
    async change(patch) {
      if (saving) { report('写作设置正在保存，请稍后再试'); return false; }
      saving = true;
      const request = ++generation;
      try {
        const saved = await write({ ...value, ...patch }, patch);
        if (request === generation) { value = { ...defaultWritingSettings, ...saved }; apply(value); }
        return true;
      } catch (error) { report('保存写作设置失败：' + error.message); return false; }
      finally { saving = false; }
    }
  };
}
