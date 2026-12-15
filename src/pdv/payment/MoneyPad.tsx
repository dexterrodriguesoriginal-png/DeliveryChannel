import React from 'react';
import { Delete } from 'lucide-react';
export function MoneyPad({ pad }: { pad: (key: string) => void }) {
  return (
    <div className="pay-pad" onMouseDown={(e) => e.preventDefault()}>
      {'123⌫456C789,0'.split('').map((key) => (
        <button
          type="button"
          key={key}
          aria-label={key === '⌫' ? 'Apagar dígito' : key === 'C' ? 'Limpar valor' : key}
          onClick={() => pad(key)}
        >
          {key === '⌫' ? <Delete /> : key}
        </button>
      ))}
    </div>
  );
}
