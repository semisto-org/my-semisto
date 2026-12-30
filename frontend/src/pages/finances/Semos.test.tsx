import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { FinancesSemos } from "../../api/finances";
import { answerEmptyTableOfContents } from "../../test/emptyTableOfContents";

// Fictitious people and figures.
const me = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: ["financio"],
  },
};

const FRAME: FinancesSemos["frame"] = {
  structure_id: "1", structure_name: "Semisto ASBL", structures: [], empty: false, freshness: { state: "unknown" },
  nav: [{ key: "semos", label: "Les Semos", url: "/app/finances/semos?structure_id=1", current: true }], ask_url: null,
};

const PAGE: FinancesSemos = {
  frame: FRAME, title: "Les Semos", subtitle: "Pour tout le hub.", open: true,
  kpis: [
    { key: "circulation", label: "En circulation", value: "1 240 S", sub: "chez 12 membres", good: false },
    { key: "pot", label: "Pot commun", value: "300 S", sub: null, good: false },
    { key: "ratio", label: "Ratio", value: "0,8", sub: "cible 1", good: true },
    { key: "floor", label: "Plancher", value: "−20 S", sub: null, good: false },
  ],
  chain: { ok: true, text: "La chaîne des écritures est intacte." },
  flags: {
    labels: {
      title: "À relire", hint: "Ce que le contrôle de la nuit a retenu.", empty: "Rien à relire.", clear: "Valider", reject: "Écarter",
      note_label: "Un mot pour la personne", note_placeholder: "Elle le reçoit par email.", reject_submit: "Écarter la ligne", reviewed_title: "Déjà relues",
      own: "Ce sont tes heures : une autre personne du groupe de pilotage les valide ou les écarte.",
      own_alone: "Ce sont tes heures, et personne d'autre n'a le droit Finances. Demande à un admin du hub de confier le droit Finances à une autre personne.",
    },
    cleared: "Ligne validée : elle sera créditée la nuit prochaine.", rejected: "Ligne écartée : la personne reçoit ton mot.",
    note_required: "Écris un mot pour la personne.",
    to_review: [{ id: 7, user: "Tom Exemple", line: "12 h, 4 nov.", reason: "Plus de 10 h en un jour.", own: false, alone: false }],
    reviewed: [{ id: 3, user: "Zoé Exemple", line: "2 h, 1 nov.", cleared: true, decision: "Validée le 2 nov." }],
  },
  months: {
    title: "Mois par mois", hint: "Créés, échangés, fondus.",
    columns: { month: "Mois", created: "Créés", exchanged: "Échangés", melted: "Fondus", absorbed: "Absorbés", ratio: "Ratio" },
    rows: [{ month: "nov. 2026", created: "400 S", created_parts: "300 heures · 100 dons", exchanged: "120 S", melted: "10 S", absorbed: "0 S", ratio: "0,3" }],
    total: { label: "Total", created: "400 S", exchanged: "120 S", melted: "10 S", absorbed: "0 S", ratio: "0,3" },
  },
  poles: { title: "Par pôle", empty: "Rien.", items: [{ label: "Design Lab", color: "#5b8c3a", value: "200 S" }] },
  history: null,
};

function stub(page: FinancesSemos, patch?: (url: string, init: RequestInit) => Response) {
  const calls: { url: string; init?: RequestInit }[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      calls.push({ url, init });
      const ok = (body: unknown) => Promise.resolve(new Response(JSON.stringify(body), { status: 200 }));
      if (url.endsWith("/me")) return ok(me);
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      if (url.includes("/financio/semos/flags/") && patch) return Promise.resolve(patch(url, init ?? {}));
      if (url.includes("/my/finances/semos")) return ok({ finances_semos: page });
      return ok({});
    }),
  );
  return calls;
}

function renderPage(entry = "/finances/semos") {
  const router = createMemoryRouter(routes, { initialEntries: [entry] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return router;
}

describe("Finances, Les Semos", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("the totals, the chain, the months and the pôles, for the whole hub", async () => {
    const calls = stub(PAGE);
    renderPage("/finances/semos?structure_id=1");
    const h1 = await screen.findByRole("heading", { level: 1, name: "Les Semos" });
    await waitFor(() => expect(h1).toHaveFocus());
    expect(calls.some((c) => c.url.endsWith("/my/finances/semos?structure_id=1"))).toBe(true);
    expect(screen.getByTestId("finances-semos-ratio")).toHaveTextContent("0,8");
    expect(screen.getByText("La chaîne des écritures est intacte.")).toBeInTheDocument();
    const month = screen.getByRole("region", { name: "Tableau : Mois par mois" });
    expect(within(month).getByRole("rowheader", { name: "nov. 2026" })).toBeInTheDocument();
    expect(within(month).getByText("300 heures · 100 dons")).toBeInTheDocument();
    expect(screen.getByText("Design Lab")).toBeInTheDocument();
    expect(screen.getByText("Validée le 2 nov.")).toBeInTheDocument();
  });

  it("validates a flagged line, announces it and gives the focus back to the section", async () => {
    const calls = stub(PAGE, () => new Response(JSON.stringify({ flag: { id: 7 } }), { status: 200 }));
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: /^Valider\s*: Tom Exemple, 12 h, 4 nov\.$/ }));
    await waitFor(() => expect(screen.getByTestId("finances-semos-status")).toHaveTextContent("Ligne validée"));
    expect(screen.getByRole("heading", { level: 2, name: "À relire" })).toHaveFocus();
    const patch = calls.find((c) => c.url.includes("/financio/semos/flags/7/clear"));
    expect(patch?.init?.method).toBe("PATCH");
  });

  it("rejecting asks for a word: an empty one is refused on the field, a written one is sent", async () => {
    const calls = stub(PAGE, () => new Response(JSON.stringify({ flag: { id: 7 } }), { status: 200 }));
    renderPage();
    const dismiss = await screen.findByRole("button", { name: /^Écarter\s*: Tom Exemple/ });
    expect(dismiss).toHaveAttribute("aria-expanded", "false");
    fireEvent.click(dismiss);
    expect(dismiss).toHaveAttribute("aria-expanded", "true");
    const word = screen.getByRole("textbox", { name: "Un mot pour la personne" });
    expect(word).toHaveFocus();

    fireEvent.click(screen.getByRole("button", { name: "Écarter la ligne" }));
    expect(word).toHaveAttribute("aria-invalid", "true");
    expect(word).toHaveAccessibleDescription(/Écris un mot pour la personne\./);
    const alert = screen.getByRole("alert");
    expect(alert).toHaveTextContent("Écris un mot pour la personne.");
    fireEvent.click(screen.getByRole("button", { name: "Écarter la ligne" }));
    expect(screen.getByRole("alert")).not.toBe(alert);
    expect(calls.some((c) => c.url.includes("/flags/7/reject"))).toBe(false);

    fireEvent.change(word, { target: { value: "Merci de découper en deux jours." } });
    fireEvent.click(screen.getByRole("button", { name: "Écarter la ligne" }));
    await waitFor(() => expect(screen.getByTestId("finances-semos-status")).toHaveTextContent("Ligne écartée"));
    const sending = calls.find((c) => c.url.includes("/flags/7/reject"));
    expect(JSON.parse(String(sending?.init?.body))).toEqual({ note: "Merci de découper en deux jours." });
  });

  it("Escape closes the word and gives the focus back to « Écarter »", async () => {
    stub(PAGE);
    renderPage();
    const dismiss = await screen.findByRole("button", { name: /^Écarter\s*: Tom Exemple/ });
    fireEvent.click(dismiss);
    const word = screen.getByRole("textbox", { name: "Un mot pour la personne" });
    fireEvent.keyDown(word, { key: "Escape" });
    expect(screen.queryByRole("textbox", { name: "Un mot pour la personne" })).toBeNull();
    expect(dismiss).toHaveFocus();
  });

  it("a line someone already reviewed: the server's refusal is said and takes the focus", async () => {
    stub(PAGE, () => new Response(JSON.stringify({ error: { code: "already_reviewed", message: "Cette ligne a déjà été relue." } }), { status: 409 }));
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: /^Valider\s*: Tom Exemple/ }));
    const alert = await screen.findByRole("alert");
    expect(alert).toHaveTextContent("Cette ligne a déjà été relue.");
    await waitFor(() => expect(alert).toHaveFocus());
  });

  it("one's own flagged line: shown, without any gesture, with the reason why", async () => {
    const calls = stub({
      ...PAGE,
      flags: {
        ...PAGE.flags!,
        to_review: [
          { id: 8, user: "Léa Martin", line: "13 h, 5 nov.", reason: "Plus de 12 h en un jour.", own: true, alone: false },
          ...PAGE.flags!.to_review,
        ],
      },
    });
    renderPage();
    const rows = await screen.findAllByTestId("finances-semos-flag");
    expect(rows).toHaveLength(2);
    const [mine, other] = rows as [HTMLElement, HTMLElement];
    expect(within(mine).getByText("Léa Martin")).toBeInTheDocument();
    expect(within(mine).getByTestId("finances-semos-flag-own")).toHaveTextContent("Ce sont tes heures : une autre personne du groupe de pilotage les valide ou les écarte.");
    expect(within(mine).queryByRole("button")).toBeNull();
    expect(screen.queryByRole("button", { name: /Léa Martin/ })).toBeNull();
    // Someone else's line keeps its two gestures.
    expect(within(other).getByRole("button", { name: /^Valider\s*: Tom Exemple/ })).toBeInTheDocument();
    expect(within(other).getByRole("button", { name: /^Écarter\s*: Tom Exemple/ })).toBeInTheDocument();
    expect(calls.some((c) => c.url.includes("/flags/8/"))).toBe(false);
  });

  it("one's own line and nobody else holds the Finances right: says what to do", async () => {
    stub({
      ...PAGE,
      flags: { ...PAGE.flags!, to_review: [{ id: 8, user: "Léa Martin", line: "13 h, 5 nov.", reason: "Plus de 12 h en un jour.", own: true, alone: true }] },
    });
    renderPage();
    const row = await screen.findByTestId("finances-semos-flag");
    expect(within(row).getByTestId("finances-semos-flag-own")).toHaveTextContent("Demande à un admin du hub de confier le droit Finances à une autre personne.");
    expect(within(row).queryByRole("button")).toBeNull();
  });

  it("the server refuses one's own line (403 own_flag): the refusal is said and takes the focus, not the body", async () => {
    stub(PAGE, () =>
      new Response(JSON.stringify({ error: { code: "own_flag", message: "Tu ne peux ni valider ni écarter tes propres heures : une autre personne doit le faire." } }), {
        status: 403,
      }),
    );
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: /^Valider\s*: Tom Exemple/ }));
    const alert = await screen.findByRole("alert");
    expect(alert).toHaveTextContent("Tu ne peux ni valider ni écarter tes propres heures");
    await waitFor(() => expect(alert).toHaveFocus());
    expect(document.activeElement).not.toBe(document.body);
  });

  it("not open in this hub: says so, nothing else", async () => {
    stub({ frame: FRAME, title: "Les Semos", subtitle: "", open: false, not_open: "Les Semos ne sont pas encore ouverts dans ce hub." });
    renderPage();
    await screen.findByText("Les Semos ne sont pas encore ouverts dans ce hub.");
    expect(screen.queryByRole("heading", { level: 2, name: "À relire" })).toBeNull();
  });
});
