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
  family: ['inherit', 'system-ui', 'Arial', 'Inter', 'Roboto'],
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
type Fields<T> = {
  [K in keyof T]: K extends 'logo_dark' | 'slide_id'
    ? string | null
    : K extends 'logo'
      ? T[K] extends { motion: string }
        ? Fields<T[K]>
        : string | null
      : K extends 'motion'
        ? T extends { show_name: boolean }
          ? Options['logoMotion'][number]
          : Options['motion'][number]
        : K extends keyof Options
          ? Options[K][number]
          : T[K] extends object
            ? Fields<T[K]>
            : T[K];
};
export type PdvDesignResolved = Fields<typeof model>;
type PartialTree<T> = { [K in keyof T]?: T[K] extends object ? PartialTree<T[K]> : T[K] };
export type PdvDesignOverrides = PartialTree<PdvDesignResolved>;
export interface PdvDesign {
  schema_version: 1;
  model_id: 'classico';
  overrides: PdvDesignOverrides;
}
