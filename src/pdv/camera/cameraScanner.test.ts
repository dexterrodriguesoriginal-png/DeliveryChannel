// @vitest-environment happy-dom
import { afterEach, beforeEach, expect, it, vi } from 'vitest';
import { startScanner } from './cameraScanner';

const stop = vi.fn(), code = vi.fn(), error = vi.fn(), hidden = vi.fn();
const stream = { getTracks: () => [{ stop }, { stop }] };
const acquire = vi.fn(async () => stream);
const video = {} as HTMLVideoElement;
const open = () => startScanner(video, 'environment', code, error, hidden);
const detect = vi.fn(async () => [{ rawValue: '789' }]);
beforeEach(() => {
  vi.useFakeTimers();
  vi.clearAllMocks();
  vi.stubGlobal('isSecureContext', true);
  vi.stubGlobal('navigator', { mediaDevices: { getUserMedia: acquire } });
  vi.stubGlobal('BarcodeDetector', class {
    static getSupportedFormats = async () => ['ean_13','ean_8','code_128','qr_code'];
    detect = detect;
  });
  video.play = vi.fn(async () => {});
});
afterEach(() => {
  vi.useRealTimers();
  vi.unstubAllGlobals();
  vi.restoreAllMocks();
});
it('debounces each code and releases every track', async () => {
  const close = open();
  await vi.advanceTimersByTimeAsync(1999);
  expect(code).toHaveBeenCalledTimes(1);
  await vi.advanceTimersByTimeAsync(150);
  expect(code).toHaveBeenCalledTimes(2);
  close();
  expect(stop).toHaveBeenCalledTimes(2);
  expect(video.srcObject).toBeNull();
  expect(vi.getTimerCount()).toBe(0);
});
it('releases late permission grants', async () => {
  open()();
  await vi.advanceTimersByTimeAsync(0);
  expect(stop).toHaveBeenCalledTimes(2);
  expect(detect).not.toHaveBeenCalled();
});
it('stops on background', async () => {
  open();
  await vi.advanceTimersByTimeAsync(0);
  vi.spyOn(document, 'hidden', 'get').mockReturnValue(true);
  document.dispatchEvent(new Event('visibilitychange'));
  expect(hidden).toHaveBeenCalled();
  expect(stop).toHaveBeenCalledTimes(2);
});
it('reports insecure contexts and denied permissions', async () => {
  acquire.mockRejectedValueOnce(new DOMException('', 'NotAllowedError'));
  open();
  await vi.advanceTimersByTimeAsync(0);
  expect(error).toHaveBeenCalledWith(expect.stringContaining('negada'));
  vi.stubGlobal('navigator', {});
  open();
  expect(error).toHaveBeenCalledWith(expect.stringContaining('HTTPS'));
});
vi.mock('./zxing', () => ({ createReader: vi.fn(() => async () => 'fallback') }));
it('loads ZXing for incomplete native formats', async () => {
  vi.stubGlobal('BarcodeDetector', { getSupportedFormats: async () => ['ean_13'] });
  const close = open();
  await vi.dynamicImportSettled();
  await vi.advanceTimersByTimeAsync(0);
  await vi.dynamicImportSettled();
  expect(code).toHaveBeenCalledWith('fallback');
  close();
});
it('releases the camera if the fallback cannot decode frames', async () => {
  vi.stubGlobal('BarcodeDetector', undefined);
  const { createReader } = await import('./zxing');
  vi.mocked(createReader).mockReturnValueOnce(async () => { throw new Error('WASM'); });
  open();
  await vi.advanceTimersByTimeAsync(0);
  await vi.dynamicImportSettled();
  expect(error).toHaveBeenCalledWith(expect.stringContaining('Digite a referência'));
  expect(stop).toHaveBeenCalledTimes(2);
  expect(vi.getTimerCount()).toBe(0);
});
