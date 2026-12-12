export type Delivery = (text: string, key?: "Enter" | "F2" | "F9") => void;
export function keyBuffer(deliver: Delivery) {
  let text = "";
  let timer: ReturnType<typeof setTimeout>;
  function flush(key?: Parameters<Delivery>[1]) {
    clearTimeout(timer);
    const value = text;
    text = "";
    if (value || key) deliver(value, key);
  }
  return {
    get pending() {
      return !!text;
    },
    push(e: KeyboardEvent) {
      e.preventDefault();
      e.stopImmediatePropagation();
      if (e.key === "Enter" || e.key === "F2" || e.key === "F9") flush(e.key);
      else if (e.key.length === 1 && !e.ctrlKey && !e.altKey && !e.metaKey) {
        text += e.key;
        clearTimeout(timer);
        timer = setTimeout(flush, 50);
      } else flush();
    },
    dispose() {
      clearTimeout(timer);
      text = "";
    },
  };
}
