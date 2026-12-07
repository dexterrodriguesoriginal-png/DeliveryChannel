// AES-256-GCM com WebCrypto (Deno e Node 20+). Mesmo formato de server/payments/security.ts: iv.tag.ciphertext em base64url.
// O contexto (AAD) amarra o texto cifrado à loja e ao ambiente: não dá para copiar o token de uma loja para outra.
const b64u = (bytes: Uint8Array) => btoa(String.fromCharCode(...bytes)).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
const fromB64u = (s: string) => Uint8Array.from(atob(s.replace(/-/g, '+').replace(/_/g, '/') + '==='.slice((s.length + 3) % 4)), c => c.charCodeAt(0));

export function parseKeyHex(hex: string | null | undefined): Uint8Array | null {
  if (!hex || !/^[a-f0-9]{64}$/i.test(hex.trim())) return null;
  const h = hex.trim();
  return Uint8Array.from({ length: 32 }, (_, i) => parseInt(h.slice(i * 2, i * 2 + 2), 16));
}

async function importKey(raw: Uint8Array) {
  return crypto.subtle.importKey('raw', new Uint8Array(raw) as Uint8Array<ArrayBuffer>, { name: 'AES-GCM' }, false, ['encrypt', 'decrypt']);
}

export async function sealSecret(value: string, rawKey: Uint8Array, context: string): Promise<string> {
  const iv = crypto.getRandomValues(new Uint8Array(12));
  const key = await importKey(rawKey);
  const out = new Uint8Array(await crypto.subtle.encrypt({ name: 'AES-GCM', iv, additionalData: new TextEncoder().encode(context), tagLength: 128 }, key, new TextEncoder().encode(JSON.stringify(value))));
  const ct = out.slice(0, out.length - 16), tag = out.slice(out.length - 16);
  return [iv, tag, ct].map(b64u).join('.');
}

export async function unsealSecret(sealed: string, rawKey: Uint8Array, context: string): Promise<string> {
  const [iv, tag, ct] = sealed.split('.').map(fromB64u);
  const key = await importKey(rawKey);
  const joined = new Uint8Array(ct.length + tag.length); joined.set(ct); joined.set(tag, ct.length);
  const plain = await crypto.subtle.decrypt({ name: 'AES-GCM', iv, additionalData: new TextEncoder().encode(context), tagLength: 128 }, key, joined);
  return JSON.parse(new TextDecoder().decode(plain));
}

export const tokenContext = (tenantId: string, env: string) => `fiscal-focus-token:${tenantId}:${env}`;
