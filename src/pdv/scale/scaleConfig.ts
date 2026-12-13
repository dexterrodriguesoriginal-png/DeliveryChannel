import { presets } from './protocols';
import type { Settings } from './serialScale';
export type Config = Settings & { enabled: boolean };
export const defaults: Config = {
  enabled: false,
  preset: 'Toledo (Prix)',
  ...presets['Toledo (Prix)'],
  baudRate: 9600,
  dataBits: 8,
  stopBits: 1,
  parity: 'none',
  interval: 300,
};
export const choices = {
  baudRate: [2400, 4800, 9600, 19200],
  dataBits: [7, 8],
  stopBits: [1, 2],
  parity: ['none', 'even', 'odd'],
  decimals: [0, 1, 2, 3],
  unit: ['kg', 'g'],
  delimiter: ['STX/ETX', 'CR/LF', 'CR', 'LF'],
  preset: Object.keys(presets),
};
const key = (id: string) => 'dc:pdv:scale:' + id;
export function valid(c: Config) {
  return (
    c &&
    typeof c.enabled === 'boolean' &&
    Object.entries(choices).every(([k, values]) => (values as unknown[]).includes(c[k as keyof Config])) &&
    typeof c.command === 'string' &&
    /^(?:[a-fA-F0-9]{2}){0,16}$/.test(c.command) &&
    Number.isInteger(c.interval) &&
    c.interval >= 100 &&
    c.interval <= 5000 &&
    [c.usbVendorId, c.usbProductId].every(
      (n) => n === undefined || (Number.isInteger(n) && n >= 0 && n <= 65535),
    )
  );
}
export function loadConfig(id: string) {
  try {
    const c = JSON.parse(localStorage.getItem(key(id)) || 'null');
    if (valid(c)) return c as Config;
  } catch {
    /* armazenamento indisponível */
  }
  return { ...defaults };
}
export function saveConfig(id: string, c: Config) {
  try {
    if (id && valid(c)) {
      localStorage.setItem(key(id), JSON.stringify(c));
      return true;
    }
  } catch {
    /* modo privado */
  }
  return false;
}
