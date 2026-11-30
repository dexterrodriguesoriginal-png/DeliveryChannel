// @vitest-environment happy-dom
import React from 'react';
import { cleanup, render } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import fs from 'node:fs';
import path from 'node:path';
import { QRCodeCard } from '../QRCodeCard';

vi.mock('../../../context/ToastContext', () => ({ useToast: () => ({ showToast: vi.fn() }) }));

afterEach(cleanup);

describe('QR oficial da loja', () => {
  it.each([undefined, 'purple', 'red'])('mantém o QR preto com cor principal %s', primaryColor => {
    const ui = render(<QRCodeCard slug="loja-teste" storeName="Loja Teste" primaryColor={primaryColor} />);
    const qr = ui.container.querySelector('svg[id="qr-code-svg-loja-teste"]');
    expect(qr).not.toBeNull();
    expect(qr?.querySelector('path[fill="black"]')).not.toBeNull();
  });

  it.each([
    'src/pages/establishment/MarketingPage.tsx',
    'src/components/establishment/dashboard/StoreHeaderCard.tsx',
  ])('não envia a cor principal ao QR em %s', file => {
    const source = fs.readFileSync(path.resolve(process.cwd(), file), 'utf8');
    const card = source.match(/<QRCodeCard\b[\s\S]*?\/>/)?.[0];
    expect(card).toBeDefined();
    expect(card).not.toContain('primaryColor');
  });
});
