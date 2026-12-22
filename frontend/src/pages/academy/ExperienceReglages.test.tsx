import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { Formateur, PageConvention, PageFormateurs, PageRepartition } from "../../api/academyExperienceReglages";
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

const o = (cle: string, libelle: string, url: string) => ({ cle, libelle, url });

const VOLETS = {
  onglets: [o("activities", "Activités", "/app/academy")],
  sous_onglets: [o("experience", "Experience", "/app/academy/experience")],
  volets: [
    o("dates", "Dates", "/app/academy/experience"),
    o("trainers", "Formateur·rices", "/app/academy/experience/formateurs"),
    o("agreement", "Convention", "/app/academy/experience/convention"),
    o("shares", "Répartition", "/app/academy/experience/repartition"),
    o("conversations", "Messages", "/app/academy/experience/messages"),
  ],
};

const formateur = (id: number, nom: string, x: Partial<Formateur> = {}): Formateur => ({
  id, nom, email: `${nom.split(" ")[0]!.toLowerCase()}@exemple.org`, adhesion: { cle: "none", libelle: "Pas encore membre" },
  propositions: 0, propositions_libelle: null, invitation_envoyee_le: null, lien: `https://exemple.org/experience/jeton-${id}`, ...x,
});

type Etat = {
  formateurs: PageFormateurs;
  convention: PageConvention;
  repartition: PageRepartition;
  reponses?: Record<string, [unknown, number]>;
  // Ce que devient la page après une écriture réussie.
  apres?: (url: string, etat: Etat) => void;
};

type Appel = { url: string; method: string; body?: unknown };

function stub(etat: Etat, { grants = ["academio"] }: { grants?: string[] } = {}) {
  const appels: Appel[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      const method = init?.method ?? "GET";
      const body = init?.body ? JSON.parse(String(init.body)) : undefined;
      appels.push({ url, method, body });
      const ok = (corps: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(corps), { status: s }));
      if (url.endsWith("/me")) return ok(me(grants));
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      const prevue = etat.reponses?.[`${method} ${url}`];
      if (prevue) {
        if (prevue[1] < 300) etat.apres?.(url, etat);
        return ok(prevue[0], prevue[1]);
      }
      if (url === "/api/v1/my/academy/experience/formateurs") return ok({ academy_experience_formateurs: etat.formateurs });
      if (url === "/api/v1/my/academy/experience/convention") return ok({ academy_experience_convention: etat.convention });
      if (url === "/api/v1/my/academy/experience/repartition") return ok({ academy_experience_repartition: etat.repartition });
      return ok({});
    }),
  );
  return appels;
}

function etatDeBase(x: Partial<Etat> = {}): Etat {
  return {
    formateurs: {
      ...VOLETS,
      formateurs: [
        formateur(5, "Alix EXEMPLE", { email: null }),
        formateur(6, "Zoé EXEMPLE", {
          adhesion: { cle: "member", libelle: "Membre de l'ASBL" }, propositions: 2, propositions_libelle: "2 propositions",
          invitation_envoyee_le: "2026-10-01",
        }),
      ],
      candidats: [{ id: 40, nom: "Basile EXEMPLE" }, { id: 41, nom: "Chloé EXEMPLE" }],
      lien_public: "https://exemple.org/semisto-experience/hub",
    },
    convention: {
      ...VOLETS,
      en_vigueur: { version: 2, depuis: "2026-10-09", corps_html: "<p>Article 2</p>" },
      versions: [{ version: 2, date: "2026-10-09", par: null }, { version: 1, date: "2026-10-07", par: "Léa Martin" }],
    },
    repartition: {
      ...VOLETS,
      en_vigueur: { libelle: "70 / 20 / 10", depuis: "2026-01-01", pot: "Jardin pédagogique" },
      modele: { depuis: "2026-10-07", formateur: 70, pole: 20, projet: 10, pot_id: 8 },
      projets: [{ id: 8, nom: "Jardin pédagogique" }, { id: 9, nom: "Verger partagé" }],
      sans_pot: "sans projet",
      historique: [{ id: 3, libelle: "70 / 20 / 10", depuis: "2026-01-01", pot: "Jardin pédagogique" }],
    },
    ...x,
  };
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

const annonce = () => screen.getAllByRole("status").find((n) => n.className.includes("empty:sr-only"))!;

describe("Academy, Semisto Experience : formateur·rices", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("la liste : volet courant, adhésion, propositions, email ou pas, date d'envoi, lien personnel", async () => {
    stub(etatDeBase());
    renderPage("/academy/experience/formateurs");
    expect(await screen.findByRole("heading", { level: 1, name: "Formateur·rices Semisto Experience" })).toBeInTheDocument();
    const volets = await screen.findByRole("navigation", { name: "Semisto Experience" });
    expect(within(volets).getByRole("link", { name: "Formateur·rices" })).toHaveAttribute("aria-current", "page");
    expect(within(volets).getByRole("link", { name: "Dates" })).toHaveAttribute("href", "/academy/experience");
    expect(within(volets).getByRole("link", { name: "Messages" })).toHaveAttribute("href", "/academy/experience/messages");
    const liste = screen.getByRole("list", { name: "Formateur·rices invité·es" });
    const lignes = within(liste).getAllByRole("listitem");
    expect(lignes.map((l) => within(l).getByRole("heading").textContent)).toEqual(["Alix EXEMPLE", "Zoé EXEMPLE"]);
    expect(lignes[0]).toHaveTextContent("Pas d'email : copie le lien et transmets-le.");
    expect(within(lignes[0]!).queryByRole("button", { name: /Envoyer par email/ })).toBeNull();
    expect(lignes[1]).toHaveTextContent("Membre de l'ASBL");
    expect(lignes[1]).toHaveTextContent("2 propositions");
    expect(lignes[1]).toHaveTextContent("zoé@exemple.org · lien envoyé le 1 octobre 2026");
    expect(within(lignes[1]!).getByRole("textbox", { name: "Lien personnel de Zoé EXEMPLE" })).toHaveValue("https://exemple.org/experience/jeton-6");
  });

  it("copier le lien l'annonce", async () => {
    stub(etatDeBase());
    const ecrire = vi.fn().mockResolvedValue(undefined);
    Object.defineProperty(navigator, "clipboard", { value: { writeText: ecrire }, configurable: true });
    renderPage("/academy/experience/formateurs");
    fireEvent.click(await screen.findByRole("button", { name: "Copier le lien de Zoé EXEMPLE" }));
    await waitFor(() => expect(ecrire).toHaveBeenCalledWith("https://exemple.org/experience/jeton-6"));
    expect(await screen.findByText("Lien de Zoé EXEMPLE copié.")).toHaveAttribute("role", "status");
    // Le nom accessible suit le libellé visible (« Lien copié »), sans aria-label.
    const ligne = screen.getByRole("heading", { name: "Zoé EXEMPLE" }).closest("li")!;
    expect(within(ligne).getByRole("button", { name: "Lien copié" })).not.toHaveAttribute("aria-label");
  });

  it("inviter depuis l'annuaire : le panneau prend le focus, le choix ne part qu'au bouton, puis annonce et focus sur la ligne", async () => {
    const etat = etatDeBase({
      reponses: { "POST /api/v1/academio/experience_trainers": [{ experience_trainer: { id: 7, name: "Chloé EXEMPLE", email: "chloe@exemple.org" } }, 201] },
      apres: (_url, e) => {
        e.formateurs = { ...e.formateurs, formateurs: [...e.formateurs.formateurs, formateur(7, "Chloé EXEMPLE")], candidats: [{ id: 40, nom: "Basile EXEMPLE" }] };
      },
    });
    const appels = stub(etat);
    renderPage("/academy/experience/formateurs");
    const ouvrir = await screen.findByRole("button", { name: "Inviter un·e formateur·rice" });
    fireEvent.click(ouvrir);
    expect(ouvrir).toHaveAttribute("aria-expanded", "true");
    await attendreFocus("heading", { level: 2, name: "Inviter un·e formateur·rice" });
    fireEvent.change(screen.getByRole("combobox", { name: "Contact" }), { target: { value: "41" } });
    expect(appels.some((a) => a.method === "POST")).toBe(false);
    const annuaire = screen.getByRole("form", { name: "Depuis l'annuaire Academy" });
    fireEvent.click(within(annuaire).getByRole("button", { name: "Inviter" }));
    await waitFor(() => expect(appels.find((a) => a.method === "POST")?.body).toEqual({ contact_id: 41 }));
    expect(await screen.findByText("Chloé EXEMPLE est invité·e. Copie son lien ou envoie-le par email.")).toBe(annonce());
    await attendreFocus("heading", { name: "Chloé EXEMPLE" });
    expect(screen.queryByRole("heading", { level: 2, name: "Inviter un·e formateur·rice" })).toBeNull();
  });

  it("une personne nouvelle : un champ requis vide reçoit le focus, un refus s'affiche dans son formulaire, Annuler rend le focus", async () => {
    const etat = etatDeBase({
      reponses: { "POST /api/v1/academio/experience_trainers": [{ error: { code: "invalid", messages: ["Email n'est pas valide"] } }, 422] },
    });
    const appels = stub(etat);
    renderPage("/academy/experience/formateurs");
    const ouvrir = await screen.findByRole("button", { name: "Inviter un·e formateur·rice" });
    fireEvent.click(ouvrir);
    const nouveau = await screen.findByRole("form", { name: "Une personne nouvelle" });
    fireEvent.click(within(nouveau).getByRole("button", { name: "Inviter" }));
    expect(within(nouveau).getByLabelText("Prénom")).toHaveFocus();
    expect(within(nouveau).getByText("Prénom : à remplir.")).toBeInTheDocument();
    fireEvent.change(within(nouveau).getByLabelText("Prénom"), { target: { value: "Inès" } });
    fireEvent.click(within(nouveau).getByRole("button", { name: "Inviter" }));
    expect(within(nouveau).getByLabelText("Email")).toHaveFocus();
    fireEvent.change(within(nouveau).getByLabelText("Email"), { target: { value: "ines@" } });
    fireEvent.click(within(nouveau).getByRole("button", { name: "Inviter" }));
    await waitFor(() => expect(appels.find((a) => a.method === "POST")?.body).toEqual({ first_name: "Inès", last_name: "", email: "ines@" }));
    expect(await within(nouveau).findByRole("alert")).toHaveTextContent("Pas invité·e : Email n'est pas valide");
    fireEvent.click(screen.getByRole("button", { name: "Annuler" }));
    await waitFor(() => expect(ouvrir).toHaveFocus());
  });

  it("envoyer le lien par email l'annonce ; un refus s'affiche sur la ligne", async () => {
    const appels = stub(etatDeBase({ reponses: { "POST /api/v1/academio/experience_trainers/6/send_invitation": [{ experience_trainer: { id: 6 } }, 200] } }));
    renderPage("/academy/experience/formateurs");
    fireEvent.click(await screen.findByRole("button", { name: "Envoyer par email à Zoé EXEMPLE" }));
    expect(await screen.findByText("Lien envoyé à zoé@exemple.org.")).toBe(annonce());
    expect(appels.filter((a) => a.method === "POST")).toHaveLength(1);
    cleanup();
    vi.unstubAllGlobals();
    stub(etatDeBase({ reponses: { "POST /api/v1/academio/experience_trainers/6/send_invitation": [{ error: { code: "trainer_without_email" } }, 422] } }));
    renderPage("/academy/experience/formateurs");
    fireEvent.click(await screen.findByRole("button", { name: "Envoyer par email à Zoé EXEMPLE" }));
    const ligne = screen.getByRole("heading", { name: "Zoé EXEMPLE" }).closest("li")!;
    expect(await within(ligne).findByRole("alert")).toHaveTextContent("Pas envoyé : pas d'email. Copie le lien et transmets-le.");
  });

  it("un nouveau lien se confirme : Annuler rend le focus, confirmer annonce et pose le focus sur le lien", async () => {
    const etat = etatDeBase({
      reponses: { "POST /api/v1/academio/experience_trainers/6/regenerate_link": [{ experience_trainer: { id: 6 } }, 200] },
      apres: (_url, e) => {
        e.formateurs = { ...e.formateurs, formateurs: e.formateurs.formateurs.map((f) => (f.id === 6 ? { ...f, lien: "https://exemple.org/experience/neuf" } : f)) };
      },
    });
    const appels = stub(etat);
    renderPage("/academy/experience/formateurs");
    const declencheur = await screen.findByRole("button", { name: "Nouveau lien pour Zoé EXEMPLE" });
    fireEvent.click(declencheur);
    const question = await screen.findByText("L'ancien lien de Zoé EXEMPLE cessera de fonctionner. Continuer ?");
    await waitFor(() => expect(question).toHaveFocus());
    fireEvent.click(screen.getByRole("button", { name: "Annuler" }));
    await attendreFocus("button", { name: "Nouveau lien pour Zoé EXEMPLE" });
    expect(appels.some((a) => a.method === "POST")).toBe(false);
    fireEvent.click(screen.getByRole("button", { name: "Nouveau lien pour Zoé EXEMPLE" }));
    fireEvent.click(await screen.findByRole("button", { name: "Donner un nouveau lien" }));
    expect(await screen.findByText("Nouveau lien pour Zoé EXEMPLE : l'ancien ne fonctionne plus.")).toBe(annonce());
    const champ = screen.getByRole("textbox", { name: "Lien personnel de Zoé EXEMPLE" });
    await waitFor(() => expect(champ).toHaveValue("https://exemple.org/experience/neuf"));
    await waitFor(() => expect(champ).toHaveFocus());
  });

  it("montre le lien public à diffuser", async () => {
    stub(etatDeBase());
    renderPage("/academy/experience/formateurs");
    const bloc = await screen.findByRole("region", { name: "Lien à diffuser" });
    expect(within(bloc).getByLabelText("Lien de la page publique")).toHaveValue("https://exemple.org/semisto-experience/hub");
    expect(within(bloc).getByRole("link", { name: "Voir la page" })).toHaveAttribute("href", "https://exemple.org/semisto-experience/hub");
  });

  it("sans formateur·rice : l'état vide ouvre le panneau", async () => {
    stub(etatDeBase({ formateurs: { ...VOLETS, formateurs: [], candidats: [], lien_public: "https://exemple.org/semisto-experience/hub" } }));
    renderPage("/academy/experience/formateurs");
    const vide = await screen.findByRole("region", { name: "Aucun·e formateur·rice invité·e" });
    fireEvent.click(within(vide).getByRole("button", { name: "Inviter un·e formateur·rice" }));
    expect(await screen.findByRole("form", { name: "Une personne nouvelle" })).toBeInTheDocument();
    expect(screen.queryByRole("form", { name: "Depuis l'annuaire Academy" })).toBeNull();
  });

  it("sans la lentille academio : accès réservé, rien n'est lu", async () => {
    const appels = stub(etatDeBase(), { grants: [] });
    renderPage("/academy/experience/formateurs");
    expect(await screen.findByRole("heading", { name: "Accès réservé" })).toBeInTheDocument();
    expect(appels.some((a) => a.url.includes("/my/academy/experience"))).toBe(false);
  });
});

describe("Academy, Semisto Experience : convention", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("la version en vigueur, le texte dans l'éditeur, les versions", async () => {
    stub(etatDeBase());
    renderPage("/academy/experience/convention");
    expect(await screen.findByText("Version 2 en vigueur depuis le 9 octobre 2026")).toBeInTheDocument();
    expect(screen.getByRole("textbox", { name: "Convention" })).toHaveTextContent("Article 2");
    const versions = screen.getByRole("complementary", { name: "Versions" });
    expect(within(versions).getAllByRole("listitem").map((l) => l.textContent)).toEqual(["v2 · 9 octobre 2026", "v1 · 7 octobre 2026 · Léa Martin"]);
    expect(within(screen.getByRole("navigation", { name: "Semisto Experience" })).getByRole("link", { name: "Convention" })).toHaveAttribute("aria-current", "page");
  });

  it("publier se confirme, annonce la version et pose le focus sur la version en vigueur", async () => {
    const etat = etatDeBase({
      reponses: { "POST /api/v1/academio/experience_agreements": [{ experience_agreement: { version: 3 } }, 201] },
      apres: (_url, e) => {
        e.convention = { ...e.convention, en_vigueur: { version: 3, depuis: "2026-10-10", corps_html: "<p>Article 3</p>" } };
      },
    });
    const appels = stub(etat);
    renderPage("/academy/experience/convention");
    const zone = await screen.findByRole("textbox", { name: "Convention" });
    zone.innerHTML = "<p>Article 3</p>";
    fireEvent.input(zone);
    fireEvent.click(screen.getByRole("button", { name: "Publier une nouvelle version" }));
    const question = await screen.findByText("Les prochaines propositions accepteront cette nouvelle version. Publier ?");
    await waitFor(() => expect(question).toHaveFocus());
    expect(appels.some((a) => a.method === "POST")).toBe(false);
    fireEvent.click(screen.getByRole("button", { name: "Publier" }));
    await waitFor(() => expect(appels.find((a) => a.method === "POST")?.body).toEqual({ body: "<p>Article 3</p>" }));
    expect(await screen.findByText("Convention v3 publiée.")).toBe(annonce());
    const ligne = await screen.findByText("Version 3 en vigueur depuis le 10 octobre 2026");
    await waitFor(() => expect(ligne).toHaveFocus());
  });

  it("une convention vide ne se publie pas : le message, et le focus dans l'éditeur", async () => {
    const appels = stub(etatDeBase({ convention: { ...VOLETS, en_vigueur: null, versions: [] } }));
    renderPage("/academy/experience/convention");
    expect(await screen.findByText("Aucune convention publiée : les formateur·rices ne peuvent pas encore proposer.")).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Publier une nouvelle version" }));
    expect(screen.getByRole("alert")).toHaveTextContent("La convention est vide : écris son texte avant de la publier.");
    expect(screen.getByRole("textbox", { name: "Convention" })).toHaveFocus();
    expect(appels.some((a) => a.method === "POST")).toBe(false);
  });
});

describe("Academy, Semisto Experience : répartition", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("en vigueur, le formulaire comme en v1, l'historique", async () => {
    stub(etatDeBase());
    renderPage("/academy/experience/repartition");
    expect(await screen.findByText("En vigueur : 70 / 20 / 10 depuis le 1 janvier 2026 (pot du projet : Jardin pédagogique).")).toBeInTheDocument();
    expect(screen.getByLabelText("À partir du")).toHaveValue("2026-10-07");
    expect(screen.getByLabelText("Formateur·rice (%)")).toHaveValue(70);
    expect(screen.getByLabelText("Pot Academy (%)")).toHaveValue(20);
    expect(screen.getByLabelText("Pot du projet (%)")).toHaveValue(10);
    const pot = screen.getByRole("combobox", { name: "Projet qui reçoit sa part" });
    expect(pot).toHaveValue("Jardin pédagogique");
    fireEvent.click(pot);
    expect(screen.getAllByRole("option").map((x) => x.textContent)).toEqual(["sans projet", "Jardin pédagogique", "Verger partagé"]);
    const historique = screen.getByRole("complementary", { name: "Répartitions" });
    expect(within(historique).getByRole("listitem")).toHaveTextContent("70 / 20 / 10 · dès le 1 janvier 2026 · Jardin pédagogique");
  });

  it("un champ vide reçoit le focus ; le refus du serveur s'affiche dans la confirmation", async () => {
    const appels = stub(
      etatDeBase({
        reponses: { "POST /api/v1/academio/experience_share_rules": [{ error: { code: "invalid", messages: ["Le total des parts doit faire 100 %"] } }, 422] },
      }),
    );
    renderPage("/academy/experience/repartition");
    const formateur = await screen.findByLabelText("Formateur·rice (%)");
    fireEvent.change(formateur, { target: { value: "" } });
    fireEvent.click(screen.getByRole("button", { name: "Publier la répartition" }));
    expect(formateur).toHaveFocus();
    expect(screen.getByText("Formateur·rice (%) : à remplir.")).toBeInTheDocument();
    fireEvent.change(formateur, { target: { value: "60" } });
    fireEvent.click(screen.getByRole("button", { name: "Publier la répartition" }));
    const question = await screen.findByText("Les sessions à partir du 7 octobre 2026 suivront la répartition 60 / 20 / 10. Publier ?");
    await waitFor(() => expect(question).toHaveFocus());
    fireEvent.click(screen.getByRole("button", { name: "Publier" }));
    await waitFor(() =>
      expect(appels.find((a) => a.method === "POST")?.body).toEqual({
        effective_from: "2026-10-07", trainer_percent: 60, pole_percent: 20, project_percent: 10, pot_project_id: 8,
      }),
    );
    expect(await screen.findByRole("alert")).toHaveTextContent("Pas publiée : Le total des parts doit faire 100 %");
    fireEvent.click(screen.getByRole("button", { name: "Annuler" }));
    await attendreFocus("button", { name: "Publier la répartition" });
  });

  it("publier sans pot : annonce la répartition et pose le focus sur l'historique", async () => {
    const etat = etatDeBase({
      reponses: {
        "POST /api/v1/academio/experience_share_rules": [{ experience_share_rule: { trainer_percent: 50, pole_percent: 30, project_percent: 20 } }, 201],
      },
      apres: (_url, e) => {
        e.repartition = { ...e.repartition, historique: [{ id: 4, libelle: "50 / 30 / 20", depuis: "2027-01-01", pot: null }, ...e.repartition.historique] };
      },
    });
    const appels = stub(etat);
    renderPage("/academy/experience/repartition");
    fireEvent.change(await screen.findByLabelText("À partir du"), { target: { value: "2027-01-01" } });
    fireEvent.change(screen.getByLabelText("Formateur·rice (%)"), { target: { value: "50" } });
    fireEvent.change(screen.getByLabelText("Pot Academy (%)"), { target: { value: "30" } });
    fireEvent.change(screen.getByLabelText("Pot du projet (%)"), { target: { value: "20" } });
    const pot = screen.getByRole("combobox", { name: "Projet qui reçoit sa part" });
    fireEvent.click(pot);
    fireEvent.click(screen.getByRole("option", { name: "sans projet" }));
    expect(appels.some((a) => a.method === "POST")).toBe(false);
    fireEvent.click(screen.getByRole("button", { name: "Publier la répartition" }));
    fireEvent.click(await screen.findByRole("button", { name: "Publier" }));
    await waitFor(() => expect(appels.find((a) => a.method === "POST")?.body).toMatchObject({ effective_from: "2027-01-01", pot_project_id: null }));
    expect(await screen.findByText("Répartition 50 / 30 / 20 publiée.")).toBe(annonce());
    await attendreFocus("heading", { name: "Répartitions" });
    expect(await screen.findByText("50 / 30 / 20")).toBeInTheDocument();
  });
});
