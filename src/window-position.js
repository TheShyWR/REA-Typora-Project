// Offsets belong to either the original textarea or the ProseMirror document.
// Native storage pairs the position with the hash of the saved file bytes.
export function capturePosition(sourceMode, source, view, main) {
  if (!sourceMode) return { source:false, anchor:view.state.selection.anchor, head:view.state.selection.head, scroll:main.scrollTop };
  const reverse = source.selectionDirection === 'backward';
  return { source:true, anchor:reverse ? source.selectionEnd : source.selectionStart,
    head:reverse ? source.selectionStart : source.selectionEnd, scroll:source.scrollTop };
}
