import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { Formulaire, Sondage } from "../../api/sondages";
import { repondreSommaireVide } from "../../test/sommaireVide";

const me = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
  },
};

const SORTES: Formulaire["sortes"] = [
  { cle: "dates", libelle: "Trouver une date", aide: "Tu proposes des dates ; chacun répond oui, peut-être ou non, comme sur Doodle." },
  { cle: "questions", libelle: "Réponses libres", aide: "Tu poses une ou plusieurs questions ; chacun répond en quelques mots." },
];
const TEXTES_DATES = {
  titre_exemple: "Ex. : Quelle date pour la journée de greffe ?", lignes: "Les dates proposées",
  lignes_aide: "Une ligne par date ; les heures sont facultatives.", ajouter: "Ajouter une date",
};
const TEXTES_QUESTIONS = {
  titre_exemple: "Ex. : Ton avis sur la saison 2027", lignes: "Les questions",
  lignes_aide: "Une ligne par question ; chacun y répond en texte libre.", ajouter: "Ajouter une question",
};

const vierge = (x: Partial<Formulaire> = {}): Formulaire => ({
  id: null, sorte: null, sorte_libelle: null, titre: "", description: "", date_limite: null,
  lignes: [], invites: [], candidats: [{ id: 3, libelle: "Alice Dupont" }, { id: 4, libelle: "Bruno Leroy" }],
  avertissement: null, sortes: SORTES, textes: null,
  liens: { retour: "/app/outils/sondages", outils: "/app/outils" },
  ...x,
});

const nouveauDates = vierge({
  sorte: "dates", sorte_libelle: "Trouver une date", textes: TEXTES_DATES,
  lignes: [
    { id: null, date: null, debut: "", fin: "", libelle: "" },
    { id: null, date: null, debut: "", fin: "", libelle: "" },
  ],
});

const edition = vierge({
  id: 7, sorte: "questions", sorte_libelle: "Réponses libres", textes: TEXTES_QUESTIONS, titre: "Ton avis",
  lignes: [{ id: 21, date: null, debut: "", fin: "", libelle: "Quel thème ?" }], invites: [4],
  avertissement: "Des personnes ont déjà répondu : une date ou une question retirée efface les réponses qui la concernent.",
  liens: { retour: "/app/outils/sondages/7", outils: "/app/outils" },
});

const fiche = (x: Partial<Sondage> = {}): Sondage => ({
  id: 9, titre: "Journée de greffe", sorte: "dates", sorte_libelle: "Trouver une date", ouvert: true, etat_libelle: "Ouvert",
  description: "", reponses: 0, reponses_libelle: "Aucune réponse", echeance: null,
  lien_public: "http://localhost/poll/abc123", j_ai_repondu: false, gerable: true,
  liens: { modifier: "/app/outils/sondages/9/modifier", outils: "/app/outils" },
  suppression: { titre: "Supprimer ?", impact: "" },
  dates: { colonnes: [], lignes: [] }, questions: null, invites: [],
  ...x,
});

type Reponse = { corps: unknown; statut?: number };

function stub(ecrire: (corps: Record<string, unknown>) => Reponse = () => ({ corps: { sondage: fiche(), message: "Sondage créé. Partage son lien." }, statut: 201 }), editer: Reponse = { corps: { formulaire: edition } }) {
  const envois: { url: string; method: string; corps: Record<string, unknown> }[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      const method = init?.method ?? "GET";
      const ok = (corps: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(corps), { status: s }));
      if (url.endsWith("/me")) return ok(me);
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      if (method !== "GET") {
        const corps = JSON.parse(String(init?.body ?? "{}")) as Record<string, unknown>;
        envois.push({ url, method, corps });
        const r = ecrire(corps);
        return ok(r.corps, r.statut ?? 200);
      }
      if (url.endsWith("/my/sondages/new")) return ok({ formulaire: vierge() });
      if (url.endsWith("/my/sondages/new?kind=dates")) return ok({ formulaire: nouveauDates });
      if (url.endsWith("/my/sondages/7/edit")) return ok(editer.corps, editer.statut ?? 200);
      if (url.match(/\/my\/sondages\/\d+$/)) return ok({ sondage: fiche() });
      return ok({});
    }),
  );
  return envois;
}

function renderPage(entree: string) {
  const router = createMemoryRouter(routes, { initialEntries: [entree] });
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
    const router = renderPage("/outils/sondages/nouveau");
    expect(await screen.findByRole("heading", { level: 1, name: "Nouveau sondage" })).toBeInTheDocument();
    const choix = await screen.findByTestId("choix-sorte");
    expect(within(choix).getAllByRole("link").map((a) => a.textContent)).toEqual(["Trouver une date", "Réponses libres"]);
    expect(choix).toHaveTextContent("comme sur Doodle");
    const lien = screen.getByTestId("sorte-dates");
    lien.focus();
    fireEvent.click(lien);
    await waitFor(() => expect(router.state.location.search).toBe("?sorte=dates"));
    expect(await screen.findByTestId("formulaire-sondage")).toHaveTextContent("Trouver une date");
    // Le lien choisi a disparu : le focus va au titre de la page, jamais à BODY.
    await waitFor(() => expect(document.activeElement).toBe(screen.getByRole("heading", { level: 1, name: "Nouveau sondage" })));
  });

  it("une date ajoutée reprend le lendemain de la dernière et ses heures ; Retirer rend le focus à la ligne voisine", async () => {
    stub();
    renderPage("/outils/sondages/nouveau?sorte=dates");
    await screen.findByTestId("formulaire-sondage");
    expect(screen.getAllByTestId("ligne")).toHaveLength(2);
    const dates = screen.getAllByTestId("ligne-date");
    fireEvent.change(dates[1]!, { target: { value: "2026-12-31" } });
    fireEvent.change(screen.getAllByTestId("ligne-debut")[1]!, { target: { value: "09:00" } });
    fireEvent.change(screen.getAllByTestId("ligne-fin")[1]!, { target: { value: "12:00" } });
    fireEvent.click(screen.getByRole("button", { name: "+ Ajouter une date" }));
    const lignes = screen.getAllByTestId("ligne");
    expect(lignes).toHaveLength(3);
    expect(screen.getAllByTestId("ligne-date")[2]).toHaveValue("2027-01-01");
    expect(screen.getAllByTestId("ligne-debut")[2]).toHaveValue("09:00");
    expect(screen.getAllByTestId("ligne-fin")[2]).toHaveValue("12:00");
    await waitFor(() => expect(document.activeElement).toBe(screen.getAllByTestId("ligne-date")[2]));

    // Chaque Retirer se nomme ; retirer la 2e donne le focus à la suivante.
    expect(within(lignes[1]!).getByRole("button", { name: "Retirer la date 2" })).toBeInTheDocument();
    fireEvent.click(within(lignes[1]!).getByTestId("ligne-retirer"));
    expect(screen.getAllByTestId("ligne")).toHaveLength(2);
    await waitFor(() => expect(document.activeElement).toBe(screen.getAllByTestId("ligne-date")[1]));
    expect(screen.getAllByTestId("ligne-date")[1]).toHaveValue("2027-01-01");

    // Plus aucune ligne : le focus va sur « Ajouter ».
    fireEvent.click(screen.getAllByTestId("ligne-retirer")[1]!);
    fireEvent.click(screen.getAllByTestId("ligne-retirer")[0]!);
    await waitFor(() => expect(document.activeElement).toBe(screen.getByTestId("ligne-ajouter")));
  });

  it("créer : la sorte, les lignes et les invités partent, puis la fiche s'ouvre avec le message et le titre au focus", async () => {
    const envois = stub();
    const router = renderPage("/outils/sondages/nouveau?sorte=dates");
    await screen.findByTestId("formulaire-sondage");
    expect(screen.getByLabelText("Titre")).toHaveAttribute("placeholder", "Ex. : Quelle date pour la journée de greffe ?");
    fireEvent.change(screen.getByLabelText("Titre"), { target: { value: "  Journée de greffe " } });
    fireEvent.change(screen.getAllByTestId("ligne-date")[0]!, { target: { value: "2026-12-14" } });
    fireEvent.change(screen.getByLabelText("Date limite"), { target: { value: "2026-12-12" } });
    const invites = screen.getByTestId("invites");
    expect(invites).toHaveAttribute("placeholder", "Chercher un membre…");
    fireEvent.focus(invites);
    fireEvent.click(await screen.findByRole("option", { name: /Bruno Leroy/ }));
    fireEvent.click(screen.getByTestId("enregistrer"));

    await waitFor(() => expect(router.state.location.pathname).toBe("/outils/sondages/9"));
    expect(envois).toHaveLength(1);
    expect(envois[0]).toMatchObject({ url: "/api/v1/my/sondages", method: "POST" });
    expect(envois[0]!.corps).toEqual({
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
    const envois = stub(() => ({ corps: { error: { code: "invalid", messages: ["Proposer au moins une date"] } }, statut: 422 }));
    renderPage("/outils/sondages/nouveau?sorte=dates");
    await screen.findByTestId("formulaire-sondage");
    fireEvent.click(screen.getByTestId("enregistrer"));
    await waitFor(() => expect(document.activeElement).toBe(screen.getByTestId("erreurs")));
    expect(screen.getByTestId("erreurs")).toHaveTextContent("Donne un titre au sondage.");
    expect(envois).toHaveLength(0);
    const champTitre = screen.getByLabelText("Titre");
    expect(champTitre).toHaveAttribute("aria-invalid", "true");
    expect(champTitre).toHaveAccessibleDescription("Donne un titre au sondage.");
    // Un second refus identique redonne le focus au résumé.
    champTitre.focus();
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
    const envois = stub(() => ({ corps: { sondage: fiche({ id: 7, sorte: "questions", titre: "Ton avis" }), message: "Sondage enregistré." } }));
    const router = renderPage("/outils/sondages/7/modifier");
    const h1 = await screen.findByRole("heading", { level: 1, name: "Modifier « Ton avis »" });
    await waitFor(() => expect(document.activeElement).toBe(h1));
    expect(screen.getByTestId("avertissement")).toHaveTextContent("Des personnes ont déjà répondu");
    expect(screen.getByRole("link", { name: "Annuler" })).toHaveAttribute("href", "/outils/sondages/7");
    expect(within(screen.getByTestId("invites-choisis")).getByText("Bruno Leroy")).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "+ Ajouter une question" }));
    fireEvent.change(screen.getAllByTestId("ligne-libelle")[1]!, { target: { value: "Une remarque ?" } });
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/outils/sondages/7"));
    expect(envois[0]).toMatchObject({ url: "/api/v1/my/sondages/7", method: "PATCH" });
    expect(envois[0]!.corps).not.toHaveProperty("kind");
    expect(envois[0]!.corps.items).toEqual([{ id: 21, label: "Quel thème ?" }, { label: "Une remarque ?" }]);
    expect(envois[0]!.corps.member_ids).toEqual([4]);
  });

  it("sans la main sur le sondage, le formulaire ne s'ouvre pas", async () => {
    stub(undefined, { corps: { error: { code: "poll_managers_only", message: "Seuls…" } }, statut: 403 });
    renderPage("/outils/sondages/7/modifier");
    expect(await screen.findByTestId("formulaire-refuse")).toHaveTextContent("Seuls l'auteur du sondage, les admins du hub et la coordination Academy peuvent le modifier.");
    expect(screen.queryByTestId("formulaire-sondage")).toBeNull();
  });
});
