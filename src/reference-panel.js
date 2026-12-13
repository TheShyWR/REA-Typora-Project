import { editedReference, referenceEntries, relatedEntries, renameReferenceGroup, renumberFootnotes } from './references.js';

export function showReferencePanel({ dialog, text, offset, selectedDefinition, parse, current, apply, reveal, follow }) {
  const list = dialog.querySelector('select'), field = dialog.querySelector('textarea');
  const button = name => dialog.querySelector('[data-ref="' + name + '"]');
  const error = dialog.querySelector('[role=status]');
  const label = dialog.querySelector('input');
  const entries = referenceEntries(text, parse(text));
  if (!entries.length) return false;
  button('number').hidden = !entries.some(e => e.type === 'footnoteDefinition');
  list.replaceChildren(...entries.map(entry => new Option('第 ' + entry.line + ' 行 · ' + entry.name + ' · ' +
    entry.fragment.slice(0, 70).replace(/\s+/g, ' '))));
  function select(entry) {
    list.selectedIndex = entries.indexOf(entry);
    for (const action of ['locate','apply','number']) button(action).disabled = false;
    label.disabled = field.disabled = list.disabled = false;
    field.value = entry.fragment;
    error.textContent = '';
    const { definition, next, family } = relatedEntries(entries, entry);
    label.parentElement.hidden = !definition;
    label.value = definition?.label ?? '';
    button('rename').disabled = true;
    button('rename').textContent = '整组改名（' + family.length + ' 处）';
    button('open').disabled = !(entry.url || definition?.url);
    button('definition').disabled = !definition || definition === entry;
    button('reference').disabled = !next || next === entry;
  }
  const selected = () => entries[list.selectedIndex];
  label.oninput = () => {
    if (label.value === relatedEntries(entries, selected()).definition.label) { select(selected()); return; }
    button('rename').disabled = false;
    list.disabled = field.disabled = true;
    for (const action of ['locate','apply','definition','reference','open','number']) button(action).disabled = true;
  };
  field.oninput = () => {
    // Keep a pending edit visible until it is applied or cancelled.
    if (field.value === selected().fragment) { select(selected()); return; }
    list.disabled = label.disabled = true;
    for (const action of ['locate','definition','reference','open','number']) button(action).disabled = true;
  };
  list.disabled = false;
  list.onchange = () => select(selected());
  button('definition').onclick = () => select(relatedEntries(entries, selected()).definition);
  button('reference').onclick = () => select(relatedEntries(entries, selected()).next);
  function perform(fn) {
    try {
      if (!current()) throw Error('文档或输入状态已变化，请关闭后重新打开');
      fn(selected());
      dialog.close();
    } catch (e) { error.textContent = e.message; }
  }
  button('apply').onclick = () => perform(entry => {
    if (field.value !== entry.fragment) apply(editedReference(text, entry, field.value, parse), entry, field.value);
  });
  button('locate').onclick = () => perform(reveal);
  button('open').onclick = () => perform(entry => follow(entry.url || relatedEntries(entries, entry).definition?.url));
  function replaceGroup(next) {
    if (next === text) return;
    let start = 0, suffix = 0;
    while (text[start] === next[start]) start++;
    while (suffix < Math.min(text.length,next.length) - start && text.at(-suffix-1) === next.at(-suffix-1)) suffix++;
    // Textarea offsets are UTF-16. Never split an astral character at a common prefix or suffix.
    if (/[\uDC00-\uDFFF]/.test(text[start])) start--;
    if (suffix && /[\uDC00-\uDFFF]/.test(text.at(-suffix))) suffix--;
    apply(next, { start, end:text.length-suffix }, next.slice(start,next.length-suffix));
  }
  button('rename').onclick = () => perform(entry => replaceGroup(renameReferenceGroup(text, entries, entry, label.value, parse)));
  button('number').onclick = () => perform(() => replaceGroup(renumberFootnotes(text, entries, parse)));
  button('cancel').onclick = () => dialog.close();
  // Prefer the innermost reference at the caret (e.g. a link in a footnote).
  select(entries.find(e => e.type === 'definition' && e.id === selectedDefinition) ?? entries.filter(e => e.start <= offset && offset < e.end).at(-1) ??
    entries.find(e => e.start >= offset) ?? entries[0]);
  dialog.addEventListener('close', () => {
    if (dialog.open) return;
    list.onchange = field.oninput = label.oninput = null;
    for (const action of dialog.querySelectorAll('[data-ref]')) action.onclick = null;
  }, { once: true });
  dialog.showModal();
  list.focus();
  return true;
}
