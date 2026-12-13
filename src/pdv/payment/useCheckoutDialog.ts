import { useLayoutEffect, useRef } from 'react';

export function useCheckoutDialog(handle: (event: KeyboardEvent) => boolean) {
  const ref = useRef<HTMLDialogElement>(null);
  useLayoutEffect(() => {
    const dialog = ref.current!;
    dialog.showModal();
    dialog.querySelector<HTMLElement>('[data-start]')?.focus();
    return () => dialog.close();
  }, []);
  useLayoutEffect(() => {
    function key(event: KeyboardEvent) {
      if (event.ctrlKey || event.metaKey || event.altKey || event.isComposing) return;
      const dialog = ref.current!;
      if (event.key === 'Tab') {
        const controls = Array.from(dialog.querySelectorAll<HTMLElement>('button:not([disabled]),input:not([disabled])')).filter(control => !control.closest('fieldset[disabled]'));
        const first = controls[0] ?? dialog;
        const last = controls.at(-1) ?? dialog;
        if (!dialog.contains(document.activeElement) || document.activeElement === dialog ||
            document.activeElement === (event.shiftKey ? first : last)) {
          event.preventDefault();
          (event.shiftKey ? last : first).focus();
        }
      } else if (handle(event) || /^F\d+$/.test(event.key)) event.preventDefault();
    }
    window.addEventListener('keydown', key);
    return () => window.removeEventListener('keydown', key);
  });
  return ref;
}
