import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { EcheanceWorkflow, PageWorkflow } from "../../api/academyWorkflow";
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

const ENTETE: PageWorkflow["entete"] = {
  session: {
    projet_id: 11, nom: "Concevoir sa forêt comestible", parcours: { cle: "open", libelle: "Inscriptions ouvertes" }, type: null,
    du: "2027-01-09", au: "2027-01-10", lieu: "Les 4 Sources", animateurs: [], annulee: false, jour_j: null,
  },
  onglets: [
    onglet("inscrits", "Inscrit·es", "/app/academy/sessions/3"),
    onglet("workflow", "Workflow", "/app/academy/sessions/3/workflow"),
  ],
  reglages: "/projects/11/training/edit",
};

const echeance = (o: Partial<EcheanceWorkflow> & { id: number; titre: string }): EcheanceWorkflow => ({
  genre: "email", genre_libelle: "Email", quand: "sam. 2 janv. · 9h", echeance: "2027-01-02T08:00:00Z", en_retard: false,
  statut: "planned", statut_libelle: "À venir", detail: "À : Participant·es inscrit·es", decale: null, remarque: null, apercu: null,
  tache_id: null, message_url: null, gestes: { envoyer: null, decaler: true, passer: true, retablir: false }, ...o,
});

const AVANT: PageWorkflow = {
  id: 3, lecture: false, entete: ENTETE,
  type: { nom: "Concepteur·rice de forêts comestibles", workflow_url: "/academio/types/5/workflow", sous_titre: "Le workflow de l'activité Concepteur·rice de forêts comestibles." },
  lance_le: null, publiee_le: null,
  etapes: [{ id: 1, moment: "J-7", titre: "Infos pratiques", cree: "1 email · 1 tâche" }],
  verifications: [{ cle: "trainers", libelle: "Animateur·rices", ok: true }, { cle: "prices", libelle: "Prix", ok: false }],
  roles: [{ cle: "coordination", libelle: "Coordination", titulaire: "Léa Martin", choisi_id: null, defaut: "Par défaut : Léa Martin" }],
  personnes: [{ id: 1, nom: "Léa Martin" }, { id: 2, nom: "Bruno EXEMPLE" }],
  phases: [],
};

const LANCE: PageWorkflow = {
  ...AVANT, lance_le: "2026-12-01", etapes: [],
  phases: [
    { cle: "prepare", libelle: "Préparer", echeances: [echeance({ id: 21, genre: "task", genre_libelle: "Tâche", titre: "Choisir le lieu", statut: "task_open", statut_libelle: "À faire", detail: "Coordination", tache_id: 99, gestes: { envoyer: null, decaler: false, passer: true, retablir: false } })] },
    { cle: "before", libelle: "Avant", echeances: [
      echeance({ id: 22, titre: "Détails pour l'équipe", statut: "review", statut_libelle: "À relire", en_retard: true,
        apercu: { sujet: "Détails pour l'équipe", corps_html: "<p>Bonjour Camille</p>" }, gestes: { envoyer: "send", decaler: true, passer: true, retablir: false } }),
      echeance({ id: 23, titre: "Infos pratiques" }),
    ] },
  ],
};

type Ecriture = { methode: string; url: string; corps: unknown };

// `apres` : la page que relit l'écran une fois un geste réussi.
function stub({ page = AVANT, reponse = [{}, 200] as [unknown, number], apres = undefined as PageWorkflow | undefined } = {}) {
  const ecritures: Ecriture[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      const ok = (corps: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(corps), { status: s }));
      if (url.endsWith("/me")) return ok(ME);
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      if (init?.method && init.method !== "GET") {
        ecritures.push({ methode: init.method, url: url.replace(/^\/api\/v1/, ""), corps: init.body ? JSON.parse(String(init.body)) : null });
        if (apres && reponse[1] < 300) page = apres;
        return ok(reponse[0], reponse[1]);
      }
      if (url.includes("/my/academy/sessions/3/workflow")) return ok({ academy_session_workflow: page });
      return ok({ error: { code: "not_found" } }, 404);
    }),
  );
  return { ecritures };
}

function renderPage(entree = "/academy/sessions/3/workflow") {
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={createMemoryRouter(routes, { initialEntries: [entree] })} />
    </QueryClientProvider>,
  );
}

describe("Academy, l'onglet Workflow d'une session", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("avant le lancement : les étapes du type, et « Lancer le workflow » par la porte existante", async () => {
    const { ecritures } = stub();
    renderPage();
    expect(await screen.findByRole("heading", { level: 2, name: "Workflow" })).toBeInTheDocument();
    const onglets = screen.getByRole("navigation", { name: "Pages de la session" });
    expect(within(onglets).getByRole("link", { name: "Workflow" })).toHaveAttribute("aria-current", "page");
    expect(screen.getByText("Infos pratiques")).toBeInTheDocument();
    expect(screen.getByText("1 email · 1 tâche")).toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Modifier le workflow de l'activité" })).toHaveAttribute("href", "/academio/types/5/workflow");
    expect(screen.queryByRole("heading", { name: "Publier" })).toBeNull();
    fireEvent.click(screen.getByRole("button", { name: "Lancer le workflow" }));
    await waitFor(() => expect(ecritures).toEqual([{ methode: "POST", url: "/participant_lists/3/workflow/start", corps: null }]));
    expect(await screen.findByText("Le workflow est lancé.")).toBeInTheDocument();
    expect(document.body.textContent).not.toContain("\u2014");
  });

  it("lancé : les échéances par phase, l'aperçu de l'email à relire, puis « Envoyer »", async () => {
    const { ecritures } = stub({ page: LANCE });
    renderPage();
    expect(await screen.findByRole("heading", { level: 3, name: "Préparer" })).toBeInTheDocument();
    expect(screen.getByRole("heading", { level: 3, name: "Avant" })).toBeInTheDocument();
    expect(screen.getByText("Lancé le 1 déc. 2026")).toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Voir la tâche « Choisir le lieu »" })).toHaveAttribute("href", expect.stringContaining("99"));
    expect(screen.getByText("En retard,")).toBeInTheDocument();
    expect(screen.getByText("Bonjour Camille")).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Envoyer « Détails pour l'équipe »" }));
    await waitFor(() => expect(ecritures).toEqual([{ methode: "POST", url: "/participant_lists/3/workflow/runs/22/deliver", corps: null }]));
    expect(await screen.findByText("« Détails pour l'équipe » : l'email est parti.")).toBeInTheDocument();
  });

  it("décaler d'un jour, passer : chacun par sa porte", async () => {
    const { ecritures } = stub({ page: LANCE });
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "1 jour plus tard : « Infos pratiques »" }));
    expect(await screen.findByText("« Infos pratiques » : échéance décalée.")).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Passer « Choisir le lieu »" }));
    await waitFor(() => expect(ecritures).toHaveLength(2));
    expect(ecritures).toEqual([
      { methode: "PATCH", url: "/participant_lists/3/workflow/runs/23/shift", corps: { days: 1 } },
      { methode: "POST", url: "/participant_lists/3/workflow/runs/21/skip", corps: null },
    ]);
  });

  it("publier attend ses prérequis ; les rôles ne s'enregistrent qu'au bouton", async () => {
    const { ecritures } = stub({ page: LANCE });
    renderPage();
    const publier = await screen.findByRole("button", { name: "Publier la session" });
    expect(publier).toHaveAttribute("aria-disabled", "true");
    expect(publier).toHaveAccessibleDescription(/ne se publie que si/);
    fireEvent.click(publier);
    expect(screen.getByText(", à faire")).toBeInTheDocument();
    fireEvent.change(screen.getByRole("combobox", { name: "Coordination" }), { target: { value: "2" } });
    expect(ecritures).toEqual([]);
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(ecritures).toEqual([{ methode: "PATCH", url: "/participant_lists/3/workflow/roles", corps: { roles: { coordination: "2" } } }]));
  });

  it("un refus se dit, en clair", async () => {
    stub({ page: { ...LANCE, verifications: LANCE.verifications.map((v) => ({ ...v, ok: true })) }, reponse: [{ error: { code: "prerequisites_missing", missing: ["prices"] } }, 422] });
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Publier la session" }));
    const bloc = screen.getByRole("region", { name: "Publier" });
    expect(await within(bloc).findByRole("alert")).toHaveTextContent("Pas encore. À compléter d'abord : Prix.");
    expect(screen.getAllByRole("alert")).toHaveLength(1);
  });

  it("le refus d'une échéance se dit sur sa ligne, près du bouton", async () => {
    stub({ page: LANCE, reponse: [{ error: { code: "refused" } }, 422] });
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Envoyer « Détails pour l'équipe »" }));
    const alerte = await screen.findByRole("alert");
    expect(alerte).toHaveTextContent("L'email n'est pas parti. Le détail est sur la ligne.");
    const ligne = alerte.closest("li")!;
    expect(within(ligne).getByRole("button", { name: "Envoyer « Détails pour l'équipe »" })).toBeInTheDocument();
  });

  it("en lecture : tout se lit, aucun geste", async () => {
    stub({ page: { ...LANCE, lecture: true, personnes: [] } });
    renderPage();
    await screen.findByRole("heading", { level: 3, name: "Avant" });
    expect(screen.queryAllByRole("button", { name: /Envoyer|Passer|jour plus|Publier|Enregistrer/ })).toHaveLength(0);
    expect(screen.getByText("Léa Martin")).toBeInTheDocument();
  });

  it("le bouton du geste disparaît à la relecture : le focus ne tombe jamais sur la page", async () => {
    stub({ apres: LANCE });
    renderPage();
    const lancer = await screen.findByRole("button", { name: "Lancer le workflow" });
    lancer.focus();
    fireEvent.click(lancer);
    await screen.findByRole("heading", { level: 3, name: "Préparer" });
    await waitFor(() => expect(screen.getByRole("heading", { level: 2, name: "Workflow" })).toHaveFocus());
    cleanup();

    const parti = structuredClone(LANCE);
    const ligne = parti.phases[1]!.echeances[0]!;
    Object.assign(ligne, { statut: "done", statut_libelle: "Envoyé", apercu: null, gestes: { envoyer: null, decaler: false, passer: false, retablir: false } });
    stub({ page: LANCE, apres: parti });
    renderPage();
    const envoyer = await screen.findByRole("button", { name: "Envoyer « Détails pour l'équipe »" });
    envoyer.focus();
    fireEvent.click(envoyer);
    await waitFor(() => expect(screen.queryByRole("button", { name: "Envoyer « Détails pour l'équipe »" })).toBeNull());
    await waitFor(() => expect(document.getElementById("echeance-22")).toHaveFocus());
  });

  it("l'aperçu est assaini à l'écran aussi", async () => {
    const piege = structuredClone(LANCE);
    piege.phases[1]!.echeances[0]!.apercu = { sujet: "S", corps_html: '<p>Bonjour</p><img src=x onerror="alert(1)"><a href="javascript:alert(1)">lien</a><pre>une très longue ligne</pre>' };
    stub({ page: piege });
    renderPage();
    const apercu = (await screen.findByText("Aperçu de l'email")).closest("details")!;
    expect(apercu.innerHTML).not.toContain("onerror");
    expect(apercu.innerHTML).not.toContain("javascript:");
    expect(apercu.querySelector("pre")).not.toBeNull();
  });

  it("une session introuvable", async () => {
    stub();
    renderPage("/academy/sessions/8/workflow");
    expect(await screen.findByText("Cette session est introuvable, ou tu n'y as pas accès.")).toBeInTheDocument();
  });
});
