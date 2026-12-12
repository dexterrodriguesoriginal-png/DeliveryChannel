export function quantity(text: string, weight: boolean) {
  const value = Number(text.replace(',', '.'));
  if (
    weight
      ? !/^\d+([.,]\d{1,3})?$/.test(text) || value < 0.001 || value > 9999.999
      : !/^\d+$/.test(text) || value < 1 || value > 999
  )
    throw new Error(
      weight
        ? 'Informe de 0,001 a 9999,999 com até três casas decimais.'
        : 'Informe uma quantidade inteira de 1 a 999.',
    );
  return value;
}
export const displayQty = (value: number, weight: boolean) =>
  value.toLocaleString('pt-BR', { useGrouping: false, minimumFractionDigits: weight ? 3 : 0 });
