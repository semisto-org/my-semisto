import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { Form, Poll } from "../../api/polls";
import { answerEmptyTableOfContents } from "../../test/emptyTableOfContents";

const me = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
  },
};

const KINDS: Form["sortes"] = [
  { cle: "dates", libelle: "Trouver une date", aide: "Tu proposes des dates ; chacun répond oui, peut-être ou non, comme sur Doodle." },
  { cle: "questions", libelle: "Réponses libres", aide: "Tu poses une ou plusieurs questions ; chacun répond en quelques mots." },
];
const DATES_TEXTS = {
  titre_exemple: "Ex. : Quelle date pour la journée de greffe ?", lignes: "Les dates proposées",
  lignes_aide: "Une ligne par date ; les heures sont facultatives.", ajouter: "Ajouter une date",
};
const QUESTIONS_TEXTS = {
  titre_exemple: "Ex. : Ton avis sur la saison 2027", lignes: "Les questions",
  lignes_aide: "Une ligne par question ; chacun y répond en texte libre.", ajouter: "Ajouter une question",
};

const blank = (x: Partial<Form> = {}): Form => ({
  id: null, sorte: null, sorte_libelle: null, titre: "", description: "", date_limite: null,
  lignes: [], invites: [], candidats: [{ id: 3, libelle: "Alice Dupont" }, { id: 4, libelle: "Bruno Leroy" }],
  avertissement: null, sortes: KINDS, textes: null,
  liens: { retour: "/app/tools/polls", outils: "/app/tools" },
  ...x,
});

const newDates = blank({
  sorte: "dates", sorte_libelle: "Trouver une date", textes: DATES_TEXTS,
  lignes: [
    { id: null, date: null, debut: "", fin: "", libelle: "" },
    { id: null, date: null, debut: "", fin: "", libelle: "" },
  ],
});

const editing = blank({
  id: 7, sorte: "questions", sorte_libelle: "Réponses libres", textes: QUESTIONS_TEXTS, titre: "Ton avis",
  lignes: [{ id: 21, date: null, debut: "", fin: "", libelle: "Quel thème ?" }], invites: [4],
  avertissement: "Des personnes ont déjà répondu : une date ou une question retirée efface les réponses qui la concernent.",
  liens: { retour: "/app/tools/polls/7", outils: "/app/tools" },
});

const record = (x: Partial<Poll> = {}): Poll => ({
  id: 9, titre: "Journée de greffe", sorte: "dates", sorte_libelle: "Trouver une date", ouvert: true, etat_libelle: "Ouvert",
  description: "", reponses: 0, reponses_libelle: "Aucune réponse", echeance: null,
  lien_public: "http://localhost/poll/abc123", j_ai_repondu: false, gerable: true,
  liens: { modifier: "/app/tools/polls/9/edit", outils: "/app/tools" },
  suppression: { titre: "Supprimer ?", impact: "" },
  dates: { colonnes: [], lignes: [] }, questions: null, invites: [],
  ...x,
});

type Answer = { corps: unknown; statut?: number };

function stub(write: (body: Record<string, unknown>) => Answer = () => ({ corps: { sondage: record(), message: "Sondage créé. Partage son lien." }, statut: 201 }), edit: Answer = { corps: { formulaire: editing } }) {
  const sendings: { url: string; method: string; corps: Record<string, unknown> }[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      const method = init?.method ?? "GET";
      const ok = (body: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(body), { status: s }));
      if (url.endsWith("/me")) return ok(me);
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      if (method !== "GET") {
        const body = JSON.parse(String(init?.body ?? "{}")) as Record<string, unknown>;
        sendings.push({ url, method, corps: body });
        const r = write(body);
        return ok(r.corps, r.statut ?? 200);
      }
      if (url.endsWith("/my/polls/new")) return ok({ formulaire: blank() });
      if (url.endsWith("/my/polls/new?kind=dates")) return ok({ formulaire: newDates });
      if (url.endsWith("/my/polls/7/edit")) return ok(edit.corps, edit.statut ?? 200);
      if (url.match(/\/my\/polls\/\d+$/)) return ok({ sondage: record() });
      return ok({});
    }),
  );
  return sendings;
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

describe("Outils d'équipe, formulaire d'un sondage", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("sans sorte, la page propose les deux, et le lien ouvre le formulaire de la sorte", async () => {
    stub();
    const router = renderPage("/tools/polls/new");
    expect(await screen.findByRole("heading", { level: 1, name: "Nouveau sondage" })).toBeInTheDocument();
    const choice = await screen.findByTestId("choix-sorte");
    expect(within(choice).getAllByRole("link").map((a) => a.textContent)).toEqual(["Trouver une date", "Réponses libres"]);
    expect(choice).toHaveTextContent("comme sur Doodle");
    const link = screen.getByTestId("sorte-dates");
    link.focus();
    fireEvent.click(link);
    await waitFor(() => expect(router.state.location.search).toBe("?kind=dates"));
    expect(await screen.findByTestId("formulaire-sondage")).toHaveTextContent("Trouver une date");
    // Le lien choisi a disparu : le focus va au titre de la page, jamais à BODY.
    await waitFor(() => expect(document.activeElement).toBe(screen.getByRole("heading", { level: 1, name: "Nouveau sondage" })));
  });

  it("une date ajoutée reprend le lendemain de la dernière et ses heures ; Retirer rend le focus à la ligne voisine", async () => {
    stub();
    renderPage("/tools/polls/new?kind=dates");
    await screen.findByTestId("formulaire-sondage");
    expect(screen.getAllByTestId("ligne")).toHaveLength(2);
    const dates = screen.getAllByTestId("ligne-date");
    fireEvent.change(dates[1]!, { target: { value: "2026-12-31" } });
    fireEvent.change(screen.getAllByTestId("ligne-debut")[1]!, { target: { value: "09:00" } });
    fireEvent.change(screen.getAllByTestId("ligne-fin")[1]!, { target: { value: "12:00" } });
    fireEvent.click(screen.getByRole("button", { name: "+ Ajouter une date" }));
    const rows = screen.getAllByTestId("ligne");
    expect(rows).toHaveLength(3);
    expect(screen.getAllByTestId("ligne-date")[2]).toHaveValue("2027-01-01");
    expect(screen.getAllByTestId("ligne-debut")[2]).toHaveValue("09:00");
    expect(screen.getAllByTestId("ligne-fin")[2]).toHaveValue("12:00");
    await waitFor(() => expect(document.activeElement).toBe(screen.getAllByTestId("ligne-date")[2]));

    // Chaque Retirer se nomme ; retirer la 2e donne le focus à la suivante.
    expect(within(rows[1]!).getByRole("button", { name: "Retirer la date 2" })).toBeInTheDocument();
    fireEvent.click(within(rows[1]!).getByTestId("ligne-retirer"));
    expect(screen.getAllByTestId("ligne")).toHaveLength(2);
    await waitFor(() => expect(document.activeElement).toBe(screen.getAllByTestId("ligne-date")[1]));
    expect(screen.getAllByTestId("ligne-date")[1]).toHaveValue("2027-01-01");

    // Plus aucune ligne : le focus va sur « Ajouter ».
    fireEvent.click(screen.getAllByTestId("ligne-retirer")[1]!);
    fireEvent.click(screen.getAllByTestId("ligne-retirer")[0]!);
    await waitFor(() => expect(document.activeElement).toBe(screen.getByTestId("ligne-ajouter")));
  });

  it("créer : la sorte, les lignes et les invités partent, puis la fiche s'ouvre avec le message et le titre au focus", async () => {
    const sendings = stub();
    const router = renderPage("/tools/polls/new?kind=dates");
    await screen.findByTestId("formulaire-sondage");
    expect(screen.getByLabelText("Titre")).toHaveAttribute("placeholder", "Ex. : Quelle date pour la journée de greffe ?");
    fireEvent.change(screen.getByLabelText("Titre"), { target: { value: "  Journée de greffe " } });
    fireEvent.change(screen.getAllByTestId("ligne-date")[0]!, { target: { value: "2026-12-14" } });
    fireEvent.change(screen.getByLabelText("Date limite"), { target: { value: "2026-12-12" } });
    const guests = screen.getByTestId("invites");
    expect(guests).toHaveAttribute("placeholder", "Chercher un membre…");
    fireEvent.focus(guests);
    fireEvent.click(await screen.findByRole("option", { name: /Bruno Leroy/ }));
    fireEvent.click(screen.getByTestId("enregistrer"));

    await waitFor(() => expect(router.state.location.pathname).toBe("/tools/polls/9"));
    expect(sendings).toHaveLength(1);
    expect(sendings[0]).toMatchObject({ url: "/api/v1/my/polls", method: "POST" });
    expect(sendings[0]!.corps).toEqual({
      kind: "dates", title: "Journée de greffe", description: "", closes_on: "2026-12-12",
      items: [
        { date: "2026-12-14", start_time: "", end_time: "" },
        { date: "", start_time: "", end_time: "" },
      ],
      member_ids: [4],
    });
    await waitFor(() => expect(screen.getByTestId("message-navigation")).toHaveTextContent("Sondage créé. Partage son lien."));
    await waitFor(() => expect(document.activeElement).toBe(screen.getByRole("heading", { level: 1, name: "Journée de greffe" })));
  });

  it("sans titre, rien ne part ; un refus du serveur s'affiche et prend le focus", async () => {
    const sendings = stub(() => ({ corps: { error: { code: "invalid", messages: ["Proposer au moins une date"] } }, statut: 422 }));
    renderPage("/tools/polls/new?kind=dates");
    await screen.findByTestId("formulaire-sondage");
    fireEvent.click(screen.getByTestId("enregistrer"));
    await waitFor(() => expect(document.activeElement).toBe(screen.getByTestId("erreurs")));
    expect(screen.getByTestId("erreurs")).toHaveTextContent("Donne un titre au sondage.");
    expect(sendings).toHaveLength(0);
    const titleField = screen.getByLabelText("Titre");
    expect(titleField).toHaveAttribute("aria-invalid", "true");
    expect(titleField).toHaveAccessibleDescription("Donne un titre au sondage.");
    // Un second refus identique redonne le focus au résumé.
    titleField.focus();
    fireEvent.click(screen.getByTestId("enregistrer"));
    await waitFor(() => expect(document.activeElement).toBe(screen.getByTestId("erreurs")));

    fireEvent.change(screen.getByLabelText("Titre"), { target: { value: "Greffe" } });
    expect(screen.getByLabelText("Titre")).not.toHaveAttribute("aria-invalid");
    expect(screen.queryByTestId("titre-erreur")).toBeNull();
    fireEvent.click(screen.getByTestId("enregistrer"));
    await waitFor(() => expect(screen.getByTestId("erreurs")).toHaveTextContent("Proposer au moins une date"));
    expect(screen.getByTestId("erreurs")).toHaveAttribute("role", "alert");
    await waitFor(() => expect(document.activeElement).toBe(screen.getByTestId("erreurs")));
    expect(screen.getByTestId("enregistrer")).not.toHaveAttribute("disabled");
  });

  it("modifier : avertissement, lignes gardées avec leur id, sorte figée, Annuler revient à la fiche", async () => {
    const sendings = stub(() => ({ corps: { sondage: record({ id: 7, sorte: "questions", titre: "Ton avis" }), message: "Sondage enregistré." } }));
    const router = renderPage("/tools/polls/7/edit");
    const h1 = await screen.findByRole("heading", { level: 1, name: "Modifier « Ton avis »" });
    await waitFor(() => expect(document.activeElement).toBe(h1));
    expect(screen.getByTestId("avertissement")).toHaveTextContent("Des personnes ont déjà répondu");
    expect(screen.getByRole("link", { name: "Annuler" })).toHaveAttribute("href", "/tools/polls/7");
    expect(within(screen.getByTestId("invites-choisis")).getByText("Bruno Leroy")).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "+ Ajouter une question" }));
    fireEvent.change(screen.getAllByTestId("ligne-libelle")[1]!, { target: { value: "Une remarque ?" } });
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/tools/polls/7"));
    expect(sendings[0]).toMatchObject({ url: "/api/v1/my/polls/7", method: "PATCH" });
    expect(sendings[0]!.corps).not.toHaveProperty("kind");
    expect(sendings[0]!.corps.items).toEqual([{ id: 21, label: "Quel thème ?" }, { label: "Une remarque ?" }]);
    expect(sendings[0]!.corps.member_ids).toEqual([4]);
  });

  it("sans la main sur le sondage, le formulaire ne s'ouvre pas", async () => {
    stub(undefined, { corps: { error: { code: "poll_managers_only", message: "Seuls…" } }, statut: 403 });
    renderPage("/tools/polls/7/edit");
    expect(await screen.findByTestId("formulaire-refuse")).toHaveTextContent("Seuls l'auteur du sondage, les admins du hub et la coordination Academy peuvent le modifier.");
    expect(screen.queryByTestId("formulaire-sondage")).toBeNull();
  });
});
