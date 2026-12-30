import { cleanup, fireEvent, screen, waitFor, within } from "@testing-library/react";
import { afterEach, describe, expect, it, vi } from "vitest";
import type { EquipeDeMission, Engagement, FormulaireMission } from "../../api/missionCoordination";
import type { Mission } from "../../api/memberMissions";
import { attendreFocus } from "../../test/attentes";
import { renderPage } from "../../test/hubSettings";
import { repondreSommaireVide } from "../../test/sommaireVide";

// La coordination d'une mission (v2) : le formulaire, l'équipe, les heures,
// l'engagement et la décision sur une idée. Personnes fictives.

vi.mock("../../api/envoiDirect", async (original) => ({
  ...(await original<typeof import("../../api/envoiDirect")>()),
  envoyerFichier: vi.fn((file: File) => Promise.resolve(`signed-${file.name}`)),
}));

const FORMULAIRE: FormulaireMission = {
  mission: {
    id: null, hub_id: 1, title: "", description_html: "", status: "open", category: null, duration_kind: "role", starts_on: null, ends_on: null,
    places: 1, hours_envelope: null, location_kind: "on_site", location: "", first_step: false, referent_id: null, outcomes: [], indicators: [], photos: [],
  },
  hubs: [{ id: 1, name: "Semisto Wallonie" }],
  candidates: [
    { id: 11, name: "Léa Martin", hub_id: 1 },
    { id: 12, name: "Noé Dubois", hub_id: 1 },
  ],
  default_referents: { "1": { id: 12, name: "Noé Dubois" } },
  statuses: [
    { key: "open", label: "À pourvoir" },
    { key: "filled", label: "En cours" },
  ],
  categories: [{ key: "experience", label: "Experience" }],
  duration_kinds: [
    { key: "one_off", label: "Ponctuelle (des dates)" },
    { key: "role", label: "Rôle au long cours" },
  ],
  location_kinds: [
    { key: "on_site", label: "Sur place" },
    { key: "remote", label: "À distance" },
  ],
  limits: { max_photos: 12, places: 50 },
};

const EQUIPE: EquipeDeMission = {
  mission: { id: 7, title: "Tenir la grainothèque", role: true, project: null },
  admin: true,
  can_review: true,
  places: 2,
  free_places: 1,
  team: [{ id: 5, status: "pending", member: { id: 11, name: "Léa Martin" } }],
  candidates: [{ id: 12, name: "Noé Dubois" }],
  projects: [{ id: 3, name: "Grainothèque" }],
  hours: {
    envelope: 4,
    envelope_label: "Temps prévu par mois (h)",
    only_enlarge: false,
    flags: [
      { id: 1, who: "Noé Dubois", line: "Grainothèque · 9 octobre 2026 · 2 h", own: false, own_text: "Ce sont tes heures : une autre personne dit ok." },
      { id: 2, who: "Moi", line: "Grainothèque · 2 octobre 2026 · 3 h", own: true, own_text: "Ce sont tes heures : une autre personne dit ok." },
    ],
  },
};

const MISSION = {
  id: 7, title: "Tenir la grainothèque", admin: true, member_visible: true, status: { key: "open", label: "À pourvoir" }, category: null, first_step: false,
  v1_href: "/my/missions/7", accomplished: null, assignment: null, photos: [], description_html: "", outcomes: [], indicators: [],
  updates: { can_post: false, post_href: "", items: [] }, details: { duration: "", location: "", remote: false, places: "1 place", envelope: null },
  referent: null, proposal: null, crest_url: null, crest: null, team: null, sown: null, interest: null,
} as unknown as Mission;

type Appel = { url: string; method: string; body?: unknown };
type Route = (url: string, method: string, body: unknown) => { status?: number; body: unknown } | undefined;

function stub(route: Route) {
  const appels: Appel[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      const method = init?.method ?? "GET";
      const body = init?.body ? JSON.parse(init.body as string) : undefined;
      appels.push({ url, method, body });
      const ok = (b: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(b), { status: s }));
      if (url.endsWith("/me")) {
        return ok({ me: { id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member", current_hub: { id: 1, name: "Semisto Wallonie" }, hubs: [], grants: [] } });
      }
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      const r = route(url, method, body);
      if (r) return ok(r.body, r.status ?? 200);
      if (method === "GET" && /\/my\/missions\/\d+$/.test(url)) return ok({ member_mission: MISSION });
      return ok({ error: { code: "not_found" } }, 404);
    }),
  );
  return appels;
}

describe("Publier ou corriger une mission", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("un titre vide est refusé sur place : le champ le dit, le focus y va, rien n'est envoyé", async () => {
    const appels = stub((url) => (url === "/api/v1/my/missions/new/form" ? { body: { mission_form: FORMULAIRE } } : undefined));
    renderPage("/member/missions/new");
    await attendreFocus("heading", { level: 1, name: "Nouvelle mission" });
    fireEvent.click(await screen.findByRole("button", { name: "Publier la mission" }));
    const titre = screen.getByRole("textbox", { name: /Titre/ });
    expect(titre).toHaveAttribute("aria-invalid", "true");
    expect(titre).toHaveAccessibleDescription("Indique le titre de la mission.");
    expect(document.activeElement).toBe(titre);
    expect(appels.some((a) => a.method === "POST")).toBe(false);
  });

  it("publie : le corps porte le titre, les lignes et le référent ; on arrive sur la mission", async () => {
    const appels = stub((url, method) => {
      if (url === "/api/v1/my/missions/new/form") return { body: { mission_form: FORMULAIRE } };
      if (url === "/api/v1/my/missions" && method === "POST") return { status: 201, body: { member_mission: { ...MISSION, id: 9 }, notice: "La mission est publiée." } };
      return undefined;
    });
    renderPage("/member/missions/new");
    fireEvent.change(await screen.findByRole("textbox", { name: /Titre/ }), { target: { value: "Accueillir les visites" } });
    fireEvent.change(screen.getByRole("textbox", { name: "Résultat 1" }), { target: { value: "Trois visites par mois" } });
    fireEvent.change(screen.getByRole("textbox", { name: "Temps prévu (heures)" }), { target: { value: "6,5" } });
    fireEvent.click(screen.getByRole("button", { name: "Publier la mission" }));
    await waitFor(() => expect(appels.some((a) => a.method === "POST")).toBe(true));
    const corps = appels.find((a) => a.method === "POST")!.body as { mission: Record<string, unknown>; default_referent: boolean };
    expect(corps.mission).toMatchObject({
      hub_id: 1, title: "Accueillir les visites", status: "open", duration_kind: "role", places: "1", hours_envelope: "6.5", referent_id: null,
      outcomes: [{ title: "Trois visites par mois", achieved: false }],
    });
    expect(corps.default_referent).toBe(false);
    await attendreFocus("heading", { level: 1, name: "Tenir la grainothèque" });
  });

  it("un refus du serveur nomme le champ fautif : aria-invalid, description, focus", async () => {
    stub((url, method) => {
      if (url === "/api/v1/my/missions/new/form") return { body: { mission_form: FORMULAIRE } };
      if (method === "POST") return { status: 422, body: { error: { code: "invalid", message: "Fin doit être après le début", fields: { ends_on: "Fin doit être après le début" } } } };
      return undefined;
    });
    renderPage("/member/missions/new");
    fireEvent.change(await screen.findByRole("textbox", { name: /Titre/ }), { target: { value: "Une mission" } });
    fireEvent.click(screen.getByRole("button", { name: "Publier la mission" }));
    const fin = await screen.findByLabelText("Fin");
    await waitFor(() => expect(fin).toHaveAttribute("aria-invalid", "true"));
    expect(fin).toHaveAccessibleDescription(/Fin doit être après le début/);
    expect(document.activeElement).toBe(fin);
  });

  it("corriger : le formulaire reprend les valeurs, et PATCH la mission", async () => {
    const valeurs = { ...FORMULAIRE.mission, id: 7, title: "Tenir la grainothèque", outcomes: [{ id: 4, title: "Un inventaire", achieved: true }] };
    const appels = stub((url, method) => {
      if (url === "/api/v1/my/missions/7/form") return { body: { mission_form: { ...FORMULAIRE, mission: valeurs } } };
      if (url === "/api/v1/my/missions/7" && method === "PATCH") return { body: { member_mission: MISSION, notice: "La mission est à jour." } };
      return undefined;
    });
    renderPage("/member/missions/7/edit");
    const titre = await screen.findByRole("textbox", { name: /Titre/ });
    expect(titre).toHaveValue("Tenir la grainothèque");
    fireEvent.click(screen.getByRole("button", { name: "Retirer : Un inventaire" }));
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(appels.some((a) => a.method === "PATCH")).toBe(true));
    const corps = appels.find((a) => a.method === "PATCH")!.body as { mission: { outcomes: unknown[]; hub_id?: number } };
    expect(corps.mission.outcomes).toEqual([]);
    expect(corps.mission.hub_id).toBeUndefined();
  });

  describe("les lignes ordonnables gardent le focus", () => {
    const avecResultats = (...titres: string[]) =>
      stub((url) =>
        url === "/api/v1/my/missions/7/form"
          ? { body: { mission_form: { ...FORMULAIRE, mission: { ...FORMULAIRE.mission, id: 7, title: "Tenir", outcomes: titres.map((t, i) => ({ id: i + 1, title: t, achieved: false })) } } } }
          : undefined,
      );

    it("Descendre puis Monter : le focus suit la même flèche à la nouvelle place, même au bout de la liste", async () => {
      avecResultats("Un inventaire", "Un atelier");
      renderPage("/member/missions/7/edit");
      fireEvent.click(await screen.findByRole("button", { name: "Descendre : Un inventaire" }));
      // Arrivé en dernière place : le bouton est aria-disabled mais garde le focus.
      await waitFor(() => expect(screen.getByRole("button", { name: "Descendre : Un inventaire" })).toHaveFocus());
      expect(screen.getByRole("button", { name: "Descendre : Un inventaire" })).toHaveAttribute("aria-disabled", "true");
      fireEvent.click(screen.getByRole("button", { name: "Monter : Un inventaire" }));
      await waitFor(() => expect(screen.getByRole("button", { name: "Monter : Un inventaire" })).toHaveFocus());
      // Monter vers la 1re place : la flèche devient inerte sans perdre le focus.
      fireEvent.click(screen.getByRole("button", { name: "Monter : Un inventaire" }));
      await waitFor(() => expect(document.activeElement).not.toBe(document.body));
      expect(screen.getByRole("button", { name: "Monter : Un inventaire" })).toHaveAttribute("aria-disabled", "true");
      // Une flèche inerte ne déplace rien.
      fireEvent.click(screen.getByRole("button", { name: "Monter : Un inventaire" }));
      expect(screen.getAllByRole("textbox", { name: /^Résultat/ }).length).toBeGreaterThan(0);
    });

    it("Retirer la dernière ligne : le focus va à la ligne d'avant ; plus aucune ligne : au bouton Ajouter", async () => {
      avecResultats("Un inventaire", "Un atelier");
      renderPage("/member/missions/7/edit");
      fireEvent.click(await screen.findByRole("button", { name: "Retirer : Un atelier" }));
      await waitFor(() => expect(document.activeElement).not.toBe(document.body));
      expect(within(screen.getByTestId("mission-outcomes-fieldset")).getByDisplayValue("Un inventaire")).toHaveFocus();
      fireEvent.click(screen.getByRole("button", { name: "Retirer : Un inventaire" }));
      await waitFor(() => expect(screen.getByTestId("mission-outcomes-fieldset-ajouter")).toHaveFocus());
    });
  });

  it("le référent déjà par défaut du hub arrive avec la case « par défaut » cochée", async () => {
    stub((url) =>
      url === "/api/v1/my/missions/7/form" ? { body: { mission_form: { ...FORMULAIRE, mission: { ...FORMULAIRE.mission, id: 7, title: "Tenir", referent_id: 12 } } } } : undefined,
    );
    renderPage("/member/missions/7/edit");
    expect(await screen.findByTestId("mission-default-referent-input")).toBeChecked();
  });

  it("un membre qui n'administre pas le hub n'a pas de formulaire", async () => {
    stub((url) => (url === "/api/v1/my/missions/new/form" ? { status: 404, body: { error: { code: "not_found" } } } : undefined));
    renderPage("/member/missions/new");
    expect(await screen.findByTestId("mission-formulaire-refus")).toHaveTextContent("Seuls les admins du hub");
  });
});

describe("Gérer l'équipe et les heures", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  const gestes = (reponses: Partial<Record<string, { status?: number; body: unknown }>> = {}) =>
    stub((url, method) => {
      if (url === "/api/v1/my/missions/7/team") return { body: { mission_team: EQUIPE } };
      const cle = `${method} ${url.replace("/api/v1", "")}`;
      if (reponses[cle]) return reponses[cle];
      return undefined;
    });

  it("confie la mission à une personne choisie dans la liste, avec la phrase de la v1", async () => {
    const appels = gestes({ "POST /my/missions/7/assignments": { status: 201, body: { member_mission: MISSION, mission_team: { ...EQUIPE, free_places: 0 }, notice: "Noé Dubois est appelé·e sur la mission. Un email lui est parti." } } });
    renderPage("/member/missions/7/manage");
    await attendreFocus("heading", { level: 1, name: "Gérer la mission" });
    fireEvent.click(screen.getByRole("button", { name: "Confier la mission" }));
    expect(await screen.findByRole("alert")).toHaveTextContent("Choisis un membre.");

    const champ = screen.getByRole("combobox", { name: "Confier la mission à" });
    fireEvent.focus(champ);
    fireEvent.change(champ, { target: { value: "noé" } });
    fireEvent.click(await screen.findByRole("option", { name: "Noé Dubois" }));
    fireEvent.click(screen.getByRole("button", { name: "Confier la mission" }));
    await waitFor(() => expect(appels).toContainEqual({ url: "/api/v1/my/missions/7/assignments", method: "POST", body: { member_id: 12 } }));
    await waitFor(() => expect(screen.getByTestId("gerer-notice")).toHaveTextContent("Un email lui est parti."));
    // La dernière place prise : le formulaire disparaît, le focus ne reste pas sur la page.
    await waitFor(() => expect(screen.queryByTestId("mission-assign-form")).toBeNull());
    await waitFor(() => expect(document.activeElement).not.toBe(document.body));
  });

  it("retire un appel après confirmation", async () => {
    const appels = gestes({ "DELETE /my/missions/7/assignments/5": { body: { member_mission: MISSION, mission_team: { ...EQUIPE, team: [] }, notice: "L'appel de Léa Martin est retiré." } } });
    renderPage("/member/missions/7/manage");
    fireEvent.click(await screen.findByRole("button", { name: "Retirer l'appel de Léa Martin" }));
    const confirmation = screen.getByRole("group");
    expect(confirmation).toHaveTextContent("Retirer l'appel de Léa Martin ?");
    fireEvent.click(within(confirmation).getByRole("button", { name: "Retirer" }));
    await waitFor(() => expect(appels).toContainEqual({ url: "/api/v1/my/missions/7/assignments/5", method: "DELETE", body: undefined }));
    await waitFor(() => expect(screen.queryByTestId("gerer-heroes")).toBeNull());
  });

  it("crée le projet en un clic", async () => {
    const appels = gestes({ "POST /my/missions/7/project": { body: { member_mission: MISSION, mission_team: { ...EQUIPE, mission: { ...EQUIPE.mission, project: { id: 3, name: "Tenir la grainothèque" } } }, notice: "La mission est reliée au projet." } } });
    renderPage("/member/missions/7/manage");
    fireEvent.click(await screen.findByRole("button", { name: "Créer le projet de la mission" }));
    await waitFor(() => expect(appels).toContainEqual({ url: "/api/v1/my/missions/7/project", method: "POST", body: { create: true } }));
    expect(await screen.findByTestId("gerer-projet-lie")).toHaveTextContent("Tenir la grainothèque");
  });

  it("dit ok aux heures d'un autre ; les siennes n'ont pas de bouton, une autre personne les valide", async () => {
    const appels = gestes({ "POST /my/missions/7/flags/1/clear": { body: { member_mission: MISSION, mission_team: { ...EQUIPE, hours: { ...EQUIPE.hours!, flags: [EQUIPE.hours!.flags[1]!] } }, notice: "C'est noté : ces heures seront créditées la nuit prochaine." } } });
    renderPage("/member/missions/7/manage");
    const lignes = await screen.findAllByTestId("mission-flag");
    expect(lignes).toHaveLength(2);
    expect(within(lignes[1]!).queryByRole("button")).toBeNull();
    expect(within(lignes[1]!).getByTestId("mission-flag-own")).toHaveTextContent("Ce sont tes heures");
    fireEvent.click(within(lignes[0]!).getByRole("button", { name: /Dire ok à ces heures/ }));
    await waitFor(() => expect(appels).toContainEqual({ url: "/api/v1/my/missions/7/flags/1/clear", method: "POST", body: {} }));
    await waitFor(() => expect(screen.getAllByTestId("mission-flag")).toHaveLength(1));
    await waitFor(() => expect(document.activeElement).not.toBe(document.body));
  });

  it("le refus own_flag du serveur se dit dans une alerte, la ligne reste", async () => {
    gestes({ "POST /my/missions/7/flags/1/clear": { status: 403, body: { error: { code: "own_flag", message: "Ce sont tes heures : une autre personne dit ok." } } } });
    renderPage("/member/missions/7/manage");
    const ligne = (await screen.findAllByTestId("mission-flag"))[0]!;
    fireEvent.click(within(ligne).getByRole("button", { name: /Dire ok/ }));
    expect(await screen.findByTestId("gerer-alerte")).toHaveTextContent("Ce sont tes heures");
    expect(screen.getAllByTestId("mission-flag")).toHaveLength(2);
  });

  it("un double clic sur « Créer le projet » n'envoie qu'un seul POST", async () => {
    const appels = gestes({ "POST /my/missions/7/project": { body: { member_mission: MISSION, mission_team: EQUIPE, notice: "La mission est reliée au projet." } } });
    renderPage("/member/missions/7/manage");
    const bouton = await screen.findByRole("button", { name: "Créer le projet de la mission" });
    fireEvent.click(bouton);
    fireEvent.click(bouton);
    await waitFor(() => expect(screen.getByTestId("gerer-notice")).toBeInTheDocument());
    expect(appels.filter((a) => a.method === "POST" && a.url.endsWith("/project"))).toHaveLength(1);
  });

  it("« Choisis un membre » et « Choisis un projet » sont reliés à leur champ et reçoivent le focus", async () => {
    gestes();
    renderPage("/member/missions/7/manage");
    fireEvent.click(await screen.findByRole("button", { name: "Confier la mission" }));
    const membre = screen.getByRole("combobox", { name: "Confier la mission à" });
    expect(membre).toHaveAccessibleDescription(/Choisis un membre\./);
    expect(membre).toHaveFocus();
    fireEvent.click(screen.getByRole("button", { name: "Relier" }));
    const projet = screen.getByRole("combobox", { name: "Ou relier un projet existant" });
    expect(projet).toHaveAccessibleDescription("Choisis un projet.");
    expect(projet).toHaveFocus();
  });

  it("un refus du serveur sur le temps prévu se rattache au champ : aria-invalid, description, focus, aide gardée", async () => {
    const equipe = { ...EQUIPE, hours: { ...EQUIPE.hours!, only_enlarge: true } };
    stub((url, method) => {
      if (url === "/api/v1/my/missions/7/team") return { body: { mission_team: equipe } };
      if (method === "PATCH") return { status: 422, body: { error: { code: "only_enlarge", message: "Tu peux seulement agrandir le temps prévu." } } };
      return undefined;
    });
    renderPage("/member/missions/7/manage");
    const champ = await screen.findByRole("textbox", { name: "Temps prévu par mois (h)" });
    fireEvent.change(champ, { target: { value: "2" } });
    fireEvent.click(screen.getByRole("button", { name: "Mettre à jour" }));
    await waitFor(() => expect(champ).toHaveAttribute("aria-invalid", "true"));
    expect(champ).toHaveAccessibleDescription(/Tu peux seulement agrandir le temps prévu\./);
    expect(champ).toHaveAccessibleDescription(/Un référent peut agrandir/);
    expect(champ).toHaveFocus();
    expect(screen.queryByTestId("gerer-alerte")).toBeNull();
  });

  it("le projet lié est un lien vers le projet ; #heures place le focus sur le bloc des heures", async () => {
    stub((url) => (url === "/api/v1/my/missions/7/team" ? { body: { mission_team: { ...EQUIPE, mission: { ...EQUIPE.mission, project: { id: 3, name: "Grainothèque" } } } } } : undefined));
    renderPage("/member/missions/7/manage#heures");
    const lien = await screen.findByRole("link", { name: "Grainothèque" });
    expect(lien).toHaveAttribute("href", "/projects/3");
    await waitFor(() => expect(screen.getByRole("heading", { name: "Les heures" })).toHaveFocus());
  });

  it("règle le temps prévu : la virgule devient un point ; un champ vide est refusé sur place", async () => {
    const appels = gestes({ "PATCH /my/missions/7/envelope": { body: { member_mission: MISSION, mission_team: EQUIPE, notice: "Le temps prévu est à jour." } } });
    renderPage("/member/missions/7/manage");
    const champ = await screen.findByRole("textbox", { name: "Temps prévu par mois (h)" });
    fireEvent.change(champ, { target: { value: "" } });
    fireEvent.click(screen.getByRole("button", { name: "Mettre à jour" }));
    expect(champ).toHaveAttribute("aria-invalid", "true");
    expect(document.activeElement).toBe(champ);
    fireEvent.change(champ, { target: { value: "10,5" } });
    fireEvent.click(screen.getByRole("button", { name: "Mettre à jour" }));
    await waitFor(() => expect(appels).toContainEqual({ url: "/api/v1/my/missions/7/envelope", method: "PATCH", body: { hours_envelope: "10.5" } }));
  });

  it("un référent sans droit d'admin ne voit que les heures", async () => {
    stub((url) => (url === "/api/v1/my/missions/7/team" ? { body: { mission_team: { ...EQUIPE, admin: false, candidates: undefined, projects: undefined, hours: { ...EQUIPE.hours!, only_enlarge: true } } } } : undefined));
    renderPage("/member/missions/7/manage");
    expect(await screen.findByTestId("gerer-heures")).toBeInTheDocument();
    expect(screen.queryByTestId("gerer-equipe")).toBeNull();
    expect(screen.getByText(/Un référent peut agrandir le temps prévu/)).toBeInTheDocument();
  });

  it("une mission qu'on ne gère pas est introuvable", async () => {
    stub((url) => (url === "/api/v1/my/missions/7/team" ? { status: 404, body: { error: { code: "not_found" } } } : undefined));
    renderPage("/member/missions/7/manage");
    await waitFor(() => expect(screen.getByRole("heading", { level: 1 })).not.toHaveTextContent("Gérer la mission"));
    expect(screen.queryByTestId("mission-gerer-page")).toBeNull();
  });
});

describe("Mon engagement", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  const ENGAGEMENT: Engagement = {
    mission: { id: 7, title: "Tenir la grainothèque" },
    title: "Mon engagement",
    intro: "Avant de commencer « Tenir la grainothèque », prends deux minutes.",
    note_title: "Note d'organisation",
    note: [{ title: "Qui t'accueille", text: "Semisto est une ASBL." }],
    tick: "J'ai lu la note d'organisation et je m'engage.",
    state: "pending",
    accepted: null,
  };

  it("la case est requise ; accepter envoie l'engagement et dit la phrase de la v1", async () => {
    const appels = stub((url, method) => {
      if (url === "/api/v1/my/missions/7/engagement" && method === "GET") return { body: { engagement: ENGAGEMENT } };
      if (url === "/api/v1/my/missions/7/engagement" && method === "POST") return { body: { member_mission: MISSION, mission_team: EQUIPE, notice: "Bienvenue parmi les Heroes." } };
      return undefined;
    });
    renderPage("/member/missions/7/engagement");
    await attendreFocus("heading", { level: 1, name: "Mon engagement" });
    expect(await screen.findByTestId("mission-note")).toHaveTextContent("Semisto est une ASBL.");
    fireEvent.click(screen.getByRole("button", { name: "J'accepte et je deviens Hero" }));
    expect(await screen.findByRole("alert")).toHaveTextContent("Coche la case");
    expect(document.activeElement).toBe(screen.getByRole("checkbox"));
    expect(appels.some((a) => a.method === "POST")).toBe(false);

    fireEvent.click(screen.getByRole("checkbox"));
    fireEvent.click(screen.getByRole("button", { name: "J'accepte et je deviens Hero" }));
    await waitFor(() => expect(appels).toContainEqual({ url: "/api/v1/my/missions/7/engagement", method: "POST", body: { engagement: true } }));
    expect(await screen.findByTestId("mission-engagement-done")).toHaveTextContent("Bienvenue parmi les Heroes.");
  });

  it("après « J'accepte », la relecture passe à « active » : la phrase et « Voir ma mission » restent, le focus aussi", async () => {
    let accepte = false;
    stub((url, method) => {
      if (url !== "/api/v1/my/missions/7/engagement") return undefined;
      if (method === "POST") {
        accepte = true;
        return { body: { member_mission: MISSION, mission_team: EQUIPE, notice: "Bienvenue parmi les Heroes." } };
      }
      return { body: { engagement: accepte ? { ...ENGAGEMENT, state: "active", accepted: "Engagement accepté le 9 décembre 2026." } : ENGAGEMENT } };
    });
    renderPage("/member/missions/7/engagement");
    fireEvent.click(await screen.findByRole("checkbox"));
    fireEvent.click(screen.getByRole("button", { name: "J'accepte et je deviens Hero" }));
    expect(await screen.findByTestId("mission-engagement-done")).toHaveTextContent("Bienvenue parmi les Heroes.");
    await waitFor(() => expect(screen.getByRole("link", { name: "Voir ma mission" })).toHaveFocus());
    // Laisser la relecture (état « active ») arriver : rien ne bouge.
    await new Promise((r) => setTimeout(r, 50));
    expect(screen.getByTestId("mission-engagement-done")).toHaveTextContent("Bienvenue parmi les Heroes.");
    expect(screen.getByRole("link", { name: "Voir ma mission" })).toHaveFocus();
    expect(document.activeElement).not.toBe(document.body);
  });

  it("l'alerte de la case est reliée à la case par aria-describedby", async () => {
    stub((url) => (url === "/api/v1/my/missions/7/engagement" ? { body: { engagement: ENGAGEMENT } } : undefined));
    renderPage("/member/missions/7/engagement");
    fireEvent.click(await screen.findByRole("button", { name: "J'accepte et je deviens Hero" }));
    await screen.findByRole("alert");
    expect(screen.getByRole("checkbox")).toHaveAccessibleDescription(/Coche la case/);
  });

  it("une fois accepté, la note se relit sans formulaire", async () => {
    stub((url) => (url === "/api/v1/my/missions/7/engagement" ? { body: { engagement: { ...ENGAGEMENT, state: "active", accepted: "Engagement accepté le 5 novembre 2026." } } } : undefined));
    renderPage("/member/missions/7/engagement");
    expect(await screen.findByTestId("mission-engagement-done")).toHaveTextContent("Engagement accepté");
    expect(screen.queryByRole("checkbox")).toBeNull();
  });
});

describe("Trancher une idée", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  const IDEE = {
    ...MISSION,
    status: { key: "proposed", label: "Proposée" },
    proposal: { by: "Proposée par Noé Dubois", vote: { count: 2, label: "2 soutiens", voted: false, can_vote: true }, decision_note: null, can_decide: true },
  } as unknown as Mission;

  it("valide l'idée avec un mot : la décision part, l'annonce la dit, le focus rejoint le titre", async () => {
    let courante = IDEE;
    const appels = stub((url, method) => {
      if (url === "/api/v1/my/missions/7" && method === "GET") return { body: { member_mission: courante } };
      if (url === "/api/v1/my/missions/7/accept") {
        courante = { ...MISSION, status: { key: "open", label: "À pourvoir" } };
        return { body: { member_mission: courante, notice: "L'idée devient une mission. Complète-la : temps prévu, référent, photos." } };
      }
      return undefined;
    });
    renderPage("/member/missions/7");
    fireEvent.change(await screen.findByRole("textbox", { name: "Un mot pour la personne (facultatif)" }), { target: { value: "Super idée" } });
    fireEvent.click(screen.getByRole("button", { name: "Valider : elle devient à pourvoir" }));
    await waitFor(() => expect(appels).toContainEqual({ url: "/api/v1/my/missions/7/accept", method: "POST", body: { note: "Super idée" } }));
    await waitFor(() => expect(screen.queryByTestId("mission-proposal-decide")).toBeNull());
    await attendreFocus("heading", { level: 1, name: "Tenir la grainothèque" });
  });

  it("classe l'idée ; un refus du serveur se dit dans une alerte", async () => {
    const appels = stub((url, method) => {
      if (url === "/api/v1/my/missions/7" && method === "GET") return { body: { member_mission: IDEE } };
      if (url === "/api/v1/my/missions/7/decline") return { status: 403, body: { error: { code: "screen_only", message: "Ce geste se fait depuis l'écran." } } };
      return undefined;
    });
    renderPage("/member/missions/7");
    fireEvent.click(await screen.findByRole("button", { name: "Classer l'idée" }));
    await waitFor(() => expect(appels).toContainEqual({ url: "/api/v1/my/missions/7/decline", method: "POST", body: { note: "" } }));
    expect(await screen.findByRole("alert")).toHaveTextContent("Ce geste se fait depuis l'écran.");
  });
});
