import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { ActionWorkflow, StepType, WorkflowOfType } from "../../api/academyTypes";
import { answerEmptyTableOfContents } from "../../test/emptyTableOfContents";
import { waitFocus } from "../../test/waitFor";

const me = (grants: string[]) => ({
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants,
  },
});

const choice = (key: string, label: string) => ({ cle: key, libelle: label });

const action = (a: Partial<ActionWorkflow> & Pick<ActionWorkflow, "id" | "genre" | "titre">): ActionWorkflow => ({
  genre_libelle: a.genre === "task" ? "Tâche" : a.genre === "email" ? "Email" : "Événement",
  role: null, echeance_jours: null, verification: null, destinataires: [], objet: "", message: "", envoi: "auto", rattrapage: false,
  duree_minutes: null, variables_inconnues: [],
  ...a,
});

const step = (id: number, title: string, actions: ActionWorkflow[] = []): StepType => ({
  id, titre: title, phase: "before", ancre: "first_day", decalage: -14, heure: "09:00", moment: "J-14 · 9h",
  moment_phrase: "14 jours avant la 1re journée, à 9h", actions,
});

const PHASES = [choice("prepare", "Préparer"), choice("before", "Avant")];

function workflow(steps: StepType[]): WorkflowOfType {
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
      ancres: [choice("created", "la création de la session"), choice("first_day", "la 1re journée")],
      ancres_par_phase: { prepare: "created", before: "first_day" },
      genres: [choice("task", "Tâche"), choice("email", "Email"), choice("event", "Événement")],
      roles: [choice("coordination", "Coordination"), choice("trainers", "Animation")],
      destinataires: [choice("participants", "Participant·es"), choice("trainers", "Animateur·rices")],
      verifications: [choice("venues", "Les lieux sont renseignés")],
      envois: [choice("auto", "Automatique"), choice("review", "À relire avant l'envoi")],
      variables: ["prenom", "session"],
    },
    phases: [
      { cle: "prepare", libelle: "Préparer", indice: "dès la création de la session", etapes: [], deja_en_place: [] },
      {
        cle: "before", libelle: "Avant", indice: "compté depuis les séances à venir",
        etapes: steps,
        deja_en_place: [
          { cle: "reminder", libelle: "Rappel de séance", moment: "J-7 · chaque séance", texte: "Rappelle la séance.", actif: true, remplace: true },
          { cle: "balance", libelle: "Relance de solde", moment: "J-7 · chaque séance", texte: "Relance le solde.", actif: false, remplace: false },
        ],
      },
    ],
  };
}

const INFOS = () =>
  step(31, "Infos pratiques", [
    action({ id: 50, genre: "email", titre: "Infos", destinataires: ["participants"], objet: "On se voit {prenom}", message: "<div>Bonjour</div>" }),
    action({ id: 51, genre: "task", titre: "Vérifier le covoiturage", role: "coordination", echeance_jours: 2 }),
  ]);

type Call = { url: string; method: string; body?: unknown };

// Le serveur joué : un workflow qui change avec les gestes, relu après chacun.
function stub(departure: StepType[], { grants = ["academio"] }: { grants?: string[] } = {}) {
  const calls: Call[] = [];
  let steps = departure;
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      const method = init?.method ?? "GET";
      const body = init?.body ? JSON.parse(String(init.body)) : undefined;
      calls.push({ url, method, body });
      const ok = (body: unknown, s = 200) => Promise.resolve(new Response(s === 204 ? null : JSON.stringify(body), { status: s }));
      if (url.endsWith("/me")) return ok(me(grants));
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      if (url.endsWith("/my/academy/types/4/workflow")) return ok({ academy_workflow: workflow(steps) });
      const base = "/api/v1/academio/types/4/workflow";
      if (url === `${base}/seed` || url === `${base}/copy`) {
        steps = [step(40, "Définir l'essentiel")];
        return ok({ workflow: {} });
      }
      const moved = url.match(/steps\/(\d+)\/move$/);
      if (moved) {
        const i = steps.findIndex((e) => e.id === Number(moved[1]));
        const j = body.direction === "up" ? i - 1 : i + 1;
        if (j >= 0 && j < steps.length) {
          const copy = [...steps];
          [copy[i], copy[j]] = [copy[j]!, copy[i]!];
          steps = copy;
        }
        return ok({ workflow: {} });
      }
      if (url === `${base}/steps` && method === "POST") {
        const fresh = step(77, body.title);
        const after = steps.findIndex((e) => e.id === body.insert_after_id);
        steps = after < 0 ? [...steps, fresh] : [...steps.slice(0, after + 1), fresh, ...steps.slice(after + 1)];
        return ok({ step: { id: 77 } }, 201);
      }
      const a = url.match(/steps\/(\d+)$/);
      if (a && method === "PATCH") {
        steps = steps.map((e) => (e.id === Number(a[1]) ? { ...e, titre: body.title } : e));
        return ok({ step: { id: Number(a[1]) } });
      }
      if (a && method === "DELETE") {
        steps = steps.filter((e) => e.id !== Number(a[1]));
        return ok(null, 204);
      }
      if (url === `${base}/roles`) return ok({ roles: {} });
      if (url === "/api/v1/academio/types/4" && method === "PATCH") return ok({ type: {} });
      return ok({});
    }),
  );
  return calls;
}

function renderPage(entry = "/academy/types/4/workflow") {
  const router = createMemoryRouter(routes, { initialEntries: [entry] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return router;
}

const titles = () => screen.getAllByTestId("etape").map((e) => within(e).getByRole("heading", { level: 3 }).textContent);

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
    const calls = stub([]);
    renderPage();
    expect(await screen.findByRole("heading", { name: "Pas encore de workflow pour cette activité" })).toBeInTheDocument();
    // Choisir la source ne copie rien : seul le bouton copie.
    const source = screen.getByRole("combobox", { name: "ou copier celui de" });
    expect(source).toHaveValue("Greffe de fruitiers");
    fireEvent.click(source);
    fireEvent.change(source, { target: { value: "douce" } });
    fireEvent.click(within(screen.getByRole("listbox", { name: "ou copier celui de" })).getByRole("option", { name: "Taille douce" }));
    expect(calls.some((a) => a.method === "POST")).toBe(false);
    fireEvent.click(screen.getByRole("button", { name: "Copier" }));
    expect(await screen.findByText("Le workflow de « Taille douce » a été copié.")).toHaveAttribute("role", "status");
    expect(calls.find((a) => a.method === "POST")).toMatchObject({ url: "/api/v1/academio/types/4/workflow/copy", body: { from: 8 } });
    await waitFocus("heading", { level: 1, name: "Workflow" });
    expect(await screen.findByRole("heading", { level: 3, name: "Définir l'essentiel" })).toBeInTheDocument();
  });

  it("partir du workflow conseillé", async () => {
    const calls = stub([]);
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Partir du workflow conseillé" }));
    expect(await screen.findByText(/Le workflow conseillé est en place/)).toBeInTheDocument();
    expect(calls.some((a) => a.method === "POST" && a.url.endsWith("/workflow/seed"))).toBe(true);
  });

  it("monter et descendre une étape : le focus reste sur le bouton, les bouts de phase sont aria-disabled", async () => {
    const calls = stub([step(1, "Annoncer"), step(2, "Confirmer"), step(3, "Relancer")]);
    renderPage();
    const moveUpFirst = await screen.findByRole("button", { name: "Monter « Annoncer »" });
    expect(moveUpFirst).toHaveAttribute("aria-disabled", "true");
    fireEvent.click(moveUpFirst);
    expect(calls.some((a) => a.url.endsWith("/move"))).toBe(false);
    expect(screen.getByRole("button", { name: "Descendre « Relancer »" })).toHaveAttribute("aria-disabled", "true");

    const moveDown = screen.getByRole("button", { name: "Descendre « Annoncer »" });
    moveDown.focus();
    fireEvent.click(moveDown);
    await waitFor(() => expect(titles()).toEqual(["Confirmer", "Annoncer", "Relancer"]));
    expect(calls.find((a) => a.url.endsWith("/move"))).toMatchObject({ url: "/api/v1/academio/types/4/workflow/steps/1/move", method: "PATCH", body: { direction: "down" } });
    await waitFocus("button", { name: "Descendre « Annoncer »" });
    expect(screen.getByText("« Annoncer » descend d'un cran.")).toHaveAttribute("role", "status");
    expect(document.activeElement).not.toBe(document.body);
  });

  it("modifier une étape : le formulaire s'ouvre à sa place, rien ne part avant Enregistrer, le focus revient", async () => {
    const calls = stub([INFOS()]);
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Modifier « Infos pratiques »" }));
    const name = screen.getByLabelText("Nom de l'étape");
    await waitFor(() => expect(name).toHaveFocus());
    expect(name).toHaveValue("Infos pratiques");
    const email = screen.getByRole("group", { name: "Email 1" });
    expect(within(email).getByLabelText("Objet")).toHaveValue("On se voit {prenom}");
    expect(within(email).getByRole("textbox", { name: "Message" })).toBeInTheDocument();

    fireEvent.change(screen.getByLabelText("Phase"), { target: { value: "prepare" } });
    fireEvent.change(name, { target: { value: "Infos pratiques et covoiturage" } });
    fireEvent.change(within(email).getByLabelText("Objet"), { target: { value: "Salut {prenon}" } });
    expect(within(email).getByText(/Variable inconnue : \{prenon\}/)).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Retirer : tâche Vérifier le covoiturage" }));
    expect(await screen.findByText("Tâche retirée.")).toHaveAttribute("role", "status");
    expect(screen.getByRole("button", { name: "+ Tâche" })).toHaveFocus();
    expect(calls.some((a) => a.method === "PATCH")).toBe(false);

    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    expect(await screen.findByText("Étape enregistrée.")).toHaveAttribute("role", "status");
    const patch = calls.find((a) => a.method === "PATCH")!;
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
    await waitFocus("button", { name: "Modifier « Infos pratiques et covoiturage »" });
  });

  it("un email avec une vidéo brute : le message se lit, reste tel quel, et ne repart pas", async () => {
    const record = '<div>Le plan</div><video src="https://exemple.org/v.mp4"></video>';
    const calls = stub([step(31, "Infos pratiques", [action({ id: 50, genre: "email", titre: "Infos", destinataires: ["participants"], message: record })])]);
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Modifier « Infos pratiques »" }));
    const email = screen.getByRole("group", { name: "Email 1" });
    expect(within(email).getByRole("group", { name: "Message" })).toHaveTextContent("Le plan");
    expect(within(email).queryByRole("textbox", { name: "Message" })).not.toBeInTheDocument();
    expect(within(email).queryByRole("link", { name: /ancienne/ })).not.toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    await screen.findByText("Étape enregistrée.");
    const written = (calls.find((a) => a.method === "PATCH")!.body as { actions: Record<string, unknown>[] }).actions[0]!;
    expect(written).toMatchObject({ id: 50, kind: "email" });
    expect(written).not.toHaveProperty("body");
  });

  it("un email avec un fichier joint : le message se modifie ici, le fichier gardé repart avec son sgid", async () => {
    const source = '<div>Le plan</div><action-text-attachment sgid="BAh7sgid" content-type="application/pdf" filename="plan.pdf" filesize="2048"></action-text-attachment>';
    const calls = stub([
      step(31, "Infos pratiques", [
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
    const written = (calls.find((a) => a.method === "PATCH")!.body as { actions: { body: string }[] }).actions[0]!;
    expect(written.body).toContain('sgid="BAh7sgid"');
  });

  it("ajouter une étape : le nom manquant est dit, puis elle est créée et reçoit le focus", async () => {
    const calls = stub([INFOS()]);
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Ajouter une étape à la phase Avant" }));
    const form = screen.getByRole("form", { name: "Nouvelle étape" });
    const name = within(form).getByLabelText("Nom de l'étape");
    await waitFor(() => expect(name).toHaveFocus());
    expect(within(form).getByLabelText("Repère")).toHaveValue("first_day");
    fireEvent.click(within(form).getByRole("button", { name: "Enregistrer" }));
    expect(name).toHaveAttribute("aria-invalid", "true");
    expect(name).toHaveAccessibleDescription("Le nom de l'étape est obligatoire.");
    expect(calls.some((a) => a.method === "POST")).toBe(false);

    fireEvent.change(name, { target: { value: "Fin de journée" } });
    fireEvent.change(within(form).getByLabelText("Tâche à faire"), { target: { value: "Ranger le matériel" } });
    fireEvent.click(within(form).getByRole("button", { name: "Enregistrer" }));
    expect(await screen.findByText("Étape ajoutée.")).toBeInTheDocument();
    expect(calls.find((a) => a.method === "POST")).toMatchObject({
      url: "/api/v1/academio/types/4/workflow/steps",
      body: { title: "Fin de journée", phase: "before", actions: [{ kind: "task", title: "Ranger le matériel", position: 0 }] },
    });
    await waitFocus("button", { name: "Modifier « Fin de journée »" });
  });

  it("insérer une étape entre deux autres : le « + » ouvre le formulaire à sa place, l'étape d'avant part avec, le focus est sur le nom puis sur la neuve", async () => {
    const calls = stub([step(1, "Annoncer"), step(2, "Confirmer"), step(3, "Relancer")]);
    renderPage();
    const insert = await screen.findByRole("button", { name: "Insérer une étape ici, après « Annoncer »" });
    fireEvent.click(insert);
    const form = screen.getByRole("form", { name: "Nouvelle étape" });
    await waitFor(() => expect(within(form).getByLabelText("Nom de l'étape")).toHaveFocus());
    expect(calls.some((a) => a.method === "POST")).toBe(false);
    fireEvent.change(within(form).getByLabelText("Nom de l'étape"), { target: { value: "Entre les deux" } });
    fireEvent.change(within(form).getByLabelText("Tâche à faire"), { target: { value: "Vérifier" } });
    fireEvent.click(within(form).getByRole("button", { name: "Enregistrer" }));
    expect(await screen.findByText("Étape ajoutée.")).toBeInTheDocument();
    expect(calls.find((a) => a.method === "POST")).toMatchObject({
      url: "/api/v1/academio/types/4/workflow/steps",
      body: { title: "Entre les deux", phase: "before", insert_after_id: 1 },
    });
    await waitFor(() => expect(titles()).toEqual(["Annoncer", "Entre les deux", "Confirmer", "Relancer"]));
    await waitFocus("button", { name: "Modifier « Entre les deux »" });
  });

  it("supprimer une étape : une confirmation sur place, Garder rend le focus, confirmer supprime", async () => {
    const calls = stub([INFOS()]);
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Modifier « Infos pratiques »" }));
    fireEvent.click(screen.getByRole("button", { name: "Supprimer l'étape" }));
    const title = await screen.findByRole("heading", { name: "Supprimer « Infos pratiques » ?" });
    await waitFor(() => expect(title).toHaveFocus());
    expect(screen.getByText(/Les 2 choses qu'elle crée disparaissent avec elle/)).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Garder l'étape" }));
    await waitFor(() => expect(screen.getByLabelText("Nom de l'étape")).toHaveFocus());

    fireEvent.click(screen.getByRole("button", { name: "Supprimer l'étape" }));
    const confirmation = await screen.findByRole("region", { name: "Supprimer « Infos pratiques » ?" });
    fireEvent.click(within(confirmation).getByRole("button", { name: "Supprimer l'étape" }));
    expect(await screen.findByText("Étape supprimée.")).toBeInTheDocument();
    expect(calls.some((a) => a.method === "DELETE" && a.url === "/api/v1/academio/types/4/workflow/steps/31")).toBe(true);
    await waitFocus("button", { name: "Ajouter une étape à la phase Avant" });
  });

  it("un email déjà en place s'allume par le réglage du type", async () => {
    const calls = stub([]);
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Désactivé, Relance de solde" }));
    expect(await screen.findByText("« Relance de solde » est activé pour ce type.")).toHaveAttribute("role", "status");
    expect(calls.find((a) => a.method === "PATCH")).toMatchObject({ url: "/api/v1/academio/types/4", body: { email_settings: { balance: true } } });
  });

  it("les rôles par défaut : choisir n'enregistre rien, le bouton enregistre", async () => {
    const calls = stub([]);
    renderPage();
    const coordination = await screen.findByRole("combobox", { name: "Coordination" });
    fireEvent.click(coordination);
    fireEvent.change(coordination, { target: { value: "hugo" } });
    fireEvent.click(within(screen.getByRole("listbox", { name: "Coordination" })).getByRole("option", { name: "Hugo Exemple" }));
    expect(screen.getByRole("combobox", { name: "Animation" })).toHaveValue("Comme la coordination");
    expect(calls.some((a) => a.method === "PATCH")).toBe(false);
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer les rôles" }));
    expect(await screen.findByText("Les rôles sont enregistrés.")).toBeInTheDocument();
    expect(calls.find((a) => a.method === "PATCH")).toMatchObject({ url: "/api/v1/academio/types/4/workflow/roles", body: { roles: { coordination: 22, trainers: "" } } });
  });

  it("sans la lentille : ni requête ni écran", async () => {
    const calls = stub([], { grants: [] });
    renderPage();
    expect(await screen.findByRole("heading", { name: "Accès réservé" })).toBeInTheDocument();
    expect(calls.some((a) => a.url.includes("/my/academy"))).toBe(false);
  });
});

describe("Academy, workflow d'un type vu par rôle", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  const journey = () => screen.getByRole("region", { name: /·/ });
  const rows = () =>
    within(journey())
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
    expect(journey()).toHaveTextContent("Reçoit 1 email. N'a rien à faire.");
    expect(rows()).toEqual(["J-14 · 9hReçoit « Infos »"]);

    fireEvent.click(screen.getByRole("button", { name: "Coordination" }));
    expect(router.state.location.search).toBe("?view=roles&role=coordination");
    expect(journey()).toHaveTextContent("Coordination · Qui a créé la session");
    expect(rows()).toEqual(["J-14 · 9hVérifier le covoiturage"]);

    fireEvent.click(screen.getByRole("button", { name: "Par phase" }));
    expect(router.state.location.search).toBe("");
    expect(await screen.findByRole("heading", { name: "Qui fait quoi" })).toBeInTheDocument();
  });

  it("un email à relire donne une tâche à la coordination ; un rôle sans personne retombe sur elle", async () => {
    const early = {
      ...step(30, "Commander", [action({ id: 60, genre: "task", titre: "Commander les repas", role: "coordination" })]),
      decalage: -60,
      moment: "J-60",
    };
    const team = step(32, "Équipe", [
      action({ id: 70, genre: "email", titre: "Détails pour l'équipe", destinataires: ["trainers", "coordination"], envoi: "review" }),
      action({ id: 71, genre: "task", titre: "Préparer le matériel", role: "trainers" }),
      action({ id: 72, genre: "event", titre: "Préparation logistique", duree_minutes: 60 }),
    ]);
    stub([team, early]);
    renderPage("/academy/types/4/workflow?view=roles&role=trainers");
    expect(await screen.findByRole("button", { name: "Animation" })).toHaveAttribute("aria-pressed", "true");
    expect(journey()).toHaveTextContent("1 tâche, 1 email et 1 rendez-vous.");
    expect(journey()).toHaveTextContent("Personne n'est choisi pour ce rôle : ses tâches vont à la coordination.");
    expect(rows()).toEqual([
      "J-14 · 9hReçoit « Détails pour l'équipe »",
      "J-14 · 9hPréparer le matériel",
      "J-14 · 9hRendez-vous : Préparation logistique, 1 h",
    ]);

    fireEvent.click(screen.getByRole("button", { name: "Coordination" }));
    // Rangé par moment (J-60 avant J-14), l'email à relire devient sa tâche, sans doublon « Reçoit ».
    expect(rows()).toEqual([
      "J-60Commander les repas",
      "J-14 · 9hRelire et envoyer « Détails pour l'équipe »",
      "J-14 · 9hRendez-vous : Préparation logistique, 1 h",
    ]);
    expect(journey()).not.toHaveTextContent("Personne n'est choisi");
  });
});
