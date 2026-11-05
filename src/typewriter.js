import { sourceLineCenter } from './source-scroll.js';
import { Plugin } from '@milkdown/kit/prose/state';

export function centerCaret(view, container, enabled) {
  if (!enabled || view.composing || !view.hasFocus() || !view.state.selection.empty) return;
  const caret = view.coordsAtPos(view.state.selection.head);
  const rect = container.getBoundingClientRect();
  const find = container.querySelector('#findbar');
  const inset = find && !find.hidden ? find.getBoundingClientRect().height : 0;
  const center = rect.top + inset + (container.clientHeight - inset) / 2;
  container.scrollTop += (caret.top + caret.bottom) / 2 - center;
}

export function typewriterPlugin(container, enabled) {
  return new Plugin({
    view(view) {
      let frame, dragging = false;
      const schedule = () => {
        cancelAnimationFrame(frame);
        frame = requestAnimationFrame(() => { if (!dragging) centerCaret(view, container, enabled()); });
      };
      const down = () => { dragging = true; };
      const up = () => { dragging = false; schedule(); };
      const observer = new ResizeObserver(() => {
        container.style.setProperty('--typewriter-space', `${container.clientHeight / 2}px`);
        schedule();
      });
      observer.observe(container);
      view.dom.addEventListener('focus', schedule);
      view.dom.addEventListener('compositionend', schedule);
      view.dom.addEventListener('pointerdown', down);
      window.addEventListener('pointerup', up);
      return {
        update: schedule,
        destroy() {
          cancelAnimationFrame(frame); observer.disconnect();
          view.dom.removeEventListener('focus', schedule);
          view.dom.removeEventListener('compositionend', schedule);
          view.dom.removeEventListener('pointerdown', down);
          window.removeEventListener('pointerup', up);
        }
      };
    }
  });
}

export function sourceTypewriter(source, container, enabled) {
  let frame, dragging = false;
  function update() {
    cancelAnimationFrame(frame);
    if (!enabled() || document.activeElement !== source) return;
    frame = requestAnimationFrame(() => {
      if (!enabled() || document.activeElement !== source || dragging || source.selectionStart !== source.selectionEnd) return;
      const bounds = container.getBoundingClientRect(), rect = source.getBoundingClientRect();
      const find = container.querySelector('#findbar');
      const top = Math.max(rect.top, find.hidden ? bounds.top : find.getBoundingClientRect().bottom);
      const bottom = Math.min(rect.bottom, bounds.bottom);
      if (top < bottom) source.scrollTop = sourceLineCenter(source, source.selectionEnd) - ((top + bottom) / 2 - rect.top);
    });
  }
  source.addEventListener('pointerdown', () => { dragging = true; });
  const release = () => { if (dragging) { dragging = false; update(); } };
  window.addEventListener('pointerup', release);
  window.addEventListener('pointercancel', release);
  for (const event of ['focus', 'input', 'keyup', 'compositionend', 'selectionchange']) source.addEventListener(event, update);
  new ResizeObserver(update).observe(source);
  return update;
}
