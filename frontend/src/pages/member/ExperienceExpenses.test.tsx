import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { ExperienceExpenses } from "../../api/memberExperience";
import { answerEmptyTableOfContents } from "../../test/emptyTableOfContents";

const sendings = vi.hoisted(() => ({ fichiers: [] as File[] }));
vi.mock("../../api/directUpload", async (original) => ({
  ...(await original<typeof import("../../api/directUpload")>()),
  sendFile: vi.fn(async (f: File) => {
    sendings.fichiers.push(f);
    return "signe-1";
  }),
}));

const ME = {
  me: {
    id: 1,
    name: "Léa Martin",
    first_name: "Léa",
    last_name: "Martin",
    email: "lea@exemple.org",
    kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
  },
};

const FEES: ExperienceExpenses = {
  activity_id: 7,
  title: "Frais",
  subtitle: "Greffer ses fruitiers",
  back: { label: "Retour à la session", href: "/app/member/experience/7" },
  mine_title: "Mes frais",
  total: "Total : 38,50 €",
  none: "Aucun frais encodé pour l'instant.",
  items: [{ id: 3, name: "Porte-greffes", unplanned: null, meta: "Pépinière X · 5 octobre 2026 · en traitement", amount: "38,50 €", can_destroy: true }],
  destroy_label: "Retirer",
  destroy_confirm: "Retirer ce frais ?",
  planned_title: "Frais prévus dans ma proposition",
  planned: ["Porte-greffes · 40,00 €"],
  cap_hint: "Semisto te rembourse tes frais sur la recette hors TVA de l'activité.",
  form: {
    title: "Encoder un frais",
    planned_label: "Ce frais correspond à",
    choose: "Choisir…",
    options: [
      { value: "0", label: "Porte-greffes (40,00 €)" },
      { value: "unplanned", label: "Un frais non prévu" },
    ],
    name_label: "Libellé",
    name_placeholder: "Porte-greffes (20 pièces)",
    supplier_label: "Fournisseur",
    date_label: "Date",
    date_default: "2027-03-13",
    amount_label: "Montant payé TVAC (€)",
    document_label: "Justificatif (photo ou PDF)",
    unplanned_hint: "Un frais qui n'était pas dans ta proposition est marqué « non prévu ».",
    submit_label: "Encoder le frais",
  },
};

type Call = { url: string; method: string; body: unknown };

function stubFetch(f: ExperienceExpenses | number, write?: { status: number; json: unknown }) {
  const calls: Call[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      if (url.endsWith("/me")) return Promise.resolve(new Response(JSON.stringify(ME), { status: 200 }));
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      if (init?.method && init.method !== "GET") {
        calls.push({ url, method: init.method, body: init.body ? JSON.parse(String(init.body)) : null });
        return Promise.resolve(new Response(JSON.stringify(write?.json ?? {}), { status: write?.status ?? 200 }));
      }
      if (typeof f === "number") return Promise.resolve(new Response(JSON.stringify({ error: { code: "not_found" } }), { status: f }));
      return Promise.resolve(new Response(JSON.stringify({ experience_expenses: f }), { status: 200 }));
    }),
  );
  return calls;
}

function renderAt(path: string) {
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={createMemoryRouter(routes, { initialEntries: [path] })} />
    </QueryClientProvider>,
  );
}

afterEach(() => {
  cleanup();
  vi.unstubAllGlobals();
  sendings.fichiers = [];
});

describe("Les frais d'une session", () => {
  it("mes frais, leur total, les frais prévus ; le retour à la session", async () => {
    stubFetch(FEES);
    renderAt("/member/experience/7/expenses");
    await waitFor(() => expect(document.activeElement?.textContent).toBe("Frais"));
    expect(screen.getByRole("link", { name: "Retour à la session" }).getAttribute("href")).toBe("/member/experience/7");
    const row = screen.getByTestId("experience-frais-ligne");
    expect(row.textContent).toContain("Porte-greffes");
    expect(row.textContent).toContain("38,50 €");
    expect(screen.getByTestId("experience-frais-total").textContent).toBe("Total : 38,50 €");
    expect(screen.getByText("Porte-greffes · 40,00 €")).toBeTruthy();
  });

  it("encoder : les champs exigés d'abord, puis le justificatif part, le frais est encodé et annoncé", async () => {
    const reread = { ...FEES, items: [...FEES.items, { ...FEES.items[0]!, id: 4, name: "Ficelle", unplanned: "non prévu", amount: "6,00 €" }] };
    const calls = stubFetch(FEES, {
      status: 201,
      json: { experience_expenses: reread, notice: "Frais encodé : la comptabilité te le remboursera avec ton décompte." },
    });
    renderAt("/member/experience/7/expenses");
    const block = await screen.findByTestId("experience-encoder-frais");
    // Le statut d'envoi est là dès le départ, vide : seul son texte change.
    expect(within(block).getByTestId("experience-frais-envoi").textContent).toBe("");
    const planned = within(block).getByLabelText("Ce frais correspond à", { exact: false });
    fireEvent.click(within(block).getByRole("button", { name: "Encoder le frais" }));
    expect((await within(block).findByRole("alert")).textContent).toBe(
      "Dis à quel frais prévu il correspond, ou choisis « Un frais non prévu ». Indique le montant payé. Joins le justificatif (photo ou PDF).",
    );
    expect(document.activeElement).toBe(planned);
    expect(planned.getAttribute("aria-invalid")).toBe("true");
    expect(calls).toHaveLength(0);

    fireEvent.change(planned, { target: { value: "unplanned" } });
    fireEvent.change(within(block).getByLabelText("Libellé"), { target: { value: "Ficelle" } });
    fireEvent.change(within(block).getByLabelText("Montant payé TVAC (€)", { exact: false }), { target: { value: "6" } });
    const text = new File(["x"], "note.txt", { type: "text/plain" });
    const receipt = within(block).getByLabelText("Justificatif (photo ou PDF)", { exact: false });
    fireEvent.change(receipt, { target: { files: [text] } });
    fireEvent.click(within(block).getByRole("button", { name: "Encoder le frais" }));
    await waitFor(() => expect(within(block).getByRole("alert").textContent).toBe("Le justificatif doit être une image ou un PDF de 15 Mo au plus."));
    expect(document.activeElement).toBe(receipt);

    const ticket = new File(["%PDF"], "ticket.pdf", { type: "application/pdf" });
    fireEvent.change(receipt, { target: { files: [ticket] } });
    fireEvent.click(within(block).getByRole("button", { name: "Encoder le frais" }));
    await waitFor(() =>
      expect(screen.getByTestId("experience-frais-annonce").textContent).toBe("Frais encodé : la comptabilité te le remboursera avec ton décompte."),
    );
    expect(sendings.fichiers).toEqual([ticket]);
    expect(calls).toEqual([
      {
        url: expect.stringMatching(/\/my\/experience\/7\/expenses$/),
        method: "POST",
        body: { planned_cost: "unplanned", name: "Ficelle", supplier: "", invoice_date: "2027-03-13", amount: "6", document: "signe-1" },
      },
    ]);
    expect(screen.getAllByTestId("experience-frais-ligne")).toHaveLength(2);
    expect(screen.getByTestId("experience-frais-non-prevu").textContent).toBe("non prévu");
    expect((planned as HTMLSelectElement).value).toBe("");
  });

  it("retirer : une confirmation dans la page, puis le frais part ; un frais verrouillé se dit avec la phrase du serveur", async () => {
    const calls = stubFetch(FEES, { status: 200, json: { experience_expenses: { ...FEES, items: [] }, notice: "Frais retiré." } });
    renderAt("/member/experience/7/expenses");
    fireEvent.click(await screen.findByRole("button", { name: "Retirer « Porte-greffes »" }));
    const confirmation = screen.getByTestId("experience-frais-confirmation");
    expect(document.activeElement).toBe(within(confirmation).getByRole("button", { name: "Retirer" }));
    fireEvent.click(within(confirmation).getByRole("button", { name: "Retirer" }));
    await waitFor(() => expect(screen.getByTestId("experience-frais-annonce").textContent).toBe("Frais retiré."));
    expect(calls).toEqual([{ url: expect.stringMatching(/\/my\/experience\/7\/expenses\/3$/), method: "DELETE", body: null }]);
    expect(screen.getByText("Aucun frais encodé pour l'instant.")).toBeTruthy();
    expect(document.activeElement?.textContent).toBe("Mes frais");
    cleanup();
    vi.unstubAllGlobals();

    const lock = "Ce frais est déjà traité par la comptabilité : écris à formations@semisto.org pour le modifier.";
    stubFetch(FEES, { status: 422, json: { error: { code: "locked", message: lock } } });
    renderAt("/member/experience/7/expenses");
    const remove = await screen.findByRole("button", { name: "Retirer « Porte-greffes »" });
    fireEvent.click(remove);
    fireEvent.click(within(screen.getByTestId("experience-frais-confirmation")).getByRole("button", { name: "Retirer" }));
    expect((await screen.findByRole("alert")).textContent).toBe(lock);
    expect(document.activeElement).toBe(remove);
  });

  it("un refus du serveur sur la date se dit sur le champ Date, qui prend le focus", async () => {
    const sentence = "La date doit être une date réelle, entre 2000 et l'an prochain.";
    stubFetch(FEES, { status: 422, json: { error: { code: "invalid_expense", message: sentence, fields: ["invoice_date"] } } });
    renderAt("/member/experience/7/expenses");
    const block = await screen.findByTestId("experience-encoder-frais");
    fireEvent.change(within(block).getByLabelText("Ce frais correspond à", { exact: false }), { target: { value: "0" } });
    fireEvent.change(within(block).getByLabelText("Montant payé TVAC (€)", { exact: false }), { target: { value: "6" } });
    fireEvent.change(within(block).getByLabelText("Justificatif (photo ou PDF)", { exact: false }), {
      target: { files: [new File(["%PDF"], "t.pdf", { type: "application/pdf" })] },
    });
    fireEvent.click(within(block).getByRole("button", { name: "Encoder le frais" }));
    expect((await within(block).findByRole("alert")).textContent).toBe(sentence);
    const date = within(block).getByLabelText("Date");
    expect(document.activeElement).toBe(date);
    expect(date.getAttribute("aria-invalid")).toBe("true");
  });

  it("une session qui n'est pas la mienne est introuvable", async () => {
    stubFetch(404);
    renderAt("/member/experience/99/expenses");
    expect(await screen.findByRole("heading", { level: 1, name: /introuvable/i })).toBeTruthy();
  });
});
