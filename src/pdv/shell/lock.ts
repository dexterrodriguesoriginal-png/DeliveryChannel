export const idleKey = 'dc:pdv:idle';
export function readIdle() {
  try {
    const raw = localStorage.getItem(idleKey);
    if (raw && ['0', '1', '5', '15'].includes(raw)) return Number(raw);
  } catch { /* padrão */ }
  return 5;
}

export function watchIdle(minutes: number, lock: () => void) {
  if (!minutes) return;
  const delay = minutes * 60000;
  let deadline = Date.now() + delay;
  let timer: ReturnType<typeof setTimeout>;
  const check = () => {
    clearTimeout(timer);
    const left = deadline - Date.now();
    if (left <= 0) lock();
    else timer = setTimeout(check, left);
  };
  const activity = () => {
    if (Date.now() >= deadline) check();
    else deadline = Date.now() + delay;
  };
  const events = ['keydown', 'pointerdown', 'pointermove', 'input', 'wheel'];
  events.forEach(name => window.addEventListener(name, activity, true));
  document.addEventListener('visibilitychange', check);
  check();
  return () => {
    clearTimeout(timer);
    events.forEach(name => window.removeEventListener(name, activity, true));
    document.removeEventListener('visibilitychange', check);
  };
}

export function pinMessage(reason?: string) {
  if (reason === 'LOCKED') return 'PIN bloqueado. Aguarde cinco minutos ou use sua senha.';
  if (reason === 'RATE_LIMITED') return 'Muitas tentativas. Aguarde alguns minutos ou use sua senha.';
  return 'PIN incorreto ou não cadastrado. Tente de novo ou use sua senha.';
}
