import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { Trainer, AgreementPage, TrainerPage, BreakdownPage } from "../../api/academyExperienceSettings";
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

const o = (key: string, label: string, url: string) => ({ cle: key, libelle: label, url });

const PANES = {
  onglets: [o("activities", "Activités", "/app/academy")],
  sous_onglets: [o("experience", "Experience", "/app/academy/experience")],
  volets: [
    o("dates", "Dates", "/app/academy/experience"),
    o("trainers", "Formateur·rices", "/app/academy/experience/trainers"),
    o("agreement", "Convention", "/app/academy/experience/convention"),
    o("shares", "Répartition", "/app/academy/experience/share-rules"),
    o("conversations", "Messages", "/app/academy/experience/messages"),
  ],
};

const trainer = (id: number, name: string, x: Partial<Trainer> = {}): Trainer => ({
  id, nom: name, email: `${name.split(" ")[0]!.toLowerCase()}@exemple.org`, adhesion: { cle: "none", libelle: "Pas encore membre" },
  propositions: 0, propositions_libelle: null, invitation_envoyee_le: null, lien: `https://exemple.org/experience/jeton-${id}`, ...x,
});

type State = {
  formateurs: TrainerPage;
  convention: AgreementPage;
  repartition: BreakdownPage;
  reponses?: Record<string, [unknown, number]>;
  // Ce que devient la page après une écriture réussie.
  apres?: (url: string, state: State) => void;
};

type Call = { url: string; method: string; body?: unknown };

function stub(state: State, { grants = ["academio"] }: { grants?: string[] } = {}) {
  const calls: Call[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      const method = init?.method ?? "GET";
      const body = init?.body ? JSON.parse(String(init.body)) : undefined;
      calls.push({ url, method, body });
      const ok = (body: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(body), { status: s }));
      if (url.endsWith("/me")) return ok(me(grants));
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      const planned = state.reponses?.[`${method} ${url}`];
      if (planned) {
        if (planned[1] < 300) state.apres?.(url, state);
        return ok(planned[0], planned[1]);
      }
      if (url === "/api/v1/my/academy/experience/trainers") return ok({ academy_experience_formateurs: state.formateurs });
      if (url === "/api/v1/my/academy/experience/convention") return ok({ academy_experience_convention: state.convention });
      if (url === "/api/v1/my/academy/experience/share-rules") return ok({ academy_experience_repartition: state.repartition });
      return ok({});
    }),
  );
  return calls;
}

function baseState(x: Partial<State> = {}): State {
  return {
    formateurs: {
      ...PANES,
      formateurs: [
        trainer(5, "Alix EXEMPLE", { email: null }),
        trainer(6, "Zoé EXEMPLE", {
          adhesion: { cle: "member", libelle: "Membre de l'ASBL" }, propositions: 2, propositions_libelle: "2 propositions",
          invitation_envoyee_le: "2026-10-01",
        }),
      ],
      candidats: [{ id: 40, nom: "Basile EXEMPLE" }, { id: 41, nom: "Chloé EXEMPLE" }],
      lien_public: "https://exemple.org/semisto-experience/hub",
    },
    convention: {
      ...PANES,
      en_vigueur: { version: 2, depuis: "2026-10-09", corps_html: "<p>Article 2</p>" },
      versions: [{ version: 2, date: "2026-10-09", par: null }, { version: 1, date: "2026-10-07", par: "Léa Martin" }],
    },
    repartition: {
      ...PANES,
      en_vigueur: { libelle: "70 / 20 / 10", depuis: "2026-01-01", pot: "Jardin pédagogique" },
      modele: { depuis: "2026-10-07", formateur: 70, pole: 20, projet: 10, pot_id: 8 },
      projets: [{ id: 8, nom: "Jardin pédagogique" }, { id: 9, nom: "Verger partagé" }],
      sans_pot: "sans projet",
      historique: [{ id: 3, libelle: "70 / 20 / 10", depuis: "2026-01-01", pot: "Jardin pédagogique" }],
    },
    ...x,
  };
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

const announcement = () => screen.getAllByRole("status").find((n) => n.className.includes("empty:sr-only"))!;

describe("Academy, Semisto Experience : formateur·rices", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("la liste : volet courant, adhésion, propositions, email ou pas, date d'envoi, lien personnel", async () => {
    stub(baseState());
    renderPage("/academy/experience/trainers");
    expect(await screen.findByRole("heading", { level: 1, name: "Formateur·rices Semisto Experience" })).toBeInTheDocument();
    const panes = await screen.findByRole("navigation", { name: "Semisto Experience" });
    expect(within(panes).getByRole("link", { name: "Formateur·rices" })).toHaveAttribute("aria-current", "page");
    expect(within(panes).getByRole("link", { name: "Dates" })).toHaveAttribute("href", "/academy/experience");
    expect(within(panes).getByRole("link", { name: "Messages" })).toHaveAttribute("href", "/academy/experience/messages");
    const list = screen.getByRole("list", { name: "Formateur·rices invité·es" });
    const rows = within(list).getAllByRole("listitem");
    expect(rows.map((l) => within(l).getByRole("heading").textContent)).toEqual(["Alix EXEMPLE", "Zoé EXEMPLE"]);
    expect(rows[0]).toHaveTextContent("Pas d'email : copie le lien et transmets-le.");
    expect(within(rows[0]!).queryByRole("button", { name: /Envoyer par email/ })).toBeNull();
    expect(rows[1]).toHaveTextContent("Membre de l'ASBL");
    expect(rows[1]).toHaveTextContent("2 propositions");
    expect(rows[1]).toHaveTextContent("zoé@exemple.org · lien envoyé le 1 octobre 2026");
    expect(within(rows[1]!).getByRole("textbox", { name: "Lien personnel de Zoé EXEMPLE" })).toHaveValue("https://exemple.org/experience/jeton-6");
  });

  it("copier le lien l'annonce", async () => {
    stub(baseState());
    const write = vi.fn().mockResolvedValue(undefined);
    Object.defineProperty(navigator, "clipboard", { value: { writeText: write }, configurable: true });
    renderPage("/academy/experience/trainers");
    fireEvent.click(await screen.findByRole("button", { name: "Copier le lien de Zoé EXEMPLE" }));
    await waitFor(() => expect(write).toHaveBeenCalledWith("https://exemple.org/experience/jeton-6"));
    expect(await screen.findByText("Lien de Zoé EXEMPLE copié.")).toHaveAttribute("role", "status");
    // Le nom accessible suit le libellé visible (« Lien copié »), sans aria-label.
    const row = screen.getByRole("heading", { name: "Zoé EXEMPLE" }).closest("li")!;
    expect(within(row).getByRole("button", { name: "Lien copié" })).not.toHaveAttribute("aria-label");
  });

  it("inviter depuis l'annuaire : le panneau prend le focus, le choix ne part qu'au bouton, puis annonce et focus sur la ligne", async () => {
    const state = baseState({
      reponses: { "POST /api/v1/academio/experience_trainers": [{ experience_trainer: { id: 7, name: "Chloé EXEMPLE", email: "chloe@exemple.org" } }, 201] },
      apres: (_url, e) => {
        e.formateurs = { ...e.formateurs, formateurs: [...e.formateurs.formateurs, trainer(7, "Chloé EXEMPLE")], candidats: [{ id: 40, nom: "Basile EXEMPLE" }] };
      },
    });
    const calls = stub(state);
    renderPage("/academy/experience/trainers");
    const open = await screen.findByRole("button", { name: "Inviter un·e formateur·rice" });
    fireEvent.click(open);
    expect(open).toHaveAttribute("aria-expanded", "true");
    await waitFocus("heading", { level: 2, name: "Inviter un·e formateur·rice" });
    fireEvent.change(screen.getByRole("combobox", { name: "Contact" }), { target: { value: "41" } });
    expect(calls.some((a) => a.method === "POST")).toBe(false);
    const directory = screen.getByRole("form", { name: "Depuis l'annuaire Academy" });
    fireEvent.click(within(directory).getByRole("button", { name: "Inviter" }));
    await waitFor(() => expect(calls.find((a) => a.method === "POST")?.body).toEqual({ contact_id: 41 }));
    expect(await screen.findByText("Chloé EXEMPLE est invité·e. Copie son lien ou envoie-le par email.")).toBe(announcement());
    await waitFocus("heading", { name: "Chloé EXEMPLE" });
    expect(screen.queryByRole("heading", { level: 2, name: "Inviter un·e formateur·rice" })).toBeNull();
  });

  it("une personne nouvelle : un champ requis vide reçoit le focus, un refus s'affiche dans son formulaire, Annuler rend le focus", async () => {
    const state = baseState({
      reponses: { "POST /api/v1/academio/experience_trainers": [{ error: { code: "invalid", messages: ["Email n'est pas valide"] } }, 422] },
    });
    const calls = stub(state);
    renderPage("/academy/experience/trainers");
    const open = await screen.findByRole("button", { name: "Inviter un·e formateur·rice" });
    fireEvent.click(open);
    const fresh = await screen.findByRole("form", { name: "Une personne nouvelle" });
    fireEvent.click(within(fresh).getByRole("button", { name: "Inviter" }));
    expect(within(fresh).getByLabelText("Prénom")).toHaveFocus();
    expect(within(fresh).getByText("Prénom : à remplir.")).toBeInTheDocument();
    fireEvent.change(within(fresh).getByLabelText("Prénom"), { target: { value: "Inès" } });
    fireEvent.click(within(fresh).getByRole("button", { name: "Inviter" }));
    expect(within(fresh).getByLabelText("Email")).toHaveFocus();
    fireEvent.change(within(fresh).getByLabelText("Email"), { target: { value: "ines@" } });
    fireEvent.click(within(fresh).getByRole("button", { name: "Inviter" }));
    await waitFor(() => expect(calls.find((a) => a.method === "POST")?.body).toEqual({ first_name: "Inès", last_name: "", email: "ines@" }));
    expect(await within(fresh).findByRole("alert")).toHaveTextContent("Pas invité·e : Email n'est pas valide");
    fireEvent.click(screen.getByRole("button", { name: "Annuler" }));
    await waitFor(() => expect(open).toHaveFocus());
  });

  it("envoyer le lien par email l'annonce ; un refus s'affiche sur la ligne", async () => {
    const calls = stub(baseState({ reponses: { "POST /api/v1/academio/experience_trainers/6/send_invitation": [{ experience_trainer: { id: 6 } }, 200] } }));
    renderPage("/academy/experience/trainers");
    fireEvent.click(await screen.findByRole("button", { name: "Envoyer par email à Zoé EXEMPLE" }));
    expect(await screen.findByText("Lien envoyé à zoé@exemple.org.")).toBe(announcement());
    expect(calls.filter((a) => a.method === "POST")).toHaveLength(1);
    cleanup();
    vi.unstubAllGlobals();
    stub(baseState({ reponses: { "POST /api/v1/academio/experience_trainers/6/send_invitation": [{ error: { code: "trainer_without_email" } }, 422] } }));
    renderPage("/academy/experience/trainers");
    fireEvent.click(await screen.findByRole("button", { name: "Envoyer par email à Zoé EXEMPLE" }));
    const row = screen.getByRole("heading", { name: "Zoé EXEMPLE" }).closest("li")!;
    expect(await within(row).findByRole("alert")).toHaveTextContent("Pas envoyé : pas d'email. Copie le lien et transmets-le.");
  });

  it("un nouveau lien se confirme : Annuler rend le focus, confirmer annonce et pose le focus sur le lien", async () => {
    const state = baseState({
      reponses: { "POST /api/v1/academio/experience_trainers/6/regenerate_link": [{ experience_trainer: { id: 6 } }, 200] },
      apres: (_url, e) => {
        e.formateurs = { ...e.formateurs, formateurs: e.formateurs.formateurs.map((f) => (f.id === 6 ? { ...f, lien: "https://exemple.org/experience/neuf" } : f)) };
      },
    });
    const calls = stub(state);
    renderPage("/academy/experience/trainers");
    const trigger = await screen.findByRole("button", { name: "Nouveau lien pour Zoé EXEMPLE" });
    fireEvent.click(trigger);
    const question = await screen.findByText("L'ancien lien de Zoé EXEMPLE cessera de fonctionner. Continuer ?");
    await waitFor(() => expect(question).toHaveFocus());
    fireEvent.click(screen.getByRole("button", { name: "Annuler" }));
    await waitFocus("button", { name: "Nouveau lien pour Zoé EXEMPLE" });
    expect(calls.some((a) => a.method === "POST")).toBe(false);
    fireEvent.click(screen.getByRole("button", { name: "Nouveau lien pour Zoé EXEMPLE" }));
    fireEvent.click(await screen.findByRole("button", { name: "Donner un nouveau lien" }));
    expect(await screen.findByText("Nouveau lien pour Zoé EXEMPLE : l'ancien ne fonctionne plus.")).toBe(announcement());
    const field = screen.getByRole("textbox", { name: "Lien personnel de Zoé EXEMPLE" });
    await waitFor(() => expect(field).toHaveValue("https://exemple.org/experience/neuf"));
    await waitFor(() => expect(field).toHaveFocus());
  });

  it("montre le lien public à diffuser", async () => {
    stub(baseState());
    renderPage("/academy/experience/trainers");
    const block = await screen.findByRole("region", { name: "Lien à diffuser" });
    expect(within(block).getByLabelText("Lien de la page publique")).toHaveValue("https://exemple.org/semisto-experience/hub");
    expect(within(block).getByRole("link", { name: "Voir la page" })).toHaveAttribute("href", "https://exemple.org/semisto-experience/hub");
  });

  it("sans formateur·rice : l'état vide ouvre le panneau", async () => {
    stub(baseState({ formateurs: { ...PANES, formateurs: [], candidats: [], lien_public: "https://exemple.org/semisto-experience/hub" } }));
    renderPage("/academy/experience/trainers");
    const empty = await screen.findByRole("region", { name: "Aucun·e formateur·rice invité·e" });
    fireEvent.click(within(empty).getByRole("button", { name: "Inviter un·e formateur·rice" }));
    expect(await screen.findByRole("form", { name: "Une personne nouvelle" })).toBeInTheDocument();
    expect(screen.queryByRole("form", { name: "Depuis l'annuaire Academy" })).toBeNull();
  });

  it("sans la lentille academio : accès réservé, rien n'est lu", async () => {
    const calls = stub(baseState(), { grants: [] });
    renderPage("/academy/experience/trainers");
    expect(await screen.findByRole("heading", { name: "Accès réservé" })).toBeInTheDocument();
    expect(calls.some((a) => a.url.includes("/my/academy/experience"))).toBe(false);
  });
});

describe("Academy, Semisto Experience : convention", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("la version en vigueur, le texte dans l'éditeur, les versions", async () => {
    stub(baseState());
    renderPage("/academy/experience/convention");
    expect(await screen.findByText("Version 2 en vigueur depuis le 9 octobre 2026")).toBeInTheDocument();
    expect(screen.getByRole("textbox", { name: "Convention" })).toHaveTextContent("Article 2");
    const versions = screen.getByRole("complementary", { name: "Versions" });
    expect(within(versions).getAllByRole("listitem").map((l) => l.textContent)).toEqual(["v2 · 9 octobre 2026", "v1 · 7 octobre 2026 · Léa Martin"]);
    expect(within(screen.getByRole("navigation", { name: "Semisto Experience" })).getByRole("link", { name: "Convention" })).toHaveAttribute("aria-current", "page");
  });

  it("publier se confirme, annonce la version et pose le focus sur la version en vigueur", async () => {
    const state = baseState({
      reponses: { "POST /api/v1/academio/experience_agreements": [{ experience_agreement: { version: 3 } }, 201] },
      apres: (_url, e) => {
        e.convention = { ...e.convention, en_vigueur: { version: 3, depuis: "2026-10-10", corps_html: "<p>Article 3</p>" } };
      },
    });
    const calls = stub(state);
    renderPage("/academy/experience/convention");
    const zone = await screen.findByRole("textbox", { name: "Convention" });
    zone.innerHTML = "<p>Article 3</p>";
    fireEvent.input(zone);
    fireEvent.click(screen.getByRole("button", { name: "Publier une nouvelle version" }));
    const question = await screen.findByText("Les prochaines propositions accepteront cette nouvelle version. Publier ?");
    await waitFor(() => expect(question).toHaveFocus());
    expect(calls.some((a) => a.method === "POST")).toBe(false);
    fireEvent.click(screen.getByRole("button", { name: "Publier" }));
    await waitFor(() => expect(calls.find((a) => a.method === "POST")?.body).toEqual({ body: "<p>Article 3</p>" }));
    expect(await screen.findByText("Convention v3 publiée.")).toBe(announcement());
    const row = await screen.findByText("Version 3 en vigueur depuis le 10 octobre 2026");
    await waitFor(() => expect(row).toHaveFocus());
  });

  it("une convention vide ne se publie pas : le message, et le focus dans l'éditeur", async () => {
    const calls = stub(baseState({ convention: { ...PANES, en_vigueur: null, versions: [] } }));
    renderPage("/academy/experience/convention");
    expect(await screen.findByText("Aucune convention publiée : les formateur·rices ne peuvent pas encore proposer.")).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Publier une nouvelle version" }));
    expect(screen.getByRole("alert")).toHaveTextContent("La convention est vide : écris son texte avant de la publier.");
    expect(screen.getByRole("textbox", { name: "Convention" })).toHaveFocus();
    expect(calls.some((a) => a.method === "POST")).toBe(false);
  });
});

describe("Academy, Semisto Experience : répartition", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("en vigueur, le formulaire comme en v1, l'historique", async () => {
    stub(baseState());
    renderPage("/academy/experience/share-rules");
    expect(await screen.findByText("En vigueur : 70 / 20 / 10 depuis le 1 janvier 2026 (pot du projet : Jardin pédagogique).")).toBeInTheDocument();
    expect(screen.getByLabelText("À partir du")).toHaveValue("2026-10-07");
    expect(screen.getByLabelText("Formateur·rice (%)")).toHaveValue(70);
    expect(screen.getByLabelText("Pot Academy (%)")).toHaveValue(20);
    expect(screen.getByLabelText("Pot du projet (%)")).toHaveValue(10);
    const pot = screen.getByRole("combobox", { name: "Projet qui reçoit sa part" });
    expect(pot).toHaveValue("Jardin pédagogique");
    fireEvent.click(pot);
    expect(screen.getAllByRole("option").map((x) => x.textContent)).toEqual(["sans projet", "Jardin pédagogique", "Verger partagé"]);
    const history = screen.getByRole("complementary", { name: "Répartitions" });
    expect(within(history).getByRole("listitem")).toHaveTextContent("70 / 20 / 10 · dès le 1 janvier 2026 · Jardin pédagogique");
  });

  it("un champ vide reçoit le focus ; le refus du serveur s'affiche dans la confirmation", async () => {
    const calls = stub(
      baseState({
        reponses: { "POST /api/v1/academio/experience_share_rules": [{ error: { code: "invalid", messages: ["Le total des parts doit faire 100 %"] } }, 422] },
      }),
    );
    renderPage("/academy/experience/share-rules");
    const trainer = await screen.findByLabelText("Formateur·rice (%)");
    fireEvent.change(trainer, { target: { value: "" } });
    fireEvent.click(screen.getByRole("button", { name: "Publier la répartition" }));
    expect(trainer).toHaveFocus();
    expect(screen.getByText("Formateur·rice (%) : à remplir.")).toBeInTheDocument();
    fireEvent.change(trainer, { target: { value: "60" } });
    fireEvent.click(screen.getByRole("button", { name: "Publier la répartition" }));
    const question = await screen.findByText("Les sessions à partir du 7 octobre 2026 suivront la répartition 60 / 20 / 10. Publier ?");
    await waitFor(() => expect(question).toHaveFocus());
    fireEvent.click(screen.getByRole("button", { name: "Publier" }));
    await waitFor(() =>
      expect(calls.find((a) => a.method === "POST")?.body).toEqual({
        effective_from: "2026-10-07", trainer_percent: 60, pole_percent: 20, project_percent: 10, pot_project_id: 8,
      }),
    );
    expect(await screen.findByRole("alert")).toHaveTextContent("Pas publiée : Le total des parts doit faire 100 %");
    fireEvent.click(screen.getByRole("button", { name: "Annuler" }));
    await waitFocus("button", { name: "Publier la répartition" });
  });

  it("publier sans pot : annonce la répartition et pose le focus sur l'historique", async () => {
    const state = baseState({
      reponses: {
        "POST /api/v1/academio/experience_share_rules": [{ experience_share_rule: { trainer_percent: 50, pole_percent: 30, project_percent: 20 } }, 201],
      },
      apres: (_url, e) => {
        e.repartition = { ...e.repartition, historique: [{ id: 4, libelle: "50 / 30 / 20", depuis: "2027-01-01", pot: null }, ...e.repartition.historique] };
      },
    });
    const calls = stub(state);
    renderPage("/academy/experience/share-rules");
    fireEvent.change(await screen.findByLabelText("À partir du"), { target: { value: "2027-01-01" } });
    fireEvent.change(screen.getByLabelText("Formateur·rice (%)"), { target: { value: "50" } });
    fireEvent.change(screen.getByLabelText("Pot Academy (%)"), { target: { value: "30" } });
    fireEvent.change(screen.getByLabelText("Pot du projet (%)"), { target: { value: "20" } });
    const pot = screen.getByRole("combobox", { name: "Projet qui reçoit sa part" });
    fireEvent.click(pot);
    fireEvent.click(screen.getByRole("option", { name: "sans projet" }));
    expect(calls.some((a) => a.method === "POST")).toBe(false);
    fireEvent.click(screen.getByRole("button", { name: "Publier la répartition" }));
    fireEvent.click(await screen.findByRole("button", { name: "Publier" }));
    await waitFor(() => expect(calls.find((a) => a.method === "POST")?.body).toMatchObject({ effective_from: "2027-01-01", pot_project_id: null }));
    expect(await screen.findByText("Répartition 50 / 30 / 20 publiée.")).toBe(announcement());
    await waitFocus("heading", { name: "Répartitions" });
    expect(await screen.findByText("50 / 30 / 20")).toBeInTheDocument();
  });
});
