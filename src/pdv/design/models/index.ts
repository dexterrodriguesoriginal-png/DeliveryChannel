import type { PdvDesignResolved } from '../types';
import { classico } from './classico';
import claro from './claro.json';
import mercado from './mercado.json';
import toque from './toque.json';
import lanchonete from './lanchonete.json';
import boutique from './boutique.json';
import neon from './neon.json';
import trescolunas from './tres-colunas.json';
import palco from './palco.json';
import teclado from './teclado.json';
export const models = {
  classico,
  'claro': claro as PdvDesignResolved,
  'mercado': mercado as PdvDesignResolved,
  'toque': toque as PdvDesignResolved,
  'lanchonete': lanchonete as PdvDesignResolved,
  'boutique': boutique as PdvDesignResolved,
  'neon': neon as PdvDesignResolved,
  'tres-colunas': trescolunas as PdvDesignResolved,
  'palco': palco as PdvDesignResolved,
  'teclado': teclado as PdvDesignResolved,
};
