import type { CashSession, DeviceContext, MySession, Operator } from '../device/pdvDeviceApi';

type Access = { ctx: DeviceContext; operator: Operator };
export type Phase =
  | { kind: 'loading' | 'disabled' | 'denied' }
  | { kind: 'error'; message: string }
  | { kind: 'pair' | 'revoked'; notice?: string }
  | { kind: 'login' | 'display'; ctx: DeviceContext }
  | (Access & { kind: 'open'; info: MySession })
  | (Access & { kind: 'ready'; session: CashSession })
  | (Access & { kind: 'locked' });

export type State = { phase: Phase; online: boolean };
type Action =
  | { type: 'network'; online: boolean }
  | { type: 'lock' }
  | { type: 'resolved'; phase: Phase }
  | { type: 'opened'; session: CashSession };

export function reduce(state: State, action: Action): State {
  const { phase } = state;
  switch (action.type) {
    case 'network': return { ...state, online: action.online };
    case 'resolved': return { ...state, phase: action.phase };
    case 'lock':
      return phase.kind === 'open' || phase.kind === 'ready'
        ? { ...state, phase: { kind: 'locked', ctx: phase.ctx, operator: phase.operator } } : state;
    case 'opened':
      return phase.kind === 'open'
        ? { ...state, phase: { kind: 'ready', ctx: phase.ctx, operator: phase.operator, session: action.session } } : state;
  }
}
