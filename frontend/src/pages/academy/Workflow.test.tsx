import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { WorkflowDueDate, PageWorkflow } from "../../api/academyWorkflow";
import { answerEmptyTableOfContents } from "../../test/emptyTableOfContents";
import { waitFocus } from "../../test/waitFor";

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
  },
};

const tab = (key: string, label: string, url: string) => ({ cle: key, libelle: label, url, compte: null, solde_cents: null });

const HEADER: PageWorkflow["entete"] = {
  session: {
    projet_id: 11, nom: "Concevoir sa forêt comestible", parcours: { cle: "open", libelle: "Inscriptions ouvertes" }, type: null,
    du: "2027-01-09", au: "2027-01-10", lieu: "Les 4 Sources", animateurs: [], annulee: false, jour_j: null,
  },
  onglets: [
    tab("inscrits", "Inscrit·es", "/app/academy/sessions/3"),
    tab("workflow", "Workflow", "/app/academy/sessions/3/workflow"),
  ],
  reglages: "/projects/11/training/edit",
};

const dueDate = (o: Partial<WorkflowDueDate> & { id: number; titre: string }): WorkflowDueDate => ({
  genre: "email", genre_libelle: "Email", quand: "sam. 2 janv. · 9h", echeance: "2027-01-02T08:00:00Z", en_retard: false,
  statut: "planned", statut_libelle: "À venir", detail: "À : Participant·es inscrit·es", decale: null, remarque: null, apercu: null,
  tache_id: null, message_url: null, gestes: { envoyer: null, decaler: true, passer: true, retablir: false }, ...o,
});

const BEFORE: PageWorkflow = {
  id: 3, lecture: false, entete: HEADER,
  type: { nom: "Concepteur·rice de forêts comestibles", workflow_url: "/academio/types/5/workflow", sous_titre: "Le workflow de l'activité Concepteur·rice de forêts comestibles." },
  lance_le: null, publiee_le: null,
  etapes: [{ id: 1, moment: "J-7", titre: "Infos pratiques", cree: "1 email · 1 tâche" }],
  verifications: [{ cle: "trainers", libelle: "Animateur·rices", ok: true }, { cle: "prices", libelle: "Prix", ok: false }],
  roles: [{ cle: "coordination", libelle: "Coordination", titulaire: "Léa Martin", choisi_id: null, defaut: "Par défaut : Léa Martin" }],
  personnes: [{ id: 1, nom: "Léa Martin" }, { id: 2, nom: "Bruno EXEMPLE" }],
  phases: [],
};

const LAUNCHED: PageWorkflow = {
  ...BEFORE, lance_le: "2026-12-01", etapes: [],
  phases: [
    { cle: "prepare", libelle: "Préparer", echeances: [dueDate({ id: 21, genre: "task", genre_libelle: "Tâche", titre: "Choisir le lieu", statut: "task_open", statut_libelle: "À faire", detail: "Coordination", tache_id: 99, gestes: { envoyer: null, decaler: false, passer: true, retablir: false } })] },
    { cle: "before", libelle: "Avant", echeances: [
      dueDate({ id: 22, titre: "Détails pour l'équipe", statut: "review", statut_libelle: "À relire", en_retard: true,
        apercu: { sujet: "Détails pour l'équipe", corps_html: "<p>Bonjour Camille</p>" }, gestes: { envoyer: "send", decaler: true, passer: true, retablir: false } }),
      dueDate({ id: 23, titre: "Infos pratiques" }),
    ] },
  ],
};

type Writing = { methode: string; url: string; corps: unknown };

// `apres` : la page que relit l'écran une fois un geste réussi.
function stub({ page = BEFORE, reponse: answer = [{}, 200] as [unknown, number], apres: after = undefined as PageWorkflow | undefined } = {}) {
  const writings: Writing[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      const ok = (body: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(body), { status: s }));
      if (url.endsWith("/me")) return ok(ME);
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      if (init?.method && init.method !== "GET") {
        writings.push({ methode: init.method, url: url.replace(/^\/api\/v1/, ""), corps: init.body ? JSON.parse(String(init.body)) : null });
        if (after && answer[1] < 300) page = after;
        return ok(answer[0], answer[1]);
      }
      if (url.includes("/my/academy/sessions/3/workflow")) return ok({ academy_session_workflow: page });
      return ok({ error: { code: "not_found" } }, 404);
    }),
  );
  return { writings };
}

function renderPage(entry = "/academy/sessions/3/workflow") {
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={createMemoryRouter(routes, { initialEntries: [entry] })} />
    </QueryClientProvider>,
  );
}

describe("Academy, l'onglet Workflow d'une session", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("avant le lancement : les étapes du type, et « Lancer le workflow » par la porte existante", async () => {
    const { writings } = stub();
    renderPage();
    expect(await screen.findByRole("heading", { level: 2, name: "Workflow" })).toBeInTheDocument();
    const tabs = screen.getByRole("navigation", { name: "Pages de la session" });
    expect(within(tabs).getByRole("link", { name: "Organisation" })).toHaveAttribute("aria-current", "page");
    expect(screen.getByText("Infos pratiques")).toBeInTheDocument();
    expect(screen.getByText("1 email · 1 tâche")).toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Modifier le workflow de l'activité" })).toHaveAttribute("href", "/academio/types/5/workflow");
    expect(screen.queryByRole("heading", { name: "Publier" })).toBeNull();
    fireEvent.click(screen.getByRole("button", { name: "Lancer le workflow" }));
    await waitFor(() => expect(writings).toEqual([{ methode: "POST", url: "/participant_lists/3/workflow/start", corps: null }]));
    expect(await screen.findByText("Le workflow est lancé.")).toBeInTheDocument();
  });

  it("lancé : les échéances par phase, l'aperçu de l'email à relire, puis « Envoyer »", async () => {
    const { writings } = stub({ page: LAUNCHED });
    renderPage();
    expect(await screen.findByRole("heading", { level: 3, name: "Préparer" })).toBeInTheDocument();
    expect(screen.getByRole("heading", { level: 3, name: "Avant" })).toBeInTheDocument();
    expect(screen.getByText("Lancé le 1 déc. 2026")).toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Voir la tâche « Choisir le lieu »" })).toHaveAttribute("href", expect.stringContaining("99"));
    expect(screen.getByText("En retard,")).toBeInTheDocument();
    expect(screen.getByText("Bonjour Camille")).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Envoyer « Détails pour l'équipe »" }));
    await waitFor(() => expect(writings).toEqual([{ methode: "POST", url: "/participant_lists/3/workflow/runs/22/deliver", corps: null }]));
    expect(await screen.findByText("« Détails pour l'équipe » : l'email est parti.")).toBeInTheDocument();
  });

  it("décaler d'un jour, passer : chacun par sa porte", async () => {
    const { writings } = stub({ page: LAUNCHED });
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "1 jour plus tard : « Infos pratiques »" }));
    expect(await screen.findByText("« Infos pratiques » : échéance décalée.")).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Passer « Choisir le lieu »" }));
    await waitFor(() => expect(writings).toHaveLength(2));
    expect(writings).toEqual([
      { methode: "PATCH", url: "/participant_lists/3/workflow/runs/23/shift", corps: { days: 1 } },
      { methode: "POST", url: "/participant_lists/3/workflow/runs/21/skip", corps: null },
    ]);
  });

  it("publier attend ses prérequis ; les rôles ne s'enregistrent qu'au bouton", async () => {
    const { writings } = stub({ page: LAUNCHED });
    renderPage();
    const publish = await screen.findByRole("button", { name: "Publier la session" });
    expect(publish).toHaveAttribute("aria-disabled", "true");
    expect(publish).toHaveAccessibleDescription(/ne se publie que si/);
    fireEvent.click(publish);
    expect(screen.getByText(", à faire")).toBeInTheDocument();
    fireEvent.change(screen.getByRole("combobox", { name: "Coordination" }), { target: { value: "2" } });
    expect(writings).toEqual([]);
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(writings).toEqual([{ methode: "PATCH", url: "/participant_lists/3/workflow/roles", corps: { roles: { coordination: "2" } } }]));
  });

  it("un refus se dit, en clair", async () => {
    stub({ page: { ...LAUNCHED, verifications: LAUNCHED.verifications.map((v) => ({ ...v, ok: true })) }, reponse: [{ error: { code: "prerequisites_missing", missing: ["prices"] } }, 422] });
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Publier la session" }));
    const block = screen.getByRole("region", { name: "Publier" });
    expect(await within(block).findByRole("alert")).toHaveTextContent("Pas encore. À compléter d'abord : Prix.");
    expect(screen.getAllByRole("alert")).toHaveLength(1);
  });

  it("le refus d'une échéance se dit sur sa ligne, près du bouton", async () => {
    stub({ page: LAUNCHED, reponse: [{ error: { code: "refused" } }, 422] });
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Envoyer « Détails pour l'équipe »" }));
    const alert = await screen.findByRole("alert");
    expect(alert).toHaveTextContent("L'email n'est pas parti. Le détail est sur la ligne.");
    const row = alert.closest("li")!;
    expect(within(row).getByRole("button", { name: "Envoyer « Détails pour l'équipe »" })).toBeInTheDocument();
  });

  it("en lecture : tout se lit, aucun geste", async () => {
    stub({ page: { ...LAUNCHED, lecture: true, personnes: [] } });
    renderPage();
    await screen.findByRole("heading", { level: 3, name: "Avant" });
    expect(screen.queryAllByRole("button", { name: /Envoyer|Passer|jour plus|Publier|Enregistrer/ })).toHaveLength(0);
    expect(screen.getByText("Léa Martin")).toBeInTheDocument();
  });

  it("le bouton du geste disparaît à la relecture : le focus ne tombe jamais sur la page", async () => {
    stub({ apres: LAUNCHED });
    renderPage();
    const launch = await screen.findByRole("button", { name: "Lancer le workflow" });
    launch.focus();
    fireEvent.click(launch);
    await screen.findByRole("heading", { level: 3, name: "Préparer" });
    await waitFocus("heading", { level: 2, name: "Workflow" });
    cleanup();

    const parti = structuredClone(LAUNCHED);
    const row = parti.phases[1]!.echeances[0]!;
    Object.assign(row, { statut: "done", statut_libelle: "Envoyé", apercu: null, gestes: { envoyer: null, decaler: false, passer: false, retablir: false } });
    stub({ page: LAUNCHED, apres: parti });
    renderPage();
    const send = await screen.findByRole("button", { name: "Envoyer « Détails pour l'équipe »" });
    send.focus();
    fireEvent.click(send);
    await waitFor(() => expect(screen.queryByRole("button", { name: "Envoyer « Détails pour l'équipe »" })).toBeNull());
    await waitFor(() => expect(document.getElementById("echeance-22")).toHaveFocus());
  });

  it("l'aperçu est assaini à l'écran aussi", async () => {
    const trap = structuredClone(LAUNCHED);
    trap.phases[1]!.echeances[0]!.apercu = { sujet: "S", corps_html: '<p>Bonjour</p><img src=x onerror="alert(1)"><a href="javascript:alert(1)">lien</a><pre>une très longue ligne</pre>' };
    stub({ page: trap });
    renderPage();
    const preview = (await screen.findByText("Aperçu de l'email")).closest("details")!;
    expect(preview.innerHTML).not.toContain("onerror");
    expect(preview.innerHTML).not.toContain("javascript:");
    expect(preview.querySelector("pre")).not.toBeNull();
  });

  it("une session introuvable", async () => {
    stub();
    renderPage("/academy/sessions/8/workflow");
    expect(await screen.findByText("Cette session est introuvable, ou tu n'y as pas accès.")).toBeInTheDocument();
  });
});
