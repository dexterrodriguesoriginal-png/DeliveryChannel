// @vitest-environment happy-dom
import { it, expect, vi } from "vitest";
import { render, screen, fireEvent, waitFor } from "@testing-library/react";
import { OperationMode } from "./OperationMode";
import { supabase } from "../../../lib/supabase";
vi.mock("../../../lib/supabase", () => ({
  supabase: {
    rpc: vi.fn(async (_, args) => ({ data: { mode: args.p_mode ?? "TEAM" } })),
  },
}));
it("carrega Equipe e persiste as duas mudanças de modo na loja", async () => {
  render(<OperationMode tenant="loja" />);
  for (const text of ["Equipe / Turnos", "Solo", "Equipe / Turnos"]) {
    const button = screen.getByText(text);
    await waitFor(() => expect(button.hasAttribute("disabled")).toBe(false));
    if (button.getAttribute("aria-pressed") !== "true") fireEvent.click(button);
    await waitFor(() =>
      expect(button.getAttribute("aria-pressed")).toBe("true"),
    );
  }
  expect(supabase.rpc).toHaveBeenCalledWith("pdv_mobile_settings", {
    p_tenant: "loja",
    p_mode: "SOLO",
  });
  expect(supabase.rpc).toHaveBeenLastCalledWith("pdv_mobile_settings", {
    p_tenant: "loja",
    p_mode: "TEAM",
  });
});
