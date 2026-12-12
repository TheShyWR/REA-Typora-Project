import { paletteNames, palettes, customPalette, paletteFor, paletteCSS } from './theme.js';

const $ = id => document.getElementById(id);
const cssKey = mode => mode === 'light' ? 'themeCSS' : 'darkThemeCSS';
const labels = { light: '浅色', dark: '深色' };

function sample(element, colors) {
  element.style.backgroundColor = colors.paper;
  element.style.color = colors.ink;
  const title = document.createElement('strong'), link = document.createElement('span');
  title.textContent = 'Aa  窗边的午后';
  link.textContent = '示例链接';
  link.style.color = colors.accent;
  element.replaceChildren(title, link);
}

export function showPalettes(value, active) {
  let current;
  for (const mode of Object.keys(labels)) {
    const select = $('pref-' + mode + 'Palette');
    select.querySelector('[value="custom"]').disabled = !value[cssKey(mode)];
    let colors;
    try { colors = paletteFor(value, mode); }
    catch (error) {
      colors = palettes[paletteNames[mode][0]];
      $('settings-status').textContent = labels[mode] + '主题已回退：' + error.message;
    }
    sample($('preview-' + mode), colors);
    if (mode === active) current = colors;
  }
  return current;
}

export function setupThemeEditor(settings, api) {
  const dialog = $('preferences'), editor = $('theme-editor'), input = $('pref-themeCSS'), status = $('theme-status'), apply = $('apply-theme');
  let mode, original, choice, returnToSettings;
  function preview() {
    try {
      sample($('theme-sample'), customPalette(mode, input.value));
      status.textContent = ''; apply.disabled = false;
    } catch (error) {
      status.textContent = error.message; apply.disabled = true;
    }
  }
  function open(slot, css) {
    mode = slot;
    original = settings.value[cssKey(mode)];
    choice = settings.value[mode + 'Palette'];
    $('theme-title').textContent = '自定义' + labels[mode] + '主题';
    input.value = css ?? (original || paletteCSS(paletteFor(settings.value, mode)));
    sample($('theme-sample'), palettes[paletteNames[mode][0]]);
    returnToSettings = dialog.open;
    $('writing-panel').hidden = true;
    editor.hidden = false;
    dialog.setAttribute('aria-labelledby', 'theme-title');
    preview();
    if (!dialog.open) dialog.showModal();
    $('theme-title').focus();
  }
  function finish() {
    editor.hidden = true;
    $('writing-panel').hidden = false;
    dialog.setAttribute('aria-labelledby', 'preferences-title');
    if (returnToSettings) $('edit-' + mode).focus();
    else dialog.close();
  }
  dialog.oncancel = event => {
    if (!editor.hidden) { event.preventDefault(); finish(); }
  };
  for (const slot of Object.keys(labels)) {
    const select = $('pref-' + slot + 'Palette');
    for (const key of paletteNames[slot]) select.add(new Option(palettes[key].name, key));
    select.add(new Option('自定义', 'custom'));
    $('edit-' + slot).onclick = () => open(slot);
  }
  input.oninput = preview;
  $('read-theme').onclick = async () => {
    try {
      const css = await api.importTheme();
      if (css != null) { input.value = css; preview(); }
    } catch (error) { status.textContent = error.message; }
  };
  $('cancel-theme').onclick = finish;
  apply.onclick = async () => {
    preview();
    if (apply.disabled) return;
    if (settings.value[cssKey(mode)] !== original || settings.value[mode + 'Palette'] !== choice) {
      status.textContent = '另一窗口已更新此配色，请取消并重新打开。'; return;
    }
    apply.disabled = true;
    if (await settings.change({ [mode + 'Palette']: 'custom', [cssKey(mode)]: input.value })) {
      finish();
      $('status').textContent = '已保存自定义' + labels[mode] + '主题';
    } else {
      status.textContent = $('settings-status').textContent; apply.disabled = false;
    }
  };
  return open;
}
