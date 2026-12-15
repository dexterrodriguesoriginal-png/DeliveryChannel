import { expect, it, vi } from 'vitest';
import { SerialScale, connected, disconnected, webSerial } from './serialScale';
import { presets } from './protocols';
class FakeSerialPort extends EventTarget {
  controller!: ReadableStreamDefaultController<Uint8Array>;
  readable!: ReadableStream<Uint8Array>;
  write = vi.fn();
  writable!: WritableStream<Uint8Array>;
  getInfo() {
    return { usbVendorId: 1, usbProductId: 2 };
  }
  async open() {
    this.writable = new WritableStream<Uint8Array>({ write: this.write });
    this.readable = new ReadableStream({
      start: (c) => {
        this.controller = c;
      },
    });
  }
  close = vi.fn(async () => {});
}
it('pede peso, lê fragmentos, reconecta e libera a porta', async () => {
  const port = new FakeSerialPort();
  const serial = Object.assign(port, { requestPort: vi.fn(async () => port), getPorts: async () => [port] });
  const status = vi.fn(),
    receive = vi.fn();
  const service = new SerialScale(
    {
      ...presets.Filizola,
      preset: 'Filizola',
      baudRate: 9600,
      dataBits: 8,
      stopBits: 1,
      parity: 'none',
      interval: 300,
    },
    status,
    receive,
    serial,
  );
  expect(webSerial()).toBeUndefined();
  serial.requestPort.mockRejectedValueOnce(new Error());
  await service.connect();
  expect(status).toHaveBeenCalledWith(expect.stringMatching(/Permissão/));
  await service.connect();
  await vi.waitFor(() => expect(status).toHaveBeenCalledWith(connected));
  for (const s of ['\x0200', '350\x03']) port.controller.enqueue(new TextEncoder().encode(s));
  await vi.waitFor(() => expect(port.write.mock.calls[0]?.[0]).toEqual(Uint8Array.of(5)));
  expect(receive.mock.calls[0][0].grams).toBe(350);
  port.dispatchEvent(new Event('disconnect'));
  expect(status).toHaveBeenLastCalledWith(disconnected);
  port.dispatchEvent(new Event('connect'));
  await vi.waitFor(() => expect(status).toHaveBeenLastCalledWith(connected));
  await service.dispose();
  expect(port.close).toHaveBeenCalledTimes(2);
  expect(port.readable.locked || port.writable.locked).toBe(false);
});
