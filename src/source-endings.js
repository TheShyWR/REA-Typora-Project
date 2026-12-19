// A textarea normalizes every separator to LF. Track the separators added
// or removed by each line-count change, independently of the native text undo.
export function sourceEndings(original) {
  if (!original.includes('\r')) return (raw, value) => value;
  const separator = original.match(/\r\n|[\r\n]/)?.[0] ?? '\n';
  const undo = [], redo = [];
  return (raw, value, inputType, caret) => {
    const before = raw.replace(/\r\n?/g, '\n');
    if (value === before) return raw;
    let endings = raw.match(/\r\n|[\r\n]/g) ?? [];
    const count = value.match(/\n/g)?.length ?? 0;
    const reverse = inputType === 'historyUndo';
    const history = reverse || inputType === 'historyRedo';
    if (!history) redo.length = 0;
    if (count !== endings.length) {
      // A single native undo may cover several consecutive line edits.
      const stack = reverse ? undo : redo, other = reverse ? redo : undo;
      let length = endings.length, steps = 0;
      while (history && length !== count && steps < stack.length) {
        const edit = stack[stack.length - 1 - steps++];
        length += edit.restore.length - edit.remove;
      }
      if (length === count) {
        while (steps--) {
          const { at, remove, restore } = stack.pop();
          other.push({ at, remove: restore.length, restore: endings.slice(at, at + remove) });
          endings = endings.slice(0, at).concat(restore, endings.slice(at + remove));
        }
      } else {
        // Identical lines may use different separators. Prefer the unchanged
        // suffix after the actual edit over a greedy common-prefix match.
        let right = 0;
        if (!history && caret != null && before.endsWith(value.slice(caret))) {
          right = value.length - caret;
        } else {
          let left = 0;
          const shared = Math.min(before.length, value.length);
          while (left < shared && before[left] === value[left]) left++;
          while (right < shared - left && before.at(-1 - right) === value.at(-1 - right)) right++;
        }
        const suffix = value.slice(value.length - right).match(/\n/g)?.length ?? 0;
        const at = Math.min(count, endings.length) - suffix;
        const remove = count - suffix - at;
        const restore = endings.splice(at, endings.length - suffix - at);
        if (history) { undo.length = 0; redo.length = 0; }
        else undo.push({ at, remove, restore });
        endings = endings.slice(0, at).concat(Array(remove).fill(separator), endings.slice(at));
      }
    }
    let index = 0;
    return value.replace(/\n/g, () => endings[index++]);
  };
}
