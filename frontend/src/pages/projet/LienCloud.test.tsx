import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { ComposeurLienCloud, LienCloudDuProjet } from "../../api/projectCloudLink";
import type { GestesDuRecording } from "../../api/gestesDuRecording";
import { repondreSommaireVide } from "../../test/sommaireVide";

const ME = {
  me: {
    id: 1,
    name: "Léa Martin",
    first_name: "Léa",
    last_name: "Martin",
    email: "lea@exemple.org",
    kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [
      { id: 1, name: "Semisto Wallonie", role: "member", default: true },
      { id: 3, name: "Semisto Catalunya", role: "member", default: false },
    ],
    grants: [],
  },
};

const JULIE = { id: 2, name: "Julie Exemple" };
const SERVICES = [
  { cle: "google_drive", libelle: "Google Drive" },
  { cle: "nextcloud", libelle: "Nextcloud" },
  { cle: "other", libelle: "Autre service" },
];

const LIEN: LienCloudDuProjet = {
  projet: { id: 7, name: "Forêt comestible d'Erpent", hub_id: 3, archived: false, writable: true },
  dossier: { id: 101, title: "Plans" },
  lien: {
    id: 303,
    title: "Relevé du géomètre",
    status: "active",
    auteur: JULIE,
    created_at: "2026-11-20T10:00:00Z",
    url: "https://drive.google.com/file/d/abc",
    url_sure: "https://drive.google.com/file/d/abc",
    service: null,
    service_effectif: "google_drive",
    service_libelle: "Google Drive",
    notes_html: "<p>La version signée.</p>",
  },
  commentaires: [],
  commentaires_clos: false,
  boosts: [],
  abonnes: [JULIE],
  abonne: false,
  edit: { notes_editable: true, notes_source_html: "<p>La version signée.</p>", services: SERVICES },
};

// Les gestes communs d'un élément (`GestesDeLElement`), tels que les rend `/recordings/303/gestures`.
const GESTES: GestesDuRecording = {
  recording_id: 303,
  writable: true,
  movable: false,
  copyable: false,
  spotlightable: false,
  spotlighted: false,
  unspotlightable: false,
  shareable: false,
  minutes_only: false,
  public_link: null,
  destinations: [],
  events: [{ id: 1, action: "created", actor: "Julie Exemple", created_at: "2026-11-20T10:00:00Z" }],
  notified: [],
};

const COMPOSEUR: ComposeurLienCloud = {
  project: { id: 7, name: "Forêt comestible d'Erpent", hub_id: 3 },
  vault: { id: 101, title: "Plans" },
  subscribers: [JULIE],
  people: [JULIE],
  services: SERVICES,
};

type Appel = { url: string; method: string; body?: Record<string, unknown>; hub?: string };
type Options = { lien?: LienCloudDuProjet; refus?: Record<string, { status: number; code: string }> };

function stub({ lien = LIEN, refus = {} }: Options = {}) {
  const appels: Appel[] = [];
  const etat = structuredClone(lien);
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      const method = init.method ?? "GET";
      const headers = (init.headers ?? {}) as Record<string, string>;
      const body = init.body ? JSON.parse(init.body as string) : undefined;
      appels.push({ url, method, body, hub: headers["X-Hub-Id"] });
      const json = (corps: unknown, status = 200) => Promise.resolve(new Response(JSON.stringify(corps), { status }));
      if (url.endsWith("/me")) return json(ME);
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      const r = refus[`${method} ${url.replace(/^.*\/api\/v1/, "")}`];
      if (r) return json({ error: { code: r.code, field: "url" } }, r.status);
      if (url.endsWith("/read")) return Promise.resolve(new Response(null, { status: 204 }));
      if (url.endsWith("/recordings/303/gestures")) return json(GESTES);
      if (method === "POST" && url.endsWith("/recordings/303/comments")) return json({ id: 400 }, 201);
      if (url.includes("/cloud_links/new")) return json({ cloud_link_composer: COMPOSEUR });
      if (method === "POST" && url.endsWith("/my/projects/7/cloud_links")) return json({ cloud_link: { id: 304 } }, 201);
      if (method === "PATCH" && url.includes("/cloud_links/303")) {
        etat.lien.title = body.title || body.url;
        etat.lien.url = body.url;
        etat.lien.url_sure = body.url;
        return json({ project_cloud_link: structuredClone(etat) });
      }
      if (url.endsWith("/archive") || url.endsWith("/restore")) {
        etat.lien.status = url.endsWith("/archive") ? "archived" : "active";
        return json({ id: 303 });
      }
      if (method === "DELETE") return json({ id: 303 });
      if (url.includes("/my/projects/7/cloud_links/303")) return json({ project_cloud_link: structuredClone(etat) });
      return json({ error: { code: "not_found" } }, 404);
    }),
  );
  return appels;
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

const statut = () => document.querySelector('p.sr-only[role="status"]');

afterEach(() => {
  cleanup();
  vi.unstubAllGlobals();
});

describe("La page d'un lien cloud", () => {
  it("le titre prend le focus ; le service, l'adresse en nouvel onglet, les notes ; marqué lu dans le hub du projet", async () => {
    const appels = stub();
    renderPage("/projets/7/documents/lien/303");
    const h1 = await screen.findByRole("heading", { level: 1, name: "Relevé du géomètre" });
    await waitFor(() => expect(h1).toHaveFocus());
    const ouvrir = screen.getByRole("link", { name: "Ouvrir le lien (nouvel onglet)" });
    expect(ouvrir).toHaveAttribute("href", "https://drive.google.com/file/d/abc");
    expect(ouvrir).toHaveAttribute("rel", "noopener noreferrer");
    expect(screen.getByText("Google Drive")).toBeInTheDocument();
    expect(screen.getByText("La version signée.")).toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Plans" })).toHaveAttribute("href", "/projets/7/documents/101");
    await waitFor(() => expect(appels.find((a) => a.url.endsWith("/recordings/303/read"))?.hub).toBe("3"));
  });

  it("à l'impression, ne restent que le lien et son contenu : fil d'Ariane, gestes et formulaire de modification masqués", async () => {
    stub();
    renderPage("/projets/7/documents/lien/303");
    await screen.findByRole("heading", { level: 1, name: "Relevé du géomètre" });
    expect(screen.getByRole("list", { name: "Gestes sur le lien" })).toHaveClass("print:hidden");
    expect(screen.getByRole("region", { name: "Modifier ce lien" })).toHaveClass("print:hidden");
  });

  it("le fil de l'élément : commentaires, « Commenter », références, abonnés et gestes communs (le lien cloud n'a plus de page v1)", async () => {
    const l = structuredClone(LIEN);
    l.commentaires = [
      { id: 401, auteur: JULIE, created_at: "2026-11-21T08:30:00Z", body_html: "<p>Version signée reçue.</p>", nature: "internal", note_vocale: null },
    ];
    l.references = [{ id: 555, titre: "Récap du chantier", genre: "Message", projet: "Verger partagé" }];
    const appels = stub({ lien: l });
    renderPage("/projets/7/documents/lien/303");
    await screen.findByRole("heading", { level: 1, name: "Relevé du géomètre" });

    const fil = screen.getByRole("region", { name: "Commentaires" });
    expect(within(fil).getByText("Version signée reçue.")).toBeInTheDocument();
    const champ = screen.getByLabelText("Ajouter un commentaire");
    champ.innerHTML = "<p>Merci pour le relevé.</p>";
    fireEvent.input(champ);
    fireEvent.click(screen.getByRole("button", { name: "Commenter" }));
    await waitFor(() => expect(appels.find((a) => a.method === "POST" && a.url.endsWith("/recordings/303/comments"))).toBeTruthy());
    const envoi = appels.find((a) => a.url.endsWith("/recordings/303/comments"))!;
    expect(envoi.hub).toBe("3");
    expect(String(envoi.body?.body)).toContain("Merci pour le relevé.");

    const references = screen.getByRole("region", { name: "Références" });
    expect(within(references).getByRole("link", { name: "« Récap du chantier »" })).toHaveAttribute("href", "/ouvrir/recording/555");
    expect(references).toHaveTextContent("Message · Verger partagé");

    const article = screen.getByRole("heading", { level: 1, name: "Relevé du géomètre" }).closest("article")!;
    expect(within(article).getByText("1 personne sera prévenue quand quelqu'un commentera.")).toBeInTheDocument();
    expect(within(article).getByRole("button", { name: "Suivre ce lien" })).toHaveAttribute("aria-pressed", "false");

    const gestes = await screen.findByRole("region", { name: "Autres gestes sur l'élément" });
    expect(within(gestes).getByRole("button", { name: "Historique des modifications" })).toBeInTheDocument();
    expect(within(gestes).getByRole("button", { name: "Copier le lien" })).toBeInTheDocument();
    expect(appels.find((a) => a.url.endsWith("/recordings/303/gestures"))?.hub).toBe("3");
  });

  it("une adresse qui n'est pas web s'écrit sans lien", async () => {
    const l = structuredClone(LIEN);
    l.lien.url = "javascript:alert(1)";
    l.lien.url_sure = null;
    stub({ lien: l });
    renderPage("/projets/7/documents/lien/303");
    await screen.findByRole("heading", { level: 1, name: "Relevé du géomètre" });
    expect(screen.getByText("javascript:alert(1)").closest("a")).toBeNull();
    expect(screen.queryByRole("link", { name: /Ouvrir le lien/ })).not.toBeInTheDocument();
  });

  it("modifier : s'ouvre à l'adresse ; une adresse vide est refusée ; deux enregistrements rendent le focus au bouton", async () => {
    const appels = stub();
    renderPage("/projets/7/documents/lien/303");
    await screen.findByRole("heading", { level: 1, name: "Relevé du géomètre" });
    fireEvent.click(screen.getByRole("button", { name: "Modifier ce lien" }));
    const adresse = screen.getByRole("textbox", { name: "Adresse du lien" });
    await waitFor(() => expect(adresse).toHaveFocus());
    fireEvent.change(adresse, { target: { value: " " } });
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    expect(await screen.findByRole("alert")).toHaveTextContent("Donne l'adresse du lien.");
    expect(adresse).toHaveAttribute("aria-invalid", "true");
    expect(appels.some((a) => a.method === "PATCH")).toBe(false);

    for (const [i, titre] of ["Relevé signé", "Relevé final"].entries()) {
      if (i > 0) fireEvent.click(screen.getByRole("button", { name: "Modifier ce lien" }));
      const champ = screen.getByRole("textbox", { name: "Adresse du lien" });
      await waitFor(() => expect(champ).toHaveFocus());
      fireEvent.change(champ, { target: { value: `https://exemple.org/${i}` } });
      fireEvent.change(screen.getByRole("textbox", { name: /^Titre/ }), { target: { value: titre } });
      fireEvent.change(screen.getByRole("combobox", { name: "Service" }), { target: { value: "nextcloud" } });
      fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
      await screen.findByRole("heading", { level: 1, name: titre });
      await waitFor(() => expect(document.activeElement).toHaveAccessibleName("Modifier ce lien"));
    }
    const patch = appels.filter((a) => a.method === "PATCH");
    expect(patch).toHaveLength(2);
    expect(patch[0]?.body).toMatchObject({ url: "https://exemple.org/0", title: "Relevé signé", service: "nextcloud" });
    expect(patch[0]?.body?.notes).toContain("La version signée.");
    await waitFor(() => expect(statut()).toHaveTextContent("Lien mis à jour."));
  });

  it("modifier : les notes gardent leur fichier joint, qui part par son sgid", async () => {
    const l = structuredClone(LIEN);
    const piece = `<action-text-attachment sgid="BAh7sgid" content-type="application/pdf" filename="releve.pdf" filesize="4096"></action-text-attachment>`;
    l.edit = { notes_editable: true, notes_source_html: `<p>La version signée.</p>${piece}`, services: SERVICES };
    const appels = stub({ lien: l, refus: {} });
    renderPage("/projets/7/documents/lien/303");
    await screen.findByRole("heading", { level: 1, name: "Relevé du géomètre" });
    fireEvent.click(screen.getByRole("button", { name: "Modifier ce lien" }));
    expect(await screen.findByText("releve.pdf (4 Ko)")).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(appels.some((a) => a.method === "PATCH")).toBe(true));
    const notes = String(appels.find((a) => a.method === "PATCH")?.body?.notes);
    expect(notes).toContain('sgid="BAh7sgid"');
    expect(notes).not.toContain("contenteditable");
  });

  it("des notes à contenu non gardé : dites telles quelles, sans renvoi", async () => {
    const l = structuredClone(LIEN);
    l.edit = { notes_editable: false, notes_source_html: null, services: SERVICES };
    stub({ lien: l });
    renderPage("/projets/7/documents/lien/303");
    await screen.findByRole("heading", { level: 1, name: "Relevé du géomètre" });
    fireEvent.click(screen.getByRole("button", { name: "Modifier ce lien" }));
    expect(await screen.findByText(/elles restent telles quelles/)).toBeInTheDocument();
    expect(screen.queryByRole("link", { name: "Modifier les notes dans l'ancienne version" })).not.toBeInTheDocument();
  });

  it("plus de lien général vers l'ancienne version : les gestes d'un commentaire, les références et les notes vocales sont ici", async () => {
    stub();
    renderPage("/projets/7/documents/lien/303");
    await screen.findByRole("heading", { level: 1, name: "Relevé du géomètre" });
    expect(screen.queryByRole("link", { name: /^Ouvrir dans l'ancienne version/ })).toBeNull();
  });

  it("modifier : une adresse refusée par le serveur marque le champ", async () => {
    stub({ refus: { "PATCH /my/projects/7/cloud_links/303": { status: 422, code: "url_invalid" } } });
    renderPage("/projets/7/documents/lien/303");
    await screen.findByRole("heading", { level: 1, name: "Relevé du géomètre" });
    fireEvent.click(screen.getByRole("button", { name: "Modifier ce lien" }));
    const adresse = screen.getByRole("textbox", { name: "Adresse du lien" });
    fireEvent.change(adresse, { target: { value: "pas une adresse" } });
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    expect(await screen.findByRole("alert")).toHaveTextContent("n'est pas une adresse web");
    expect(adresse).toHaveAttribute("aria-invalid", "true");
    await waitFor(() => expect(adresse).toHaveFocus());
  });

  it("archiver ; la corbeille ramène au dossier avec l'annonce", async () => {
    const appels = stub();
    const router = renderPage("/projets/7/documents/lien/303");
    await screen.findByRole("heading", { level: 1, name: "Relevé du géomètre" });
    const gestes = screen.getByRole("list", { name: "Gestes sur le lien" });
    fireEvent.click(within(gestes).getByRole("button", { name: "Archiver" }));
    await within(gestes).findByRole("button", { name: "Restaurer" });
    expect(appels.find((a) => a.url.endsWith("/recordings/303/archive"))?.hub).toBe("3");
    fireEvent.click(screen.getByRole("button", { name: "Mettre à la corbeille" }));
    const groupe = screen.getByRole("group", { name: "Mettre ce lien à la corbeille ?" });
    fireEvent.click(within(groupe).getByRole("button", { name: "Mettre à la corbeille" }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/projets/7/documents/101"));
    expect(router.state.location.state).toMatchObject({ annonce: "Lien mis à la corbeille." });
  });

  it("lecteur : rien à modifier", async () => {
    const l = structuredClone(LIEN);
    l.projet.writable = false;
    l.edit = null;
    stub({ lien: l });
    renderPage("/projets/7/documents/lien/303");
    await screen.findByRole("heading", { level: 1, name: "Relevé du géomètre" });
    expect(screen.queryByRole("button", { name: "Modifier ce lien" })).not.toBeInTheDocument();
    expect(screen.queryByRole("list", { name: "Gestes sur le lien" })).not.toBeInTheDocument();
  });
});

describe("Ajouter un lien cloud", () => {
  it("dans le dossier, avec qui prévenir, puis retour au dossier avec l'annonce", async () => {
    const appels = stub();
    const router = renderPage("/projets/7/documents/liens/nouveau?dossier=101");
    const h1 = await screen.findByRole("heading", { level: 1, name: "Lien cloud" });
    await waitFor(() => expect(h1).toHaveFocus());
    fireEvent.click(await screen.findByRole("button", { name: "Ajouter le lien" }));
    expect(await screen.findByRole("alert")).toHaveTextContent("Donne l'adresse du lien.");
    expect(appels.some((a) => a.method === "POST")).toBe(false);

    fireEvent.change(screen.getByRole("textbox", { name: "Adresse du lien" }), { target: { value: "https://drive.google.com/file/d/abc" } });
    fireEvent.click(screen.getByRole("radio", { name: "Ne prévenir personne" }));
    fireEvent.click(screen.getByRole("button", { name: "Ajouter le lien" }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/projets/7/documents/101"));
    expect(router.state.location.state).toMatchObject({ annonce: "Lien cloud ajouté." });
    const post = appels.find((a) => a.method === "POST")!;
    expect(post.body).toMatchObject({ vault_id: 101, url: "https://drive.google.com/file/d/abc", title: "", service: "", notify: "none", notify_user_ids: [] });
  });

  it("une adresse refusée par le serveur garde la saisie et marque le champ", async () => {
    stub({ refus: { "POST /my/projects/7/cloud_links": { status: 422, code: "url_invalid" } } });
    const router = renderPage("/projets/7/documents/liens/nouveau?dossier=101");
    const adresse = await screen.findByRole("textbox", { name: "Adresse du lien" });
    fireEvent.change(adresse, { target: { value: "pas une adresse" } });
    fireEvent.click(screen.getByRole("button", { name: "Ajouter le lien" }));
    expect(await screen.findByRole("alert")).toHaveTextContent("n'est pas une adresse web");
    expect(adresse).toHaveValue("pas une adresse");
    await waitFor(() => expect(adresse).toHaveFocus());
    expect(router.state.location.pathname).toBe("/projets/7/documents/liens/nouveau");
  });
});
