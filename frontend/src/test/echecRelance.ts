import { act, fireEvent, screen, waitFor } from "@testing-library/react";
import { expect, vi } from "vitest";
import { repondreSommaireVide } from "./sommaireVide";

// Le banc commun de `ui/Echec` sur un écran : le premier chargement échoue,
// le nouvel essai est retenu le temps de vérifier que « Réessayer » reste
// monté, occupé, avec le focus, puis échoue encore.
export function stubEchecRetenu(me: unknown) {
  let relacher: () => void = () => {};
  let essais = 0;
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation(async (url: string) => {
      if (url.endsWith("/me")) return new Response(JSON.stringify(me), { status: 200 });
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      essais += 1;
      if (essais > 1) await new Promise<void>((r) => (relacher = r));
      return new Response(JSON.stringify({ error: { code: "boom" } }), { status: 422 });
    }),
  );
  return { relacher: () => relacher() };
}

export async function eprouverReessayer({ alerte, chargement, relacher }: { alerte: string; chargement: string; relacher: () => void }) {
  const bouton = await screen.findByRole("button", { name: "Réessayer" });
  bouton.focus();
  fireEvent.click(bouton);
  // Pendant l'essai : le même bouton, occupé, garde le focus ; pas de « Chargement ».
  await waitFor(() => expect(bouton.getAttribute("aria-disabled")).toBe("true"));
  expect(bouton.textContent).toBe("Nouvel essai…");
  expect(document.activeElement).toBe(bouton);
  expect(screen.queryByText(chargement)).toBeNull();
  await act(async () => relacher());
  await waitFor(() => expect(bouton.getAttribute("aria-disabled")).toBeNull());
  expect(bouton.isConnected).toBe(true);
  expect(document.activeElement).toBe(bouton);
  expect(screen.getByRole("alert").textContent).toContain(alerte);
}
