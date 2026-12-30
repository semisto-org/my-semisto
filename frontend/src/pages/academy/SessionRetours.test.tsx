import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { RetoursSession } from "../../api/academySessionRetours";
import { repondreSommaireVide } from "../../test/sommaireVide";

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
  },
};

const onglet = (cle: string, libelle: string, url: string) => ({ cle, libelle, url, compte: null, solde_cents: null });
const notes = [1, 2, 3, 4, 5].map((n) => ({ value: n, label: `${n} / 5` }));

const AVEC: RetoursSession = {
  id: 4,
  entete: {
    session: {
      projet_id: 11, nom: "Concevoir sa forêt comestible", parcours: { cle: "open", libelle: "Inscriptions ouvertes" }, type: null,
      du: "2027-01-09", au: "2027-01-10", lieu: "Les 4 Sources", animateurs: [], annulee: false, jour_j: null,
    },
    onglets: [onglet("inscrits", "Inscrit·es", "/app/academy/sessions/4"), onglet("feedbacks", "Retours", "/app/academy/sessions/4/feedback")],
    reglages: "/app/academy/sessions/4/settings",
  },
  can_write: true,
  notes,
  seances: [
    {
      id: 31, label: "Week-end 1 · 9 janv. 2027", count_label: "1 retour",
      retours: [{ id: 81, rating: 4, rating_label: "4 / 5", recommend: true, recommend_label: "Recommande", comment: "Très clair.", date_label: "10 janv. 2027" }],
    },
    { id: 32, label: "Week-end 2 · 6 févr. 2027", count_label: "Aucun retour", retours: [] },
  ],
};

type Appel = { url: string; method: string; body: unknown };

function stub({ donnees = AVEC, refus }: { donnees?: RetoursSession; refus?: { status: number; code: string; field?: string } } = {}) {
  const appels: Appel[] = [];
  const etat = structuredClone(donnees);
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      const ok = (corps: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(corps), { status: s }));
      if (url.endsWith("/me")) return ok(ME);
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      const chemin = url.replace(/^\/api\/v1/, "");
      const method = init.method ?? "GET";
      if (method !== "GET") {
        const body = init.body ? JSON.parse(String(init.body)) : undefined;
        appels.push({ url: chemin, method, body });
        if (refus) return ok({ error: { code: refus.code, ...(refus.field ? { field: refus.field } : {}) } }, refus.status);
        const s = etat.seances.find((x) => x.id === body.seance_id)!;
        s.retours.unshift({ id: 90 + appels.length, rating: body.rating, rating_label: `${body.rating} / 5`, recommend: body.would_recommend, recommend_label: null, comment: body.comment || null, date_label: "3 déc. 2026" });
        s.count_label = `${s.retours.length} retour${s.retours.length > 1 ? "s" : ""}`;
        return ok({ retour: { id: 90 + appels.length } }, 201);
      }
      if (chemin === "/my/academy/sessions/4/feedbacks") return ok({ academy_session_feedbacks: etat });
      return ok({ error: { code: "not_found" } }, 404);
    }),
  );
  return { appels };
}

function renderPage(entree = "/academy/sessions/4/feedback") {
  const router = createMemoryRouter(routes, { initialEntries: [entree] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return router;
}

afterEach(() => {
  cleanup();
  vi.unstubAllGlobals();
});

describe("Academy, les retours de séance d'une session", () => {
  it("groups the feedbacks by seance, stars read as a note, the tab is current", async () => {
    stub();
    renderPage();
    expect(await screen.findByRole("heading", { name: "Retours de séance", level: 2 })).toBeInTheDocument();
    const un = screen.getByRole("region", { name: "Week-end 1 · 9 janv. 2027" });
    expect(within(un).getByRole("img", { name: "Note : 4 / 5" })).toBeInTheDocument();
    expect(within(un).getByText("Recommande")).toBeInTheDocument();
    expect(within(un).getByText("Très clair.")).toBeInTheDocument();
    expect(within(screen.getByRole("region", { name: "Week-end 2 · 6 févr. 2027" })).getByText("Pas encore de retour pour cette séance.")).toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Retours" })).toHaveAttribute("aria-current", "page");
  });

  it("notes a seance: no note is refused on the field, then it is saved and announced", async () => {
    const { appels } = stub();
    renderPage();
    const form = within(await screen.findByTestId("feedback-form"));
    fireEvent.click(form.getByRole("button", { name: "Enregistrer le retour" }));
    const note = form.getByRole("combobox", { name: "Note" });
    expect(await form.findByRole("alert")).toHaveTextContent("Choisis une note de 1 à 5.");
    await waitFor(() => expect(note).toHaveFocus());
    expect(note).toHaveAttribute("aria-invalid", "true");
    expect(note.getAttribute("aria-describedby")).toBe(form.getByRole("alert").id);
    expect(appels).toEqual([]);

    fireEvent.change(form.getByRole("combobox", { name: "Séance" }), { target: { value: "32" } });
    fireEvent.change(note, { target: { value: "5" } });
    fireEvent.click(form.getByRole("checkbox", { name: "Recommanderait la formation" }));
    fireEvent.change(form.getByRole("textbox", { name: "Commentaire" }), { target: { value: "  Belle journée. " } });
    fireEvent.click(form.getByRole("button", { name: "Enregistrer le retour" }));

    await waitFor(() => expect(screen.getByTestId("retours-annonce")).toHaveTextContent("Retour enregistré pour Week-end 2 · 6 févr. 2027."));
    expect(appels).toEqual([{ url: "/my/academy/sessions/4/feedbacks", method: "POST", body: { seance_id: 32, rating: 5, comment: "Belle journée.", would_recommend: true } }]);
    const deux = screen.getByRole("region", { name: "Week-end 2 · 6 févr. 2027" });
    expect(await within(deux).findByRole("img", { name: "Note : 5 / 5" })).toBeInTheDocument();
    expect(form.queryByRole("alert")).not.toBeInTheDocument();
    expect(form.getByRole("combobox", { name: "Note" })).toHaveValue("");
    expect(form.getByRole("combobox", { name: "Note" })).not.toHaveAttribute("aria-invalid");
  });

  it("a refusal for a reader: an alert that takes the focus", async () => {
    stub({ refus: { status: 403, code: "read_only_project" } });
    renderPage();
    const form = within(await screen.findByTestId("feedback-form"));
    fireEvent.change(form.getByRole("combobox", { name: "Note" }), { target: { value: "3" } });
    fireEvent.click(form.getByRole("button", { name: "Enregistrer le retour" }));
    await waitFor(() => expect(form.getByRole("alert")).toHaveTextContent("Tu ne fais que lire cette session"));
    await waitFor(() => expect(form.getByRole("alert")).toHaveFocus());
  });

  it("who only reads gets the feedbacks without the form; no seance, the empty text", async () => {
    stub({ donnees: { ...AVEC, can_write: false } });
    renderPage();
    expect(await screen.findByText("Très clair.")).toBeInTheDocument();
    expect(screen.queryByTestId("feedback-form")).not.toBeInTheDocument();
    cleanup();
    vi.unstubAllGlobals();

    stub({ donnees: { ...AVEC, can_write: false, seances: [] } });
    renderPage();
    expect(await screen.findByText("Planifie au moins une séance pour recueillir des retours.")).toBeInTheDocument();
  });
});
