export async function fullscreen() {
  try {
    if (!document.fullscreenElement) await document.documentElement.requestFullscreen?.();
  } catch { /* navegador ou política do aparelho */ }
}

export function keepAwake() {
  let current: WakeLockSentinel | undefined;
  let version = 0;
  const release = () => {
    version++;
    void current?.release().catch(() => {});
    current = undefined;
  };
  const refresh = async () => {
    release();
    if (document.visibilityState !== 'visible' || !navigator.wakeLock) return;
    const request = version;
    try {
      const lock = await navigator.wakeLock.request('screen');
      if (request === version) current = lock;
      else await lock.release();
    } catch { /* economia de bateria ou sem suporte */ }
  };
  void refresh();
  document.addEventListener('visibilitychange', refresh);
  return () => {
    document.removeEventListener('visibilitychange', refresh);
    release();
  };
}
