export function matchFiles(rows, query) {
  const key = query.trim().normalize().toLowerCase();
  if (!key) return rows;
  const groups = [[], [], [], []];
  for (const row of rows) {
    const name = row.name.normalize().toLowerCase();
    if (name === key) groups[0].push(row);
    else if (name.startsWith(key)) groups[1].push(row);
    else if (name.includes(key)) groups[2].push(row);
    else if ((row.path.normalize().toLowerCase() + '/' + name).includes(key)) groups[3].push(row);
  }
  return groups.flat();
}

export function createQuickOpen(dialog, api) {
  const input = dialog.querySelector('input'), list = dialog.querySelector('[role=listbox]');
  const summary = dialog.querySelector('[role=status]');
  let generation = 0, rows, matches, index, notice, choosing;

  function select(next) {
    list.children[index]?.setAttribute('aria-selected', 'false');
    index = next;
    const option = list.children[index];
    if (!option) { input.removeAttribute('aria-activedescendant'); return; }
    option.setAttribute('aria-selected', 'true');
    input.setAttribute('aria-activedescendant', option.id);
    option.scrollIntoView({ block: 'nearest' });
  }

  function render(keep) {
    const all = matchFiles(rows, input.value);
    matches = all.slice(0, 100);
    list.replaceChildren();
    matches.forEach((row, i) => {
      const option = document.createElement('div'), title = document.createElement('strong');
      const path = document.createElement('span'), label = document.createElement('small');
      option.id = 'quick-' + i;
      option.setAttribute('role', 'option');
      option.setAttribute('aria-selected', 'false');
      title.textContent = row.name;
      path.textContent = row.path; label.textContent = row.label;
      option.title = row.path + '/' + row.name;
      option.append(title, label, path);
      option.onclick = () => choose(row);
      list.append(option);
    });
    summary.textContent = [all.length ? (all.length > 100 ? '显示前 100 项，共 ' : '共 ') + all.length + ' 项' : '没有匹配的文件', notice].filter(Boolean).join(' · ');
    select(Math.max(0, matches.indexOf(keep)));
  }

  async function choose(row) {
    if (!row || choosing) return;
    const request = generation;
    choosing = true;
    try {
      await api.quickSelect(row.id);
      if (generation === request) dialog.close();
    } catch (error) {
      if (generation === request) { summary.textContent = error.message; choosing = false; }
    }
  }

  dialog.querySelector('button').onclick = () => dialog.close();
  dialog.onclose = () => {
    if (dialog.open) return;
    generation++;
    rows = matches = [];
    list.replaceChildren();
    api.quickCancel();
  };
  input.oninput = () => render();
  input.onkeydown = event => {
    if (event.isComposing || event.keyCode === 229) return;
    if (event.key === 'Enter') { event.preventDefault(); void choose(matches[index]); }
    if (matches.length && ['ArrowUp','ArrowDown'].includes(event.key)) {
      event.preventDefault();
      select((index + (event.key === 'ArrowUp' ? -1 : 1) + matches.length) % matches.length);
    }
  };

  return async function show() {
    const request = ++generation;
    rows = matches = []; choosing = false; notice = '正在查找…';
    dialog.showModal();
    input.select();
    render();
    try {
      const initial = await api.quickStart();
      if (!dialog.open || request !== generation) return;
      rows = initial;
      render();
      const result = await api.quickFiles();
      if (!dialog.open || request !== generation || choosing) return;
      rows.push(...result.rows);
      notice = result.notice;
      render(matches[index]);
    } catch (error) {
      if (dialog.open && request === generation) { notice = error.message; render(matches[index]); }
    }
  };
}
