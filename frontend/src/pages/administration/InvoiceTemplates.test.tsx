import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { TemplateRecord, TemplateList } from "../../api/administrationInvoices";
import { answerEmptyTableOfContents } from "../../test/emptyTableOfContents";

const me = (grants: string[]) => ({
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants,
  },
});

const LIST = {
  context: { structures: [{ id: 1, name: "Semisto ASBL" }], structure: null, fiscal_year: 2026, fiscal_years: [{ year: 2026, closing: false }], admin: false },
  bar: { home: { key: "overview", label: "Accueil", url: "/app/administration" }, groups: [], settings: [] },
  structures: [
    {
      id: 1, name: "Semisto ASBL", template: { id: 5, subject: "{document} · {structure}", body: "<p>Bonjour</p>", updated_at: "2026-11-01T10:00:00Z" },
      poles: [
        { id: 3, name: "Design", template: null },
        { id: 4, name: "Academy", template: { id: 6, subject: "Votre facture", body: "<p>Merci</p>", updated_at: "2026-11-02T10:00:00Z" } },
      ],
    },
  ],
  default: { subject: "{document} · {structure}", body: "<p>Bonjour,</p>" },
  variables: ["document", "client", "numero", "montant"],
} as unknown as TemplateList;

const PREVIEW = { subject: "Facture 41 · Semisto ASBL", html: "<p>Bonjour Association Exemple</p>", invoice: "Facture 41 · Atelier" };
const TEMPLATE: TemplateRecord = { structure_id: 1, pole_id: 4, own: true, subject: "Votre facture", body: "<p>Merci</p>", preview: PREVIEW };

type Call = { url: string; method: string; body?: string };

function stub(grants = ["administratio"], putRefusal = false) {
  const calls: Call[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      calls.push({ url, method: init?.method ?? "GET", body: init?.body as string | undefined });
      const ok = (body: unknown, s = 200) => Promise.resolve(new Response(body === null ? null : JSON.stringify(body), { status: s }));
      if (url.endsWith("/me")) return ok(me(grants));
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      if (url.includes("/invoice-templates/template")) return ok({ template: TEMPLATE });
      if (url.includes("/invoice-templates/preview")) return ok({ preview: { ...PREVIEW, subject: "Aperçu à jour" } });
      if (init?.method === "PUT" && putRefusal) return ok({ error: { code: "invalid", messages: ["Objet doit être rempli"], fields: { subject: ["doit être rempli"] } } }, 422);
      if (init?.method === "PUT") return ok({ template: { id: 6, subject: "x", body: "y", updated_at: "" } });
      if (init?.method === "DELETE") return ok(null, 204);
      if (url.includes("/my/administration/invoice-templates")) return ok({ administration_invoice_templates: LIST });
      return ok({});
    }),
  );
  return calls;
}

function renderPage(entry: string) {
  const router = createMemoryRouter(routes, { initialEntries: [entry] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return router;
}

describe("Administratif, Message des factures", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("une ligne par structure et par pôle, avec le message qui s'applique", async () => {
    stub();
    renderPage("/administration/invoice-templates");
    const section = (await screen.findByRole("heading", { name: "Semisto ASBL" })).closest("section")!;
    expect(within(section).getByText("Toutes les factures de Semisto ASBL").closest("li")).toHaveTextContent("Message propre");
    expect(within(section).getByText("Factures du pôle Design").closest("li")).toHaveTextContent("Message de la structure");
    expect(within(section).getByText("Factures du pôle Academy").closest("li")).toHaveTextContent("Message propre");
  });

  it("modifier un message : l'aperçu se relit, l'enregistrement part avec l'objet et le texte", async () => {
    const calls = stub();
    renderPage("/administration/invoice-templates?structure=1&pole=4");
    const form = await screen.findByTestId("edition-modele");
    expect(within(form).getByTestId("apercu-objet")).toHaveTextContent("Facture 41 · Semisto ASBL");
    fireEvent.change(within(form).getByRole("textbox", { name: "Objet" }), { target: { value: "Facture {numero}" } });
    fireEvent.click(within(form).getByRole("button", { name: "Actualiser l'aperçu" }));
    await waitFor(() => expect(within(form).getByTestId("apercu-objet")).toHaveTextContent("Aperçu à jour"));
    fireEvent.click(within(form).getByRole("button", { name: "Enregistrer le message" }));
    await waitFor(() => expect(calls.some((a) => a.method === "PUT")).toBe(true));
    const put = calls.find((a) => a.method === "PUT")!;
    expect(JSON.parse(put.body!)).toMatchObject({ structure_id: 1, pole_id: 4, subject: "Facture {numero}" });
  });

  it("un objet refusé par le serveur : l'erreur est rattachée au champ Objet", async () => {
    stub(["administratio"], true);
    renderPage("/administration/invoice-templates?structure=1&pole=4");
    const form = await screen.findByTestId("edition-modele");
    const object = within(form).getByRole("textbox", { name: /Objet/ });
    fireEvent.change(object, { target: { value: "" } });
    fireEvent.click(within(form).getByRole("button", { name: "Enregistrer le message" }));
    expect(await within(form).findByRole("alert")).toHaveTextContent("Objet doit être rempli");
    await waitFor(() => expect(object).toHaveAttribute("aria-invalid", "true"));
    expect(document.getElementById(object.getAttribute("aria-describedby")!)).toHaveTextContent("doit être rempli");
  });

  it("revenir au message par défaut : confirmation, puis suppression", async () => {
    const calls = stub();
    renderPage("/administration/invoice-templates?structure=1&pole=4");
    const form = await screen.findByTestId("edition-modele");
    fireEvent.click(within(form).getByRole("button", { name: "Revenir au message par défaut" }));
    expect(calls.some((a) => a.method === "DELETE")).toBe(false);
    fireEvent.click(within(await within(form).findByTestId("confirmer-reinitialisation")).getByRole("button", { name: "Revenir au message par défaut" }));
    await waitFor(() => expect(calls.some((a) => a.method === "DELETE")).toBe(true));
  });

  it("sans la lentille : l'accès réservé", async () => {
    stub([]);
    renderPage("/administration/invoice-templates");
    expect(await screen.findByRole("alert")).toHaveTextContent("Accès réservé");
  });
});
