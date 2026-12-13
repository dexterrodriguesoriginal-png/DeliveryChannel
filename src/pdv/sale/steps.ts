export type Step = 'Produtos' | 'Carrinho' | 'Pagamento';
export function transition(step: Step, event: 'next' | 'back' | 'add' | 'done', count: number): Step {
  if (event === 'done') return 'Produtos';
  if (event === 'back') return step === 'Pagamento' ? 'Carrinho' : 'Produtos';
  if (event !== 'next') return step;
  if (step === 'Produtos') return 'Carrinho';
  return count ? 'Pagamento' : step;
}
