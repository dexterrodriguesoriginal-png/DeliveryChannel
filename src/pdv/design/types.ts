import model from './models/classico.json';

export const choices = {
  shell: ['TOP_TABS', 'SIDE_RAIL', 'BOTTOM_BAR', 'THREE_COLUMN', 'STAGE'],
  order_side: ['RIGHT', 'LEFT'],
  catalog: ['GRID', 'LIST', 'PHOTO_WALL', 'BIG_TOUCH'],
  categories: ['TABS_TOP', 'RAIL_LEFT', 'CHIPS', 'NONE'],
  total: ['ORDER_FOOTER', 'HEADER_BAND', 'HERO', 'FLOATING'],
  fkeys: ['COLUMN', 'BAR', 'MENU'],
  rest_panel: ['LOGO', 'PRODUCTS'],
  density: ['COMFORT', 'COMPACT'],
  tile: ['CARD', 'FLAT', 'OUTLINE', 'PHOTO_FULL'],
  family: ['inherit', 'system-ui', 'Arial', 'Inter', 'Roboto', 'serif', 'monospace'],
  numeric: ['TABULAR', 'MONO'],
  mode: ['DARK', 'LIGHT'],
  motion: ['NONE', 'SUBTLE', 'LIVELY'],
  content: ['LOGO', 'IMAGES', 'VIDEO', 'OFF'],
  timeout_seconds: [0, 15, 30, 60],
  after_sale_seconds: [5],
  sound: ['MUTED', 'ON'],
  logoMotion: ['FLOAT', 'NONE'],
} as const;
type Options = typeof choices;
type Option<K extends keyof Options> = Options[K][number];
type Section<T> = { [K in keyof T]: K extends keyof Options ? Option<K> : T[K] };

export type PdvDesignResolved = {
  layout: Section<typeof model.layout>;
  shape: Section<typeof model.shape>;
  type: Section<typeof model.type>;
  colors: Section<typeof model.colors>;
  motion: Option<'motion'>;
  brand: { name: string; tagline: string; logo: string | null; logo_dark: string | null };
  screensaver: {
    content: Option<'content'>;
    timeout_seconds: Option<'timeout_seconds'>;
    after_sale_seconds: Option<'after_sale_seconds'>;
    sound: Option<'sound'>;
    volume: number;
    logo: { show_name: boolean; show_tagline: boolean; motion: Option<'logoMotion'> };
    images: typeof model.screensaver.images;
    video: { slide_id: string | null };
  };
};
type PartialTree<T> = { [K in keyof T]?: T[K] extends object ? PartialTree<T[K]> : T[K] };
export type PdvDesignOverrides = PartialTree<PdvDesignResolved>;
export interface PdvDesign {
  schema_version: 1;
  model_id: keyof typeof import('./models').models;
  overrides: PdvDesignOverrides;
}
