import { cleanup, fireEvent, screen, waitFor, within } from "@testing-library/react";
import { afterEach, describe, expect, it, vi } from "vitest";
import type { CommentaireDeTout, EverythingItem, EverythingScreen, EverythingScreenInfo, FichierDeTout } from "../api/everything";
import { attendreFocus } from "../test/attentes";
import { renderPage } from "../test/hubSettings";
import { repondreSommaireVide } from "../test/sommaireVide";

// « Tout » > Commentaires et Fichiers, à parité de la v1 (suite de #319) : le
// commentaire en entier avec ses gestes, le fichier avec son aperçu en place et son menu.

const ECRANS: Record<"files" | "comments", EverythingScreenInfo> = {
  files: { key: "files", title: "Tous les docs et fichiers", subtitle: "Parcourir tous les documents et fichiers de tes projets." },
  comments: { key: "comments", title: "Tous les commentaires", subtitle: "Voir tous les commentaires de tes projets." },
};

const base = (id: number, extra: Partial<EverythingItem>): EverythingItem => ({
  id,
  type: "Comment",
  type_label: "Commentaire",
  title: null,
  project: { id: 4, name: "Verger des Sources" },
  holder: "Plantation",
  creator: { id: 2, name: "Noé Dubois" },
  created_at: "2026-12-02T10:00:00Z",
  completed: null,
  excerpt: null,
  lien: { app: "/projets/4/messages/5" },
  ...extra,
});

const commentaire = (id: number, extra: Partial<CommentaireDeTout> = {}): CommentaireDeTout => ({
  id,
  body_html: "<p>J'apporte les <strong>bêches</strong>.</p>",
  boosts: [],
  can_boost: true,
  can_edit: false,
  can_trash: false,
  bookmarked: false,
  notified: [],
  auteur: { id: 2, name: "Noé Dubois" },
  created_at: "2026-12-02T10:00:00Z",
  nature: "internal",
  note_vocale: null,
  source_html: null,
  pieces: [],
  ...extra,
});

const fichier = (extra: Partial<FichierDeTout> = {}): FichierDeTout => ({ genre: "upload", peut_ecrire: true, ...extra });

function servir(cle: "files" | "comments", items: EverythingItem[]) {
  const appels: { method: string; url: string; hub: string | null }[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      const ok = (b: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(b), { status: s }));
      if (url.endsWith("/me")) {
        return ok({ me: { id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member", current_hub: { id: 1, name: "Semisto Wallonie" }, hubs: [], grants: [] } });
      }
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      if (url === `/api/v1/my/everything/${cle}`) {
        const ecran: EverythingScreen = { ...ECRANS[cle], limit: 50, hub_id: 7, person_id: null, people: [], items };
        return ok({ everything_screen: ecran });
      }
      appels.push({ method: init.method ?? "GET", url, hub: new Headers(init.headers).get("X-Hub-Id") });
      return Promise.resolve(new Response(null, { status: 204 }));
    }),
  );
  return appels;
}

describe("Tout > Commentaires", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("chaque commentaire en entier : corps, provenance cliquable, réactions et leur retrait dans le hub de l'écran", async () => {
    const appels = servir("comments", [
      base(9, { commentaire: commentaire(9, { boosts: [{ id: 31, content: "🎉", author: "Léa Martin", mine: true }, { id: 32, content: "👍", author: "Noé Dubois", mine: false }] }) }),
    ]);
    renderPage("/everything/comments");
    await attendreFocus("heading", { level: 1, name: "Tous les commentaires" });
    const liste = screen.getByRole("list", { name: "Tous les commentaires" });
    expect(within(liste).getByText("bêches")).toBeInTheDocument();
    expect(within(liste).getByRole("link", { name: "Voir « Plantation »" })).toHaveAttribute("href", "/projets/4/messages/5");
    expect(within(liste).getByTestId("tout-provenance")).toHaveTextContent("Verger des Sources");

    // Mes réactions se retirent, celles des autres non.
    const reactions = within(liste).getByRole("list", { name: "Réactions au commentaire de Noé Dubois" });
    expect(within(reactions).queryByRole("button", { name: /Retirer ta réaction 👍/ })).toBeNull();
    fireEvent.click(within(reactions).getByRole("button", { name: /Retirer ta réaction 🎉/ }));
    await waitFor(() => expect(appels.some((a) => a.method === "DELETE" && a.url === "/api/v1/recordings/9/boost")).toBe(true));
    expect(appels.find((a) => a.method === "DELETE")?.hub).toBe("7");
  });

  it("le menu : réagir et signet pour tous, corriger et jeter seulement quand le serveur l'accorde", async () => {
    const appels = servir("comments", [
      base(9, { commentaire: commentaire(9) }),
      base(10, { commentaire: commentaire(10, { can_edit: true, can_trash: true, source_html: "<p>x</p>", auteur: { id: 1, name: "Léa Martin" } }) }),
    ]);
    renderPage("/everything/comments");
    await attendreFocus("heading", { level: 1, name: "Tous les commentaires" });

    const chez = (nom: string) => screen.getByRole("button", { name: `Actions sur le commentaire de ${nom}` });
    fireEvent.click(chez("Noé Dubois"));
    const panneauAutre = screen.getByRole("group", { name: "Actions sur le commentaire de Noé Dubois" });
    expect(within(panneauAutre).getByRole("button", { name: "Réagir avec 👍" })).toBeInTheDocument();
    expect(within(panneauAutre).queryByRole("button", { name: /Modifier/ })).toBeNull();
    expect(within(panneauAutre).queryByRole("button", { name: /Mettre à la corbeille/ })).toBeNull();
    fireEvent.click(within(panneauAutre).getByRole("button", { name: "Réagir avec 👍" }));
    await waitFor(() => expect(appels.some((a) => a.method === "POST" && a.url === "/api/v1/recordings/9/boost")).toBe(true));

    fireEvent.click(chez("Léa Martin"));
    const panneauMien = screen.getByRole("group", { name: "Actions sur le commentaire de Léa Martin" });
    expect(within(panneauMien).getByRole("button", { name: /Modifier/ })).toBeInTheDocument();
    expect(within(panneauMien).getByRole("button", { name: "Mettre à la corbeille" })).toBeInTheDocument();
  });

  it("une réponse reçue par e-mail dit sa nature et rend ses pièces jointes ; une note vocale se lit", async () => {
    servir("comments", [
      base(11, {
        commentaire: commentaire(11, {
          nature: "inbound",
          auteur: { id: null, name: "client@exemple.org" },
          pieces: [{ nom: "bon-de-commande.pdf", taille: 2048, type: "application/pdf", url: "/rails/active_storage/blobs/x/bon-de-commande.pdf" }],
          note_vocale: { url: "/rails/active_storage/blobs/y/note.webm", type: "audio/webm", taille: 1000 },
        }),
      }),
    ]);
    renderPage("/everything/comments");
    await attendreFocus("heading", { level: 1, name: "Tous les commentaires" });
    expect(screen.getByText("Réponse reçue par e-mail")).toBeInTheDocument();
    const pieces = screen.getByRole("list", { name: "Fichiers joints" });
    expect(within(pieces).getByRole("link", { name: /bon-de-commande\.pdf/ })).toHaveAttribute("href", "/rails/active_storage/blobs/x/bon-de-commande.pdf");
    expect(screen.getByLabelText("Note vocale")).toBeInTheDocument();
  });

  it("« Copier le lien » copie l'adresse du fil du commentaire, pas celle de Tout : React à #comment-<id>, v1 à #comment_<id>", async () => {
    servir("comments", [
      base(9, { commentaire: commentaire(9), lien: { app: "/projets/4/messages/5" } }),
      base(10, { commentaire: commentaire(10, { auteur: { id: 3, name: "Aliénor Petit" } }), lien: { v1: "/ouvrir/recording/5" } }),
    ]);
    const ecrire = vi.fn().mockResolvedValue(undefined);
    Object.defineProperty(navigator, "clipboard", { value: { writeText: ecrire }, configurable: true });
    renderPage("/everything/comments");
    await attendreFocus("heading", { level: 1, name: "Tous les commentaires" });

    fireEvent.click(screen.getByRole("button", { name: "Actions sur le commentaire de Noé Dubois" }));
    fireEvent.click(screen.getByRole("button", { name: "Copier le lien" }));
    await waitFor(() => expect(ecrire).toHaveBeenCalledWith(`${window.location.origin}/app/projets/4/messages/5#comment-9`));

    fireEvent.click(screen.getByRole("button", { name: "Actions sur le commentaire de Aliénor Petit" }));
    fireEvent.click(screen.getAllByRole("button", { name: "Copier le lien" }).at(-1)!);
    await waitFor(() => expect(ecrire).toHaveBeenCalledWith(`${window.location.origin}/ouvrir/recording/5#comment_10`));
  });

  it("une réponse de check-in (sans fiche de commentaire) garde la ligne sobre", async () => {
    servir("comments", [base(12, { type: "Answer", type_label: "Réponse", excerpt: "Tout va bien." })]);
    renderPage("/everything/comments");
    await attendreFocus("heading", { level: 1, name: "Tous les commentaires" });
    expect(screen.getByText("Tout va bien.")).toBeInTheDocument();
    expect(screen.queryByRole("button", { name: /Actions sur le commentaire/ })).toBeNull();
  });
});

describe("Tout > Fichiers", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  const image = base(21, {
    type: "Upload",
    type_label: "Fichier",
    title: "Plan de la haie.png",
    lien: { app: "/projets/4/documents/fichier/21" },
    fichier: fichier({ nom: "plan.png", type: "image/png", taille: 4096, apercu: "image", vignette: "/vignette/plan.png", url_apercu: "/blob/plan.png?inline", url_telechargement: "/blob/plan.png?dl", legende: "Plan de la haie" }),
  });
  const document = base(22, { type: "Document", type_label: "Document", title: "Notes de plantation", lien: { app: "/projets/4/documents/document/22" }, fichier: fichier({ genre: "document" }) });
  const lien = base(23, { type: "CloudLink", type_label: "Lien", title: "Tableur", lien: { app: "/projets/4/documents/lien/23" }, fichier: fichier({ genre: "lien", adresse: "https://drive.exemple.org/x", service: "Autre" }) });

  it("la vignette ouvre l'aperçu en place, Échap le ferme et rend le focus ; le titre mène à la page", async () => {
    servir("files", [image]);
    renderPage("/everything/files");
    await attendreFocus("heading", { level: 1, name: "Tous les docs et fichiers" });
    const liste = screen.getByRole("list", { name: "Tous les docs et fichiers" });
    expect(within(liste).getByRole("link", { name: "Plan de la haie.png" })).toHaveAttribute("href", "/projets/4/documents/fichier/21");
    expect(within(liste).getByText("Plan de la haie")).toBeInTheDocument();
    const vignette = within(liste).getByRole("button", { name: "Aperçu rapide de Plan de la haie.png" });
    expect(within(vignette).getByTestId("tout-vignette")).toHaveAttribute("src", "/vignette/plan.png");
    vignette.focus();
    fireEvent.click(vignette);
    const dialogue = await screen.findByRole("dialog");
    expect(within(dialogue).getByRole("img", { name: "plan.png" })).toHaveAttribute("src", "/blob/plan.png?inline");
    expect(within(dialogue).getByRole("link", { name: "Télécharger" })).toHaveAttribute("href", "/blob/plan.png?dl");
    fireEvent.keyDown(dialogue, { key: "Escape" });
    await waitFor(() => expect(screen.queryByRole("dialog")).toBeNull());
    expect(vignette).toHaveFocus();
  });

  it("le menu : Ouvrir, Modifier (document : son éditeur ; lien : sa page), Télécharger ; jamais de couleur", async () => {
    servir("files", [image, document, lien]);
    renderPage("/everything/files");
    await attendreFocus("heading", { level: 1, name: "Tous les docs et fichiers" });

    fireEvent.click(screen.getByRole("button", { name: "Actions sur Plan de la haie.png" }));
    const fichierMenu = screen.getByRole("group", { name: "Actions sur Plan de la haie.png" });
    expect(within(fichierMenu).getByRole("link", { name: "Ouvrir" })).toHaveAttribute("href", "/projets/4/documents/fichier/21");
    expect(within(fichierMenu).getByRole("link", { name: "Télécharger" })).toHaveAttribute("href", "/blob/plan.png?dl");
    expect(within(fichierMenu).queryByRole("link", { name: "Modifier" })).toBeNull();

    fireEvent.click(screen.getByRole("button", { name: "Actions sur Notes de plantation" }));
    const docMenu = screen.getByRole("group", { name: "Actions sur Notes de plantation" });
    expect(within(docMenu).getByRole("link", { name: "Modifier" })).toHaveAttribute("href", "/projets/4/documents/document/22/modifier");
    expect(within(docMenu).queryByRole("link", { name: "Télécharger" })).toBeNull();

    fireEvent.click(screen.getByRole("button", { name: "Actions sur Tableur" }));
    const lienMenu = screen.getByRole("group", { name: "Actions sur Tableur" });
    expect(within(lienMenu).getByRole("link", { name: "Modifier" })).toHaveAttribute("href", "/projets/4/documents/lien/23");
    expect(screen.queryByText(/Couleur/)).toBeNull();
    expect(screen.getByText("https://drive.exemple.org/x")).toBeInTheDocument();
  });

  it("le menu se referme quand le focus en sort, pas quand il reste dedans", async () => {
    servir("files", [image]);
    renderPage("/everything/files");
    await attendreFocus("heading", { level: 1, name: "Tous les docs et fichiers" });
    const bouton = screen.getByRole("button", { name: "Actions sur Plan de la haie.png" });
    fireEvent.click(bouton);
    const panneau = screen.getByRole("group", { name: "Actions sur Plan de la haie.png" });
    fireEvent.blur(bouton, { relatedTarget: within(panneau).getByRole("link", { name: "Ouvrir" }) });
    expect(bouton).toHaveAttribute("aria-expanded", "true");
    fireEvent.blur(within(panneau).getByRole("link", { name: "Ouvrir" }), { relatedTarget: window.document.body });
    expect(bouton).toHaveAttribute("aria-expanded", "false");
  });

  it("Échap referme le menu et rend le focus au bouton ; un projet en lecture seule n'a pas de menu", async () => {
    servir("files", [image, { ...document, fichier: fichier({ genre: "document", peut_ecrire: false }) }]);
    renderPage("/everything/files");
    await attendreFocus("heading", { level: 1, name: "Tous les docs et fichiers" });
    const bouton = screen.getByRole("button", { name: "Actions sur Plan de la haie.png" });
    bouton.focus();
    fireEvent.click(bouton);
    expect(bouton).toHaveAttribute("aria-expanded", "true");
    fireEvent.keyDown(screen.getByRole("group", { name: "Actions sur Plan de la haie.png" }), { key: "Escape" });
    expect(bouton).toHaveAttribute("aria-expanded", "false");
    expect(bouton).toHaveFocus();
    expect(screen.queryByRole("button", { name: "Actions sur Notes de plantation" })).toBeNull();
  });
});
