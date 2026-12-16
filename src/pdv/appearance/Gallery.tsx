import { ChevronLeft, ChevronRight } from 'lucide-react';
import { useRef, useState } from 'react';
import { checkContrast } from '../design/contrast';
import { models } from '../design/models';
import { PdvPreview } from './PdvPreview';
import type { Fields } from './Controls';
import { switchModel, type State } from './state';

type Model = keyof typeof models;
const labels: Record<Model, [string, string]> = {
  classico: ['Clássico', 'Uso geral'],
  claro: ['Claro Minimal', 'Lojas com visual leve'],
  mercado: ['Mercado', 'Mercearias e caixas com leitor'],
  toque: ['Toque Grande', 'Tablets e food trucks'],
  lanchonete: ['Lanchonete', 'Lanches, açaí e pizza'],
  boutique: ['Boutique', 'Empórios, vinhos e presentes'],
  neon: ['Neon', 'Bares e adegas noturnas'],
  'tres-colunas': ['Três Colunas', 'Catálogos extensos'],
  palco: ['Palco', 'Balcões voltados ao cliente'],
  teclado: ['Teclado', 'Operação rápida sem mouse'],
};
type Props = Pick<Fields, 'tenant'> & {
  d: State['current'];
  disabled: boolean;
  choose: (id: Model, reset: boolean) => void;
};
export function Gallery({ tenant, d, disabled, choose }: Props) {
  const cards = useRef<HTMLDivElement>(null);
  function page(direction: number) {
    const strip = cards.current!;
    strip.scrollBy({ left: direction * strip.clientWidth * 0.85, behavior: 'smooth' });
  }
  const [warning, warn] = useState<Model>();
  function select(id: Model, reset = false) {
    if (!reset && checkContrast(switchModel(d, id)).length) return warn(id);
    warn(undefined);
    if (id !== d.model_id || reset) choose(id, reset);
  }
  return (
    <fieldset className="ap-gallery" disabled={disabled}>
      <legend>Escolha o modelo</legend>
      <div className="ap-navigation">
        <button aria-label="Modelos anteriores" onClick={() => page(-1)}>
          <ChevronLeft size={18} />
        </button>
        <button aria-label="Próximos modelos" onClick={() => page(1)}>
          <ChevronRight size={18} />
        </button>
      </div>
      <div ref={cards} className="ap-cards">
        {(Object.keys(models) as Model[]).map((id) => {
          const [name, audience] = labels[id];
          const active = d.model_id === id;
          const candidate = active ? d : switchModel(d, id);
          return (
            <div key={id} className="ap-model">
              <div inert aria-hidden="true">
                <PdvPreview
                  tenant={tenant}
                  d={checkContrast(candidate).length ? switchModel(d, id, true) : candidate}
                  items={[]}
                  idle={false}
                  thumbnail={'Miniatura · ' + name}
                />
              </div>
              <button aria-label={name} aria-pressed={active} onClick={() => select(id)}>
                <strong>{name}</strong>
                {active && <span>Atual</span>}
                <small>{audience}</small>
              </button>
            </div>
          );
        })}
      </div>
      {warning && (
        <div className="ap-row" role="alert">
          Cores da loja sem contraste suficiente em {labels[warning][0]}.
          <button onClick={() => select(warning, true)}>Usar as cores do modelo</button>
          <button onClick={() => warn(undefined)}>Cancelar troca</button>
        </div>
      )}
    </fieldset>
  );
}
