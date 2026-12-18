import { useEffect, useState } from "react";
import { supabase } from "../../../lib/supabase";

export function OperationMode({ tenant }: { tenant: string }) {
  const [mode, setMode] = useState<string>();
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState(false);
  async function sync(next?: string) {
    setBusy(true);
    try {
      const { data, error } = await supabase.rpc("pdv_mobile_settings", {
        p_tenant: tenant,
        p_mode: next,
      });
      if (error) throw error;
      setMode(data.mode);
      setError(false);
    } catch {
      setError(true);
    } finally {
      setBusy(false);
    }
  }
  useEffect(() => {
    void sync();
  }, [tenant]);
  return (
    <section className="my-4 rounded-2xl border p-5">
      <h3 className="font-bold">Modo de operação do PDV</h3>
      <p className="my-2 text-sm">
        No Solo, sua sessão de dono abre o PDV pareado. Em Equipe, cada operador
        entra com usuário e senha e pode desbloquear com PIN. Abra e feche o
        caixa a cada turno para conferir vendas e diferenças por operador.
      </p>
      <div className="flex flex-wrap gap-3">
        {["SOLO", "TEAM"].map((m) => (
          <button
            type="button"
            key={m}
            disabled={busy || !mode}
            aria-pressed={mode === m}
            className="rounded-xl border px-4 py-2 aria-pressed:bg-emerald-800 aria-pressed:text-white"
            onClick={() => sync(m)}
          >
            {m === "TEAM" ? "Equipe / Turnos" : "Solo"}
          </button>
        ))}
        <a className="p-2 underline" href="/#/painel/est-team">
          Criar operador
        </a>
        <a className="p-2 underline" href="/#/painel/est-reports">
          Relatórios de caixa
        </a>
      </div>
      {error && (
        <button type="button" onClick={() => sync()}>
          Modo indisponível. Tentar novamente
        </button>
      )}
    </section>
  );
}
