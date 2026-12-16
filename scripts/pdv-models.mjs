import { readFileSync, readdirSync, writeFileSync } from 'node:fs';
const dir = 'src/pdv/design/models/';
const path = 'supabase/migrations/20261227000100_pdv_e31_models.sql';
const files = readdirSync(dir).filter(name => name.endsWith('.json'));
const cases = files.map(file => {
  const id = file.slice(0,-5);
  const json = JSON.stringify(JSON.parse(readFileSync(dir + file))).replaceAll("'", "''");
  return "  WHEN '" + id + "' THEN " + (id === 'classico' ? 'public._pdv_design_default()' : "'" + json + "'::jsonb");
});
const original = readFileSync(path,'utf8');
const sql = original.replace(/-- BEGIN presets[^]*?-- END presets/, () =>
  ['-- BEGIN presets', ...cases, '-- END presets'].join('\n'));
if (process.argv.includes('--check')) {
  if (original !== sql || !sql.includes(cases.join('\n'))) throw Error('Regere os modelos SQL');
} else writeFileSync(path,sql);
