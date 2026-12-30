import { act, fireEvent, screen, waitFor } from "@testing-library/react";
import { expect, vi } from "vitest";
import { answerEmptyTableOfContents } from "./emptyTableOfContents";

// Le banc commun de `ui/Echec` sur un écran : le premier chargement échoue,
// le nouvel essai est retenu le temps de vérifier que « Réessayer » reste
// monté, occupé, avec le focus, puis échoue encore.
export function stubRetainedFailure(me: unknown) {
  let relacher: () => void = () => {};
  let attempts = 0;
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation(async (url: string) => {
      if (url.endsWith("/me")) return new Response(JSON.stringify(me), { status: 200 });
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      attempts += 1;
      if (attempts > 1) await new Promise<void>((r) => (relacher = r));
      return new Response(JSON.stringify({ error: { code: "boom" } }), { status: 422 });
    }),
  );
  return { relacher: () => relacher() };
}

export async function probeRetry({ alerte: alert, chargement: loading, relacher }: { alerte: string; chargement: string; relacher: () => void }) {
  const button = await screen.findByRole("button", { name: "Réessayer" });
  button.focus();
  fireEvent.click(button);
  // Pendant l'essai : le même bouton, occupé, garde le focus ; pas de « Chargement ».
  await waitFor(() => expect(button.getAttribute("aria-disabled")).toBe("true"));
  expect(button.textContent).toBe("Nouvel essai…");
  expect(document.activeElement).toBe(button);
  expect(screen.queryByText(loading)).toBeNull();
  await act(async () => relacher());
  await waitFor(() => expect(button.getAttribute("aria-disabled")).toBeNull());
  expect(button.isConnected).toBe(true);
  expect(document.activeElement).toBe(button);
  expect(screen.getByRole("alert").textContent).toContain(alert);
}
