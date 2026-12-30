import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { ActionWorkflow, EtapeType, WorkflowDuType } from "../../api/academyTypes";
import { repondreSommaireVide } from "../../test/sommaireVide";
import { attendreFocus } from "../../test/attentes";

const me = (grants: string[]) => ({
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants,
  },
});

const choix = (cle: string, libelle: string) => ({ cle, libelle });

const action = (a: Partial<ActionWorkflow> & Pick<ActionWorkflow, "id" | "genre" | "titre">): ActionWorkflow => ({
  genre_libelle: a.genre === "task" ? "Tâche" : a.genre === "email" ? "Email" : "Événement",
  role: null, echeance_jours: null, verification: null, destinataires: [], objet: "", message: "", envoi: "auto", rattrapage: false,
  duree_minutes: null, variables_inconnues: [],
  ...a,
});

const etape = (id: number, titre: string, actions: ActionWorkflow[] = []): EtapeType => ({
  id, titre, phase: "before", ancre: "first_day", decalage: -14, heure: "09:00", moment: "J-14 · 9h",
  moment_phrase: "14 jours avant la 1re journée, à 9h", actions,
});

const PHASES = [choix("prepare", "Préparer"), choix("before", "Avant")];

function workflow(etapes: EtapeType[]): WorkflowDuType {
  return {
    type: { id: 4, nom: "Concevoir sa forêt comestible", couleur: "#22C55E", url: "/app/academy/types/4", url_activite: "/app/academy/types/4/sessions" },
    copier_depuis: [{ id: 7, nom: "Greffe de fruitiers" }, { id: 8, nom: "Taille douce" }],
    roles: [
      { cle: "coordination", libelle: "Coordination", choisi: null, vide: "Qui a créé la session" },
      { cle: "trainers", libelle: "Animation", choisi: null, vide: "Comme la coordination" },
    ],
    personnes: [{ id: 21, nom: "Fanny Exemple" }, { id: 22, nom: "Hugo Exemple" }],
    options: {
      phases: PHASES,
      ancres: [choix("created", "la création de la session"), choix("first_day", "la 1re journée")],
      ancres_par_phase: { prepare: "created", before: "first_day" },
      genres: [choix("task", "Tâche"), choix("email", "Email"), choix("event", "Événement")],
      roles: [choix("coordination", "Coordination"), choix("trainers", "Animation")],
      destinataires: [choix("participants", "Participant·es"), choix("trainers", "Animateur·rices")],
      verifications: [choix("venues", "Les lieux sont renseignés")],
      envois: [choix("auto", "Automatique"), choix("review", "À relire avant l'envoi")],
      variables: ["prenom", "session"],
    },
    phases: [
      { cle: "prepare", libelle: "Préparer", indice: "dès la création de la session", etapes: [], deja_en_place: [] },
      {
        cle: "before", libelle: "Avant", indice: "compté depuis les séances à venir",
        etapes,
        deja_en_place: [
          { cle: "reminder", libelle: "Rappel de séance", moment: "J-7 · chaque séance", texte: "Rappelle la séance.", actif: true, remplace: true },
          { cle: "balance", libelle: "Relance de solde", moment: "J-7 · chaque séance", texte: "Relance le solde.", actif: false, remplace: false },
        ],
      },
    ],
  };
}

const INFOS = () =>
  etape(31, "Infos pratiques", [
    action({ id: 50, genre: "email", titre: "Infos", destinataires: ["participants"], objet: "On se voit {prenom}", message: "<div>Bonjour</div>" }),
    action({ id: 51, genre: "task", titre: "Vérifier le covoiturage", role: "coordination", echeance_jours: 2 }),
  ]);

type Appel = { url: string; method: string; body?: unknown };

// Le serveur joué : un workflow qui change avec les gestes, relu après chacun.
function stub(depart: EtapeType[], { grants = ["academio"] }: { grants?: string[] } = {}) {
  const appels: Appel[] = [];
  let etapes = depart;
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      const method = init?.method ?? "GET";
      const body = init?.body ? JSON.parse(String(init.body)) : undefined;
      appels.push({ url, method, body });
      const ok = (corps: unknown, s = 200) => Promise.resolve(new Response(s === 204 ? null : JSON.stringify(corps), { status: s }));
      if (url.endsWith("/me")) return ok(me(grants));
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      if (url.endsWith("/my/academy/types/4/workflow")) return ok({ academy_workflow: workflow(etapes) });
      const base = "/api/v1/academio/types/4/workflow";
      if (url === `${base}/seed` || url === `${base}/copy`) {
        etapes = [etape(40, "Définir l'essentiel")];
        return ok({ workflow: {} });
      }
      const bouge = url.match(/steps\/(\d+)\/move$/);
      if (bouge) {
        const i = etapes.findIndex((e) => e.id === Number(bouge[1]));
        const j = body.direction === "up" ? i - 1 : i + 1;
        if (j >= 0 && j < etapes.length) {
          const copie = [...etapes];
          [copie[i], copie[j]] = [copie[j]!, copie[i]!];
          etapes = copie;
        }
        return ok({ workflow: {} });
      }
      if (url === `${base}/steps` && method === "POST") {
        const neuve = etape(77, body.title);
        const apres = etapes.findIndex((e) => e.id === body.insert_after_id);
        etapes = apres < 0 ? [...etapes, neuve] : [...etapes.slice(0, apres + 1), neuve, ...etapes.slice(apres + 1)];
        return ok({ step: { id: 77 } }, 201);
      }
      const une = url.match(/steps\/(\d+)$/);
      if (une && method === "PATCH") {
        etapes = etapes.map((e) => (e.id === Number(une[1]) ? { ...e, titre: body.title } : e));
        return ok({ step: { id: Number(une[1]) } });
      }
      if (une && method === "DELETE") {
        etapes = etapes.filter((e) => e.id !== Number(une[1]));
        return ok(null, 204);
      }
      if (url === `${base}/roles`) return ok({ roles: {} });
      if (url === "/api/v1/academio/types/4" && method === "PATCH") return ok({ type: {} });
      return ok({});
    }),
  );
  return appels;
}

function renderPage(entree = "/academy/types/4/workflow") {
  const router = createMemoryRouter(routes, { initialEntries: [entree] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return router;
}

const titres = () => screen.getAllByTestId("etape").map((e) => within(e).getByRole("heading", { level: 3 }).textContent);

describe("Academy, éditeur du workflow d'un type", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("la lecture : les phases dans l'ordre, les étapes et ce qu'elles créent, les emails déjà en place", async () => {
    stub([INFOS()]);
    renderPage();
    expect(await screen.findByRole("heading", { level: 1, name: "Workflow" })).toBeInTheDocument();
    const ariane = screen.getByRole("navigation", { name: "Fil d'Ariane" });
    expect(within(ariane).getByRole("link", { name: "Concevoir sa forêt comestible" })).toHaveAttribute("href", "/academy/types/4");
    expect(screen.getAllByRole("heading", { level: 2 }).map((h) => h.textContent)).toEqual(["Préparer", "Avant", "Qui fait quoi"]);
    const e = screen.getByTestId("etape");
    expect(e).toHaveTextContent("J-14 · 9h");
    expect(e).toHaveTextContent("Email· Infos");
    expect(e).toHaveTextContent("Tâche· Vérifier le covoiturage");
    expect(screen.getByRole("button", { name: "Activé, Rappel de séance" })).toHaveAttribute("aria-pressed", "true");
    expect(screen.getByTestId("automatique-reminder")).toHaveTextContent("l'email d'infos pratiques ci-dessus le remplace");
    expect(screen.getByRole("button", { name: "Désactivé, Relance de solde" })).toHaveAttribute("aria-pressed", "false");
  });

  it("un workflow vide se remplit du conseillé ou d'une copie, le focus revient au titre", async () => {
    const appels = stub([]);
    renderPage();
    expect(await screen.findByRole("heading", { name: "Pas encore de workflow pour cette activité" })).toBeInTheDocument();
    // Choisir la source ne copie rien : seul le bouton copie.
    const source = screen.getByRole("combobox", { name: "ou copier celui de" });
    expect(source).toHaveValue("Greffe de fruitiers");
    fireEvent.click(source);
    fireEvent.change(source, { target: { value: "douce" } });
    fireEvent.click(within(screen.getByRole("listbox", { name: "ou copier celui de" })).getByRole("option", { name: "Taille douce" }));
    expect(appels.some((a) => a.method === "POST")).toBe(false);
    fireEvent.click(screen.getByRole("button", { name: "Copier" }));
    expect(await screen.findByText("Le workflow de « Taille douce » a été copié.")).toHaveAttribute("role", "status");
    expect(appels.find((a) => a.method === "POST")).toMatchObject({ url: "/api/v1/academio/types/4/workflow/copy", body: { from: 8 } });
    await attendreFocus("heading", { level: 1, name: "Workflow" });
    expect(await screen.findByRole("heading", { level: 3, name: "Définir l'essentiel" })).toBeInTheDocument();
  });

  it("partir du workflow conseillé", async () => {
    const appels = stub([]);
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Partir du workflow conseillé" }));
    expect(await screen.findByText(/Le workflow conseillé est en place/)).toBeInTheDocument();
    expect(appels.some((a) => a.method === "POST" && a.url.endsWith("/workflow/seed"))).toBe(true);
  });

  it("monter et descendre une étape : le focus reste sur le bouton, les bouts de phase sont aria-disabled", async () => {
    const appels = stub([etape(1, "Annoncer"), etape(2, "Confirmer"), etape(3, "Relancer")]);
    renderPage();
    const monterPremier = await screen.findByRole("button", { name: "Monter « Annoncer »" });
    expect(monterPremier).toHaveAttribute("aria-disabled", "true");
    fireEvent.click(monterPremier);
    expect(appels.some((a) => a.url.endsWith("/move"))).toBe(false);
    expect(screen.getByRole("button", { name: "Descendre « Relancer »" })).toHaveAttribute("aria-disabled", "true");

    const descendre = screen.getByRole("button", { name: "Descendre « Annoncer »" });
    descendre.focus();
    fireEvent.click(descendre);
    await waitFor(() => expect(titres()).toEqual(["Confirmer", "Annoncer", "Relancer"]));
    expect(appels.find((a) => a.url.endsWith("/move"))).toMatchObject({ url: "/api/v1/academio/types/4/workflow/steps/1/move", method: "PATCH", body: { direction: "down" } });
    await attendreFocus("button", { name: "Descendre « Annoncer »" });
    expect(screen.getByText("« Annoncer » descend d'un cran.")).toHaveAttribute("role", "status");
    expect(document.activeElement).not.toBe(document.body);
  });

  it("modifier une étape : le formulaire s'ouvre à sa place, rien ne part avant Enregistrer, le focus revient", async () => {
    const appels = stub([INFOS()]);
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Modifier « Infos pratiques »" }));
    const nom = screen.getByLabelText("Nom de l'étape");
    await waitFor(() => expect(nom).toHaveFocus());
    expect(nom).toHaveValue("Infos pratiques");
    const email = screen.getByRole("group", { name: "Email 1" });
    expect(within(email).getByLabelText("Objet")).toHaveValue("On se voit {prenom}");
    expect(within(email).getByRole("textbox", { name: "Message" })).toBeInTheDocument();

    fireEvent.change(screen.getByLabelText("Phase"), { target: { value: "prepare" } });
    fireEvent.change(nom, { target: { value: "Infos pratiques et covoiturage" } });
    fireEvent.change(within(email).getByLabelText("Objet"), { target: { value: "Salut {prenon}" } });
    expect(within(email).getByText(/Variable inconnue : \{prenon\}/)).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Retirer : tâche Vérifier le covoiturage" }));
    expect(await screen.findByText("Tâche retirée.")).toHaveAttribute("role", "status");
    expect(screen.getByRole("button", { name: "+ Tâche" })).toHaveFocus();
    expect(appels.some((a) => a.method === "PATCH")).toBe(false);

    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    expect(await screen.findByText("Étape enregistrée.")).toHaveAttribute("role", "status");
    const patch = appels.find((a) => a.method === "PATCH")!;
    expect(patch.url).toBe("/api/v1/academio/types/4/workflow/steps/31");
    expect(patch.body).toMatchObject({
      title: "Infos pratiques et covoiturage",
      phase: "prepare",
      anchor: "first_day",
      offset_days: -14,
      at_time: "09:00",
      actions: [
        { id: 50, kind: "email", position: 0, subject: "Salut {prenon}", body: "<div>Bonjour</div>", recipients: ["participants"], send_mode: "auto" },
        { id: 51, _destroy: true },
      ],
    });
    await attendreFocus("button", { name: "Modifier « Infos pratiques et covoiturage »" });
  });

  it("un email avec une vidéo brute : le message se lit, reste tel quel, et ne repart pas", async () => {
    const piece = '<div>Le plan</div><video src="https://exemple.org/v.mp4"></video>';
    const appels = stub([etape(31, "Infos pratiques", [action({ id: 50, genre: "email", titre: "Infos", destinataires: ["participants"], message: piece })])]);
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Modifier « Infos pratiques »" }));
    const email = screen.getByRole("group", { name: "Email 1" });
    expect(within(email).getByRole("group", { name: "Message" })).toHaveTextContent("Le plan");
    expect(within(email).queryByRole("textbox", { name: "Message" })).not.toBeInTheDocument();
    expect(within(email).queryByRole("link", { name: /ancienne/ })).not.toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    await screen.findByText("Étape enregistrée.");
    const ecrite = (appels.find((a) => a.method === "PATCH")!.body as { actions: Record<string, unknown>[] }).actions[0]!;
    expect(ecrite).toMatchObject({ id: 50, kind: "email" });
    expect(ecrite).not.toHaveProperty("body");
  });

  it("un email avec un fichier joint : le message se modifie ici, le fichier gardé repart avec son sgid", async () => {
    const source = '<div>Le plan</div><action-text-attachment sgid="BAh7sgid" content-type="application/pdf" filename="plan.pdf" filesize="2048"></action-text-attachment>';
    const appels = stub([
      etape(31, "Infos pratiques", [
        action({ id: 50, genre: "email", titre: "Infos", destinataires: ["participants"], message: "<div>Le plan</div>", message_editable: true, message_source_html: source }),
      ]),
    ]);
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Modifier « Infos pratiques »" }));
    const email = screen.getByRole("group", { name: "Email 1" });
    expect(within(email).getByRole("textbox", { name: "Message" })).toBeInTheDocument();
    expect(within(email).getByText("plan.pdf (2 Ko)")).toBeInTheDocument();
    expect(within(email).getByRole("button", { name: "Joindre un fichier" })).toBeInTheDocument();
    expect(within(email).queryByRole("link", { name: "Modifier le message dans l'ancienne interface" })).not.toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    await screen.findByText("Étape enregistrée.");
    const ecrite = (appels.find((a) => a.method === "PATCH")!.body as { actions: { body: string }[] }).actions[0]!;
    expect(ecrite.body).toContain('sgid="BAh7sgid"');
  });

  it("ajouter une étape : le nom manquant est dit, puis elle est créée et reçoit le focus", async () => {
    const appels = stub([INFOS()]);
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Ajouter une étape à la phase Avant" }));
    const formulaire = screen.getByRole("form", { name: "Nouvelle étape" });
    const nom = within(formulaire).getByLabelText("Nom de l'étape");
    await waitFor(() => expect(nom).toHaveFocus());
    expect(within(formulaire).getByLabelText("Repère")).toHaveValue("first_day");
    fireEvent.click(within(formulaire).getByRole("button", { name: "Enregistrer" }));
    expect(nom).toHaveAttribute("aria-invalid", "true");
    expect(nom).toHaveAccessibleDescription("Le nom de l'étape est obligatoire.");
    expect(appels.some((a) => a.method === "POST")).toBe(false);

    fireEvent.change(nom, { target: { value: "Fin de journée" } });
    fireEvent.change(within(formulaire).getByLabelText("Tâche à faire"), { target: { value: "Ranger le matériel" } });
    fireEvent.click(within(formulaire).getByRole("button", { name: "Enregistrer" }));
    expect(await screen.findByText("Étape ajoutée.")).toBeInTheDocument();
    expect(appels.find((a) => a.method === "POST")).toMatchObject({
      url: "/api/v1/academio/types/4/workflow/steps",
      body: { title: "Fin de journée", phase: "before", actions: [{ kind: "task", title: "Ranger le matériel", position: 0 }] },
    });
    await attendreFocus("button", { name: "Modifier « Fin de journée »" });
  });

  it("insérer une étape entre deux autres : le « + » ouvre le formulaire à sa place, l'étape d'avant part avec, le focus est sur le nom puis sur la neuve", async () => {
    const appels = stub([etape(1, "Annoncer"), etape(2, "Confirmer"), etape(3, "Relancer")]);
    renderPage();
    const inserer = await screen.findByRole("button", { name: "Insérer une étape ici, après « Annoncer »" });
    fireEvent.click(inserer);
    const formulaire = screen.getByRole("form", { name: "Nouvelle étape" });
    await waitFor(() => expect(within(formulaire).getByLabelText("Nom de l'étape")).toHaveFocus());
    expect(appels.some((a) => a.method === "POST")).toBe(false);
    fireEvent.change(within(formulaire).getByLabelText("Nom de l'étape"), { target: { value: "Entre les deux" } });
    fireEvent.change(within(formulaire).getByLabelText("Tâche à faire"), { target: { value: "Vérifier" } });
    fireEvent.click(within(formulaire).getByRole("button", { name: "Enregistrer" }));
    expect(await screen.findByText("Étape ajoutée.")).toBeInTheDocument();
    expect(appels.find((a) => a.method === "POST")).toMatchObject({
      url: "/api/v1/academio/types/4/workflow/steps",
      body: { title: "Entre les deux", phase: "before", insert_after_id: 1 },
    });
    await waitFor(() => expect(titres()).toEqual(["Annoncer", "Entre les deux", "Confirmer", "Relancer"]));
    await attendreFocus("button", { name: "Modifier « Entre les deux »" });
  });

  it("supprimer une étape : une confirmation sur place, Garder rend le focus, confirmer supprime", async () => {
    const appels = stub([INFOS()]);
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Modifier « Infos pratiques »" }));
    fireEvent.click(screen.getByRole("button", { name: "Supprimer l'étape" }));
    const titre = await screen.findByRole("heading", { name: "Supprimer « Infos pratiques » ?" });
    await waitFor(() => expect(titre).toHaveFocus());
    expect(screen.getByText(/Les 2 choses qu'elle crée disparaissent avec elle/)).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Garder l'étape" }));
    await waitFor(() => expect(screen.getByLabelText("Nom de l'étape")).toHaveFocus());

    fireEvent.click(screen.getByRole("button", { name: "Supprimer l'étape" }));
    const confirmation = await screen.findByRole("region", { name: "Supprimer « Infos pratiques » ?" });
    fireEvent.click(within(confirmation).getByRole("button", { name: "Supprimer l'étape" }));
    expect(await screen.findByText("Étape supprimée.")).toBeInTheDocument();
    expect(appels.some((a) => a.method === "DELETE" && a.url === "/api/v1/academio/types/4/workflow/steps/31")).toBe(true);
    await attendreFocus("button", { name: "Ajouter une étape à la phase Avant" });
  });

  it("un email déjà en place s'allume par le réglage du type", async () => {
    const appels = stub([]);
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Désactivé, Relance de solde" }));
    expect(await screen.findByText("« Relance de solde » est activé pour ce type.")).toHaveAttribute("role", "status");
    expect(appels.find((a) => a.method === "PATCH")).toMatchObject({ url: "/api/v1/academio/types/4", body: { email_settings: { balance: true } } });
  });

  it("les rôles par défaut : choisir n'enregistre rien, le bouton enregistre", async () => {
    const appels = stub([]);
    renderPage();
    const coordination = await screen.findByRole("combobox", { name: "Coordination" });
    fireEvent.click(coordination);
    fireEvent.change(coordination, { target: { value: "hugo" } });
    fireEvent.click(within(screen.getByRole("listbox", { name: "Coordination" })).getByRole("option", { name: "Hugo Exemple" }));
    expect(screen.getByRole("combobox", { name: "Animation" })).toHaveValue("Comme la coordination");
    expect(appels.some((a) => a.method === "PATCH")).toBe(false);
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer les rôles" }));
    expect(await screen.findByText("Les rôles sont enregistrés.")).toBeInTheDocument();
    expect(appels.find((a) => a.method === "PATCH")).toMatchObject({ url: "/api/v1/academio/types/4/workflow/roles", body: { roles: { coordination: 22, trainers: "" } } });
  });

  it("sans la lentille : ni requête ni écran", async () => {
    const appels = stub([], { grants: [] });
    renderPage();
    expect(await screen.findByRole("heading", { name: "Accès réservé" })).toBeInTheDocument();
    expect(appels.some((a) => a.url.includes("/my/academy"))).toBe(false);
  });
});

describe("Academy, workflow d'un type vu par rôle", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  const parcours = () => screen.getByRole("region", { name: /·/ });
  const lignes = () =>
    within(parcours())
      .getAllByRole("listitem")
      .map((li) => li.textContent);

  it("« Par rôle » : un rôle à la fois, une phrase par moment, gardé dans l'adresse", async () => {
    stub([INFOS()]);
    const router = renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Par rôle" }));
    expect(screen.getByRole("button", { name: "Par rôle" })).toHaveAttribute("aria-pressed", "true");
    expect(router.state.location.search).toBe("?view=roles");
    // L'éditeur se retire : on ne modifie qu'en « Par phase ».
    expect(screen.queryByRole("heading", { name: "Qui fait quoi" })).not.toBeInTheDocument();

    // Participant·e d'abord : l'email du workflow ; le rappel remplacé et la relance éteinte n'y sont pas.
    expect(screen.getByRole("button", { name: "Participant·e" })).toHaveAttribute("aria-pressed", "true");
    expect(parcours()).toHaveTextContent("Reçoit 1 email. N'a rien à faire.");
    expect(lignes()).toEqual(["J-14 · 9hReçoit « Infos »"]);

    fireEvent.click(screen.getByRole("button", { name: "Coordination" }));
    expect(router.state.location.search).toBe("?view=roles&role=coordination");
    expect(parcours()).toHaveTextContent("Coordination · Qui a créé la session");
    expect(lignes()).toEqual(["J-14 · 9hVérifier le covoiturage"]);

    fireEvent.click(screen.getByRole("button", { name: "Par phase" }));
    expect(router.state.location.search).toBe("");
    expect(await screen.findByRole("heading", { name: "Qui fait quoi" })).toBeInTheDocument();
  });

  it("un email à relire donne une tâche à la coordination ; un rôle sans personne retombe sur elle", async () => {
    const tot = {
      ...etape(30, "Commander", [action({ id: 60, genre: "task", titre: "Commander les repas", role: "coordination" })]),
      decalage: -60,
      moment: "J-60",
    };
    const equipe = etape(32, "Équipe", [
      action({ id: 70, genre: "email", titre: "Détails pour l'équipe", destinataires: ["trainers", "coordination"], envoi: "review" }),
      action({ id: 71, genre: "task", titre: "Préparer le matériel", role: "trainers" }),
      action({ id: 72, genre: "event", titre: "Préparation logistique", duree_minutes: 60 }),
    ]);
    stub([equipe, tot]);
    renderPage("/academy/types/4/workflow?view=roles&role=trainers");
    expect(await screen.findByRole("button", { name: "Animation" })).toHaveAttribute("aria-pressed", "true");
    expect(parcours()).toHaveTextContent("1 tâche, 1 email et 1 rendez-vous.");
    expect(parcours()).toHaveTextContent("Personne n'est choisi pour ce rôle : ses tâches vont à la coordination.");
    expect(lignes()).toEqual([
      "J-14 · 9hReçoit « Détails pour l'équipe »",
      "J-14 · 9hPréparer le matériel",
      "J-14 · 9hRendez-vous : Préparation logistique, 1 h",
    ]);

    fireEvent.click(screen.getByRole("button", { name: "Coordination" }));
    // Rangé par moment (J-60 avant J-14), l'email à relire devient sa tâche, sans doublon « Reçoit ».
    expect(lignes()).toEqual([
      "J-60Commander les repas",
      "J-14 · 9hRelire et envoyer « Détails pour l'équipe »",
      "J-14 · 9hRendez-vous : Préparation logistique, 1 h",
    ]);
    expect(parcours()).not.toHaveTextContent("Personne n'est choisi");
  });
});
