import { parseDesign } from './validate';
import { models } from './models';
export function resolveDesign(doc?: unknown) {
  return parseDesign(doc, false) ?? structuredClone(models.classico);
}
