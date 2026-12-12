import { toPdvError } from '../pdvErrors';

export function paymentError(error: unknown) {
  const { code, message } = toPdvError(error);
  switch (code) {
    case 'PAYMENT_TOTAL_MISMATCH':
      return { action: 'refresh', message: 'O total mudou. Confira os valores e tente de novo.' };
    case 'DISCOUNT_FORBIDDEN':
      return { action: 'coupon', message: 'Você não tem permissão para aplicar este cupom.' };
    case 'CASH_SESSION_REQUIRED':
      return { action: 'session', message: 'O caixa está fechado. Abra o caixa para continuar.' };
    case 'PRODUCT_UNAVAILABLE':
    case 'PRODUCT_NOT_FOUND':
    case 'OUT_OF_STOCK':
    case 'ADICIONAIS_INVALIDOS':
    case 'ADICIONAL_INDISPONIVEL':
      return { action: 'cart', message };
    case 'IDEMPOTENCY_CONFLICT':
      return { action: 'conflict', message: 'Já existe uma venda com esta identificação. Confira o pedido antes de cobrar novamente.' };
    case 'RATE_LIMITED':
      return { action: 'edit', message: 'Aguarde alguns instantes e tente de novo.' };
    case 'POS_FORBIDDEN':
      return { action: 'edit', message: 'Você não tem permissão para vender.' };
    default:
      if (code.startsWith('INVALID_')) return { action: 'edit', message };
      if (code.startsWith('COUPON_')) return { action: 'coupon', message };
      return { action: 'retry', message: 'Não foi possível confirmar a venda. Verifique a conexão e tente de novo sem alterar os valores.' };
  }
}
