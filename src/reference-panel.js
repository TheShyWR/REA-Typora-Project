import { editedReference, referenceEntries, relatedEntries } from './references.js';

export function showReferencePanel({ dialog, text, offset, selectedDefinition, parse, current, apply, reveal }) {
  const list = dialog.querySelector('select'), field = dialog.querySelector('textarea');
  const button = name => dialog.querySelector('[data-ref="' + name + '"]');
  const error = dialog.querySelector('[role=status]');
  const entries = referenceEntries(text, parse(text));
  if (!entries.length) return false;
  list.replaceChildren(...entries.map(entry => new Option('第 ' + entry.line + ' 行 · ' + entry.name + ' · ' +
    entry.fragment.slice(0, 70).replace(/\s+/g, ' '))));
  function select(entry) {
    list.selectedIndex = entries.indexOf(entry);
    button('locate').disabled = false;
    field.value = entry.fragment;
    error.textContent = '';
    const { definition, next } = relatedEntries(entries, entry);
    button('definition').disabled = !definition || definition === entry;
    button('reference').disabled = !next || next === entry;
  }
  const selected = () => entries[list.selectedIndex];
  field.oninput = () => {
    // Keep a pending edit visible until it is applied or cancelled.
    if (field.value === selected().fragment) { select(selected()); list.disabled = false; return; }
    list.disabled = button('locate').disabled = button('definition').disabled = button('reference').disabled = true;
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
  button('cancel').onclick = () => dialog.close();
  // Prefer the innermost reference at the caret (e.g. a link in a footnote).
  select(entries.find(e => e.type === 'definition' && e.id === selectedDefinition) ?? entries.filter(e => e.start <= offset && offset < e.end).at(-1) ??
    entries.find(e => e.start >= offset) ?? entries[0]);
  dialog.addEventListener('close', () => {
    if (dialog.open) return;
    list.onchange = field.oninput = null;
    for (const action of dialog.querySelectorAll('[data-ref]')) action.onclick = null;
  }, { once: true });
  dialog.showModal();
  list.focus();
  return true;
}
