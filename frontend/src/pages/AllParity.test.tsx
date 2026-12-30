import { cleanup, fireEvent, screen, waitFor, within } from "@testing-library/react";
import { afterEach, describe, expect, it, vi } from "vitest";
import type { AllComment, EverythingItem, EverythingScreen, EverythingScreenInfo, AllFile } from "../api/everything";
import { waitFocus } from "../test/waitFor";
import { renderPage } from "../test/hubSettings";
import { answerEmptyTableOfContents } from "../test/emptyTableOfContents";

// « Tout » > Commentaires et Fichiers, à parité de la v1 (suite de #319) : le
// commentaire en entier avec ses gestes, le fichier avec son aperçu en place et son menu.

const SCREENS: Record<"files" | "comments", EverythingScreenInfo> = {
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
  lien: { app: "/projects/4/messages/5" },
  ...extra,
});

const comment = (id: number, extra: Partial<AllComment> = {}): AllComment => ({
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

const file = (extra: Partial<AllFile> = {}): AllFile => ({ genre: "upload", peut_ecrire: true, ...extra });

function serve(key: "files" | "comments", items: EverythingItem[]) {
  const calls: { method: string; url: string; hub: string | null }[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      const ok = (b: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(b), { status: s }));
      if (url.endsWith("/me")) {
        return ok({ me: { id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member", current_hub: { id: 1, name: "Semisto Wallonie" }, hubs: [], grants: [] } });
      }
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      if (url === `/api/v1/my/everything/${key}`) {
        const screen: EverythingScreen = { ...SCREENS[key], limit: 50, hub_id: 7, person_id: null, people: [], items };
        return ok({ everything_screen: screen });
      }
      calls.push({ method: init.method ?? "GET", url, hub: new Headers(init.headers).get("X-Hub-Id") });
      return Promise.resolve(new Response(null, { status: 204 }));
    }),
  );
  return calls;
}

describe("Tout > Commentaires", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("chaque commentaire en entier : corps et provenance cliquable", async () => {
    serve("comments", [base(9, { commentaire: comment(9) })]);
    renderPage("/everything/comments");
    await waitFocus("heading", { level: 1, name: "Tous les commentaires" });
    const list = screen.getByRole("list", { name: "Tous les commentaires" });
    expect(within(list).getByText("bêches")).toBeInTheDocument();
    expect(within(list).getByRole("link", { name: "Voir « Plantation »" })).toHaveAttribute("href", "/projects/4/messages/5");
    expect(within(list).getByTestId("tout-provenance")).toHaveTextContent("Verger des Sources");
    expect(within(list).queryByRole("list", { name: /Réactions/ })).toBeNull();
  });

  it("le menu : signet pour tous, corriger et jeter seulement quand le serveur l'accorde", async () => {
    serve("comments", [
      base(9, { commentaire: comment(9) }),
      base(10, { commentaire: comment(10, { can_edit: true, can_trash: true, source_html: "<p>x</p>", auteur: { id: 1, name: "Léa Martin" } }) }),
    ]);
    renderPage("/everything/comments");
    await waitFocus("heading", { level: 1, name: "Tous les commentaires" });

    const at = (name: string) => screen.getByRole("button", { name: `Actions sur le commentaire de ${name}` });
    fireEvent.click(at("Noé Dubois"));
    const otherPanel = screen.getByRole("group", { name: "Actions sur le commentaire de Noé Dubois" });
    expect(within(otherPanel).queryByRole("button", { name: /^Réagir/ })).toBeNull();
    expect(within(otherPanel).getByRole("button", { name: "Signet" })).toBeInTheDocument();
    expect(within(otherPanel).queryByRole("button", { name: /Modifier/ })).toBeNull();
    expect(within(otherPanel).queryByRole("button", { name: /Mettre à la corbeille/ })).toBeNull();

    fireEvent.click(at("Léa Martin"));
    const minePanel = screen.getByRole("group", { name: "Actions sur le commentaire de Léa Martin" });
    expect(within(minePanel).getByRole("button", { name: /Modifier/ })).toBeInTheDocument();
    expect(within(minePanel).getByRole("button", { name: "Mettre à la corbeille" })).toBeInTheDocument();
  });

  it("une réponse reçue par e-mail dit sa nature et rend ses pièces jointes ; une note vocale se lit", async () => {
    serve("comments", [
      base(11, {
        commentaire: comment(11, {
          nature: "inbound",
          auteur: { id: null, name: "client@exemple.org" },
          pieces: [{ nom: "bon-de-commande.pdf", taille: 2048, type: "application/pdf", url: "/rails/active_storage/blobs/x/bon-de-commande.pdf" }],
          note_vocale: { url: "/rails/active_storage/blobs/y/note.webm", type: "audio/webm", taille: 1000 },
        }),
      }),
    ]);
    renderPage("/everything/comments");
    await waitFocus("heading", { level: 1, name: "Tous les commentaires" });
    expect(screen.getByText("Réponse reçue par e-mail")).toBeInTheDocument();
    const records = screen.getByRole("list", { name: "Fichiers joints" });
    expect(within(records).getByRole("link", { name: /bon-de-commande\.pdf/ })).toHaveAttribute("href", "/rails/active_storage/blobs/x/bon-de-commande.pdf");
    expect(screen.getByLabelText("Note vocale")).toBeInTheDocument();
  });

  it("« Copier le lien » copie l'adresse du fil du commentaire, pas celle de Tout : React à #comment-<id>, v1 à #comment_<id>", async () => {
    serve("comments", [
      base(9, { commentaire: comment(9), lien: { app: "/projects/4/messages/5" } }),
      base(10, { commentaire: comment(10, { auteur: { id: 3, name: "Aliénor Petit" } }), lien: { v1: "/open/recording/5" } }),
    ]);
    const write = vi.fn().mockResolvedValue(undefined);
    Object.defineProperty(navigator, "clipboard", { value: { writeText: write }, configurable: true });
    renderPage("/everything/comments");
    await waitFocus("heading", { level: 1, name: "Tous les commentaires" });

    fireEvent.click(screen.getByRole("button", { name: "Actions sur le commentaire de Noé Dubois" }));
    fireEvent.click(screen.getByRole("button", { name: "Copier le lien" }));
    await waitFor(() => expect(write).toHaveBeenCalledWith(`${window.location.origin}/app/projects/4/messages/5#comment-9`));

    fireEvent.click(screen.getByRole("button", { name: "Actions sur le commentaire de Aliénor Petit" }));
    fireEvent.click(screen.getAllByRole("button", { name: "Copier le lien" }).at(-1)!);
    await waitFor(() => expect(write).toHaveBeenCalledWith(`${window.location.origin}/open/recording/5#comment_10`));
  });

  it("une réponse de check-in (sans fiche de commentaire) garde la ligne sobre", async () => {
    serve("comments", [base(12, { type: "Answer", type_label: "Réponse", excerpt: "Tout va bien." })]);
    renderPage("/everything/comments");
    await waitFocus("heading", { level: 1, name: "Tous les commentaires" });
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
    lien: { app: "/projects/4/documents/file/21" },
    fichier: file({ nom: "plan.png", type: "image/png", taille: 4096, apercu: "image", vignette: "/vignette/plan.png", url_apercu: "/blob/plan.png?inline", url_telechargement: "/blob/plan.png?dl", legende: "Plan de la haie" }),
  });
  const document = base(22, { type: "Document", type_label: "Document", title: "Notes de plantation", lien: { app: "/projects/4/documents/document/22" }, fichier: file({ genre: "document" }) });
  const link = base(23, { type: "CloudLink", type_label: "Lien", title: "Tableur", lien: { app: "/projects/4/documents/link/23" }, fichier: file({ genre: "lien", adresse: "https://drive.exemple.org/x", service: "Autre" }) });

  it("la vignette ouvre l'aperçu en place, Échap le ferme et rend le focus ; le titre mène à la page", async () => {
    serve("files", [image]);
    renderPage("/everything/files");
    await waitFocus("heading", { level: 1, name: "Tous les docs et fichiers" });
    const list = screen.getByRole("list", { name: "Tous les docs et fichiers" });
    expect(within(list).getByRole("link", { name: "Plan de la haie.png" })).toHaveAttribute("href", "/projects/4/documents/file/21");
    expect(within(list).getByText("Plan de la haie")).toBeInTheDocument();
    const thumbnail = within(list).getByRole("button", { name: "Aperçu rapide de Plan de la haie.png" });
    expect(within(thumbnail).getByTestId("tout-vignette")).toHaveAttribute("src", "/vignette/plan.png");
    thumbnail.focus();
    fireEvent.click(thumbnail);
    const dialog = await screen.findByRole("dialog");
    expect(within(dialog).getByRole("img", { name: "plan.png" })).toHaveAttribute("src", "/blob/plan.png?inline");
    expect(within(dialog).getByRole("link", { name: "Télécharger" })).toHaveAttribute("href", "/blob/plan.png?dl");
    fireEvent.keyDown(dialog, { key: "Escape" });
    await waitFor(() => expect(screen.queryByRole("dialog")).toBeNull());
    expect(thumbnail).toHaveFocus();
  });

  it("le menu : Ouvrir, Modifier (document : son éditeur ; lien : sa page), Télécharger ; jamais de couleur", async () => {
    serve("files", [image, document, link]);
    renderPage("/everything/files");
    await waitFocus("heading", { level: 1, name: "Tous les docs et fichiers" });

    fireEvent.click(screen.getByRole("button", { name: "Actions sur Plan de la haie.png" }));
    const menuFile = screen.getByRole("group", { name: "Actions sur Plan de la haie.png" });
    expect(within(menuFile).getByRole("link", { name: "Ouvrir" })).toHaveAttribute("href", "/projects/4/documents/file/21");
    expect(within(menuFile).getByRole("link", { name: "Télécharger" })).toHaveAttribute("href", "/blob/plan.png?dl");
    expect(within(menuFile).queryByRole("link", { name: "Modifier" })).toBeNull();

    fireEvent.click(screen.getByRole("button", { name: "Actions sur Notes de plantation" }));
    const docMenu = screen.getByRole("group", { name: "Actions sur Notes de plantation" });
    expect(within(docMenu).getByRole("link", { name: "Modifier" })).toHaveAttribute("href", "/projects/4/documents/document/22/edit");
    expect(within(docMenu).queryByRole("link", { name: "Télécharger" })).toBeNull();

    fireEvent.click(screen.getByRole("button", { name: "Actions sur Tableur" }));
    const menuLink = screen.getByRole("group", { name: "Actions sur Tableur" });
    expect(within(menuLink).getByRole("link", { name: "Modifier" })).toHaveAttribute("href", "/projects/4/documents/link/23");
    expect(screen.queryByText(/Couleur/)).toBeNull();
    expect(screen.getByText("https://drive.exemple.org/x")).toBeInTheDocument();
  });

  it("le menu se referme quand le focus en sort, pas quand il reste dedans", async () => {
    serve("files", [image]);
    renderPage("/everything/files");
    await waitFocus("heading", { level: 1, name: "Tous les docs et fichiers" });
    const button = screen.getByRole("button", { name: "Actions sur Plan de la haie.png" });
    fireEvent.click(button);
    const panel = screen.getByRole("group", { name: "Actions sur Plan de la haie.png" });
    fireEvent.blur(button, { relatedTarget: within(panel).getByRole("link", { name: "Ouvrir" }) });
    expect(button).toHaveAttribute("aria-expanded", "true");
    fireEvent.blur(within(panel).getByRole("link", { name: "Ouvrir" }), { relatedTarget: window.document.body });
    expect(button).toHaveAttribute("aria-expanded", "false");
  });

  it("Échap referme le menu et rend le focus au bouton ; un projet en lecture seule n'a pas de menu", async () => {
    serve("files", [image, { ...document, fichier: file({ genre: "document", peut_ecrire: false }) }]);
    renderPage("/everything/files");
    await waitFocus("heading", { level: 1, name: "Tous les docs et fichiers" });
    const button = screen.getByRole("button", { name: "Actions sur Plan de la haie.png" });
    button.focus();
    fireEvent.click(button);
    expect(button).toHaveAttribute("aria-expanded", "true");
    fireEvent.keyDown(screen.getByRole("group", { name: "Actions sur Plan de la haie.png" }), { key: "Escape" });
    expect(button).toHaveAttribute("aria-expanded", "false");
    expect(button).toHaveFocus();
    expect(screen.queryByRole("button", { name: "Actions sur Notes de plantation" })).toBeNull();
  });
});
