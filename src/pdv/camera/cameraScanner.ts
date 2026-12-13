const formats = ['ean_13', 'ean_8', 'code_128', 'qr_code'];
type Detector = {
  getSupportedFormats(): Promise<string[]>;
  new(options: { formats: string[] }): {
    detect(video: HTMLVideoElement): Promise<{ rawValue: string }[]>;
  };
};
async function reader() {
  const Native = (globalThis as typeof globalThis & { BarcodeDetector?: Detector }).BarcodeDetector;
  try {
    const supported = await Native?.getSupportedFormats?.();
    if (Native && formats.every(format => supported?.includes(format))) {
      const detector = new Native({ formats });
      return async (video: HTMLVideoElement) => (await detector.detect(video))[0]?.rawValue;
    }
  } catch { /* Alguns navegadores expõem apenas parte da API. */ }
  return (await import('./zxing')).createReader();
}

function message(error: unknown) {
  switch ((error as DOMException)?.name) {
    case 'NotAllowedError': return 'Permissão negada. Autorize a câmera no navegador.';
    case 'NotReadableError': return 'Câmera ocupada. Feche outros aplicativos.';
    case 'NotFoundError': return 'Nenhuma câmera encontrada.';
    default: return 'Não foi possível iniciar ou usar o leitor. Digite a referência.';
  }
}

export function startScanner(video: HTMLVideoElement, facingMode: 'environment' | 'user',
  onCode: (text: string) => void, onError: (text: string) => void, onHidden: () => void) {
  let stopped = false;
  let stream: MediaStream | undefined;
  let timer: number | undefined;
  const recent = new Map<string, number>();
  function stop() {
    if (stopped) return;
    stopped = true;
    document.removeEventListener('visibilitychange', visibility);
    window.removeEventListener('pagehide', hide);
    window.clearTimeout(timer);
    stream?.getTracks().forEach(track => track.stop());
    video.srcObject = null;
  }
  function hide() {
    stop();
    onHidden();
  }
  function visibility() {
    if (document.hidden) hide();
  }
  function fail(error: unknown) {
    if (stopped) return;
    stop();
    onError(message(error));
  }
  async function open() {
    if (document.hidden) return visibility();
    if (!navigator.mediaDevices?.getUserMedia || window.isSecureContext === false) {
      stop();
      return onError('Câmera indisponível. Use HTTPS e um navegador compatível.');
    }
    const acquired = await navigator.mediaDevices.getUserMedia({ video: { facingMode }, audio: false });
    if (stopped) {
      acquired.getTracks().forEach(track => track.stop());
      return;
    }
    stream = acquired;
    video.srcObject = stream;
    await video.play();
    if (stopped) return;
    const detect = await reader();
    async function scan() {
      if (stopped || document.hidden) return;
      const code = await detect(video);
      if (stopped || document.hidden) return;
      const now = Date.now();
      for (const [text, time] of recent) if (now - time >= 2000) recent.delete(text);
      if (code && !recent.has(code)) {
        recent.set(code, now);
        onCode(code);
        navigator.vibrate?.(60);
      }
      if (!stopped) timer = window.setTimeout(() => scan().catch(fail), 150);
    }
    await scan();
  }
  document.addEventListener('visibilitychange', visibility);
  window.addEventListener('pagehide', hide);
  open().catch(fail);
  return stop;
}
