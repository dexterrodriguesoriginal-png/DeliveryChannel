import { decoder, type Protocol, type ScaleReading } from './protocols';
export type Usb = { usbVendorId?: number; usbProductId?: number };
export type Settings = Protocol &
  Usb & { baudRate: number; dataBits: number; stopBits: number; parity: string; interval: number };
export interface Port {
  getInfo(): Usb;
  open(options: object): Promise<void>;
  close(): Promise<void>;
  readable: ReadableStream<Uint8Array>;
  writable: WritableStream<Uint8Array>;
}
interface Serial extends EventTarget {
  requestPort(): Promise<Port>;
  getPorts(): Promise<Port[]>;
}
export function webSerial() {
  return typeof navigator !== 'undefined' ? (navigator as Navigator & { serial?: Serial }).serial : undefined;
}
export const disconnected = 'Balança desconectada';
export const connected = 'Balança conectada';
export class SerialScale {
  private port?: Port;
  private reader?: ReadableStreamDefaultReader<Uint8Array>;
  private writer?: WritableStreamDefaultWriter<Uint8Array>;
  private timer?: ReturnType<typeof setInterval>;
  private generation = 0;
  constructor(
    private config: Settings,
    private status: (s: string) => void,
    private receive: (r: ScaleReading) => void,
    private serial = webSerial(),
    private closing = Promise.resolve(),
  ) {}
  private lost = (e: Event) => {
    if (e.target === (this.port as unknown)) this.stop();
  };
  private returned = () => {
    if (!this.port) void this.start();
  };
  async start(selected?: Port) {
    if (!this.serial) return;
    this.serial.addEventListener('disconnect', this.lost);
    this.serial.addEventListener('connect', this.returned);
    const id = ++this.generation;
    const { usbVendorId, usbProductId, baudRate, dataBits, stopBits, parity, command, interval } =
      this.config;
    try {
      await this.closing;
      const matches = selected
        ? [selected]
        : (await this.serial.getPorts()).filter((p) => {
            const info = p.getInfo();
            return (
              usbVendorId != null &&
              usbProductId != null &&
              info.usbVendorId === usbVendorId &&
              info.usbProductId === usbProductId
            );
          });
      if (id !== this.generation || matches.length !== 1) return;
      const port = (this.port = matches[0]);
      await port.open({ baudRate, dataBits, stopBits, parity });
      if (id !== this.generation) {
        await port.close();
        return;
      }
      this.config.usbVendorId = port.getInfo().usbVendorId;
      this.config.usbProductId = port.getInfo().usbProductId;
      const reader = (this.reader = port.readable.getReader());
      const decode = decoder(this.config);
      if (command) {
        const writer = (this.writer = port.writable.getWriter());
        const bytes = Uint8Array.from(command.match(/../g) ?? [], (v) => parseInt(v, 16));
        let busy = false;
        this.timer = setInterval(async () => {
          if (busy) return;
          busy = true;
          try {
            await writer.write(bytes);
          } catch {
            if (id === this.generation) this.stop();
          } finally {
            busy = false;
          }
        }, interval);
      }
      this.status(connected);
      while (id === this.generation) {
        const { done, value } = await reader.read();
        if (done || id !== this.generation) break;
        for (const frame of decode(value)) this.receive(frame);
      }
      if (id === this.generation) this.stop();
    } catch {
      if (id === this.generation) this.stop(this.reader ? disconnected : 'Porta indisponível ou ocupada');
    }
  }
  async connect() {
    if (!this.serial) return;
    const id = this.generation;
    try {
      const port = await this.serial.requestPort();
      if (id !== this.generation) return;
      this.stop();
      void this.start(port);
    } catch {
      if (id === this.generation && !this.port) this.status('Permissão negada ou seleção cancelada');
    }
  }
  private stop(message = disconnected) {
    ++this.generation;
    clearInterval(this.timer);
    const { reader, writer, port } = this;
    this.port = this.reader = this.writer = undefined;
    this.status(message);
    this.closing = this.closing.then(async () => {
      await Promise.allSettled([reader?.cancel(), writer?.abort()]);
      reader?.releaseLock();
      writer?.releaseLock();
      await port?.close().catch(() => {});
    });
  }
  dispose() {
    this.serial?.removeEventListener('disconnect', this.lost);
    this.serial?.removeEventListener('connect', this.returned);
    this.stop();
    return this.closing;
  }
}
