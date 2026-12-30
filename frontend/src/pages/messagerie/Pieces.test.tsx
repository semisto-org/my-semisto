import { QueryClientProvider } from "@tanstack/react-query";
import { act, cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { Fenetre, FilDeDiscussion, Fichier, Message } from "../../api/messagerie";
import { sonderDuree } from "./Pieces";
import { attendreFocus, trouverDialogue } from "../../test/attentes";
import { simulerMicro } from "../../test/noteVocale";

// Fichiers et notes vocales de la Messagerie : joindre (bouton, glisser-déposer,
// coller), la progression, annuler et retirer ; enregistrer une note ; la
// visionneuse ; le sélecteur d'emoji ; la même chose dans le panneau d'un fil.

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
  },
};
const SOMMAIRE = {
  hub: { id: 1, name: "Semisto Wallonie" }, non_lus: [], favoris: [], qg: null, sections: [], directs: [],
  aucun_canal: false, aucun_direct: false, gardes_a_traiter: 0, fils_non_lus: null,
};
const JULIE = { id: 2, name: "Julie Exemple" };

const fichier = (id: number, nom: string, genre: Fichier["genre"], extra: Partial<Fichier> = {}): Fichier => ({
  id, nom, type: genre === "image" ? "image/jpeg" : "application/pdf", taille: 34_000, genre,
  url: `/rails/active_storage/blobs/${id}/${nom}?disposition=inline`, telechargement: `/rails/active_storage/blobs/${id}/${nom}?disposition=attachment`, ...extra,
});
const msg = (id: number, corps: string, extra: Partial<Message> = {}): Message => ({
  id, corps, corps_html: corps ? `<p>${corps}</p>` : null, corps_edition: null, auteur: JULIE, mien: false, created_at: `2026-12-01T10:${String(id).padStart(2, "0")}:00Z`,
  reponses: 0, fil_de: null, fil_racine_id: null, derniers_repondants: [], derniere_reponse_at: null, garde_id: null, fichiers: [], note_vocale: null,
  boosts: [], reponse_a: null, editable: false, destroyable: false, apercus: [], apercu_masquable: false, ...extra,
});
const CONVERSATION = { lieu: "canal" as const, id: 40, nom: "Verger d'Erpent", projet: { id: 4, name: "Verger d'Erpent" }, archive: false, lecture_seule: false, sourdine: false};
const CANAL: Fenetre = {
  conversation: CONVERSATION,
  messages: [
    msg(11, "Les photos du verger", { fichiers: [fichier(1, "pommier.jpg", "image"), fichier(2, "poirier.jpg", "image")] }),
    msg(12, "", { fichiers: [fichier(3, "plan.pdf", "pdf")], note_vocale: { url: "/rails/active_storage/blobs/9/voice-note.webm", type: "audio/webm", taille: 9000 } }),
  ],
  plus_anciens: false,
  frontiere_id: null,
};
const DISCUSSION: FilDeDiscussion = { conversation: CONVERSATION, racine: CANAL.messages[0]!, reponses: [], suivi: true, concerne: false };

// Le PUT des octets : un XMLHttpRequest que le test fait aboutir.
class FauxXHR {
  static tous: FauxXHR[] = [];
  upload: { onprogress: ((e: { lengthComputable: boolean; loaded: number; total: number }) => void) | null } = { onprogress: null };
  onload: (() => void) | null = null;
  onerror: (() => void) | null = null;
  onabort: (() => void) | null = null;
  status = 0;
  url = "";
  entetes: Record<string, string> = {};
  corps: unknown = null;
  annule = false;
  open(_m: string, url: string) {
    this.url = url;
  }
  setRequestHeader(n: string, v: string) {
    this.entetes[n] = v;
  }
  send(corps: unknown) {
    this.corps = corps;
    FauxXHR.tous.push(this);
  }
  abort() {
    this.annule = true;
    this.onabort?.();
  }
  progresser(fraction: number) {
    this.upload.onprogress?.({ lengthComputable: true, loaded: fraction * 100, total: 100 });
  }
  terminer() {
    this.status = 204;
    this.onload?.();
  }
}

type Appel = { url: string; method: string; body: Record<string, unknown> | undefined };

function stub() {
  const appels: Appel[] = [];
  let n = 0;
  vi.stubGlobal("XMLHttpRequest", FauxXHR);
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      const method = init.method ?? "GET";
      const body = init.body ? JSON.parse(String(init.body)) : undefined;
      appels.push({ url, method, body });
      const ok = (corps: unknown, status = 200) => Promise.resolve(new Response(JSON.stringify(corps), { status }));
      if (url.endsWith("/me")) return ok(ME);
      if (url.endsWith("/my/messaging")) return ok({ messagerie: SOMMAIRE });
      if (url.endsWith("/read")) return Promise.resolve(new Response(null, { status: 204 }));
      if (url.endsWith("/direct_uploads")) {
        n += 1;
        return ok({ signed_id: `signe-${n}`, upload_url: `/rails/active_storage/disk/cle-${n}`, headers: { "Content-Type": body.content_type ?? "" } }, 201);
      }
      if (url.endsWith("/messages") && method === "POST") return ok({ message: msg(30, "") }, 201);
      if (url.includes("/threads/")) return ok(structuredClone(DISCUSSION));
      return ok(structuredClone(CANAL));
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

const joindre = (fichiers: File[]) => {
  const champ = document.querySelector<HTMLInputElement>("form input[type=file]")!;
  Object.defineProperty(champ, "files", { value: fichiers, configurable: true });
  fireEvent.change(champ);
};

describe("Messagerie : fichiers et notes vocales", () => {
  beforeEach(() => {
    window.localStorage.clear();
    FauxXHR.tous = [];
  });
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("Joindre : l'envoi direct (checksum, PUT), la progression, puis le message part avec ses fichiers seuls", async () => {
    const appels = stub();
    renderPage("/messaging/channel/40");
    await screen.findByText("Les photos du verger");
    expect(screen.getByRole("button", { name: "Joindre un fichier" })).toBeInTheDocument();
    joindre([new File(["abc"], "devis.pdf", { type: "application/pdf" })]);
    await waitFor(() => expect(appels.find((a) => a.url.endsWith("/direct_uploads"))?.body).toEqual({ filename: "devis.pdf", byte_size: 3, checksum: "kAFQmDzST7DWlj99KOF/cg==", content_type: "application/pdf" }));
    await waitFor(() => expect(FauxXHR.tous).toHaveLength(1));
    const xhr = FauxXHR.tous[0]!;
    expect(xhr.url).toBe("/rails/active_storage/disk/cle-1");
    expect(xhr.entetes).toEqual({ "Content-Type": "application/pdf" });
    act(() => xhr.progresser(0.4));
    expect(screen.getByRole("progressbar", { name: "Envoi de devis.pdf" })).toHaveAttribute("aria-valuenow", "40");
    // Tant que l'envoi court, Envoyer attend et le dit.
    const envoyer = screen.getByRole("button", { name: "Envoyer" });
    expect(envoyer).toHaveAttribute("aria-disabled", "true");
    fireEvent.click(envoyer);
    expect(await screen.findByText("Attends la fin de l'envoi des fichiers.")).toBeInTheDocument();
    act(() => xhr.terminer());
    await waitFor(() => expect(screen.queryByRole("progressbar")).toBeNull());
    expect(screen.getByRole("button", { name: "Retirer devis.pdf" })).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Envoyer" }));
    await waitFor(() => expect(appels.find((a) => a.method === "POST" && a.url.endsWith("/channels/40/messages"))?.body).toEqual({ rich_body: "", files: ["signe-1"] }));
    await waitFor(() => expect(screen.queryByRole("button", { name: "Retirer devis.pdf" })).toBeNull());
  });

  it("annuler un envoi en cours l'interrompt ; un fichier de plus de 100 Mo est refusé sans partir", async () => {
    const appels = stub();
    renderPage("/messaging/channel/40");
    await screen.findByText("Les photos du verger");
    joindre([new File(["abc"], "film.mp4", { type: "video/mp4" })]);
    await waitFor(() => expect(FauxXHR.tous).toHaveLength(1));
    fireEvent.click(screen.getByRole("button", { name: "Annuler l'envoi de film.mp4" }));
    expect(FauxXHR.tous[0]!.annule).toBe(true);
    expect(screen.queryByText("film.mp4")).toBeNull();

    const lourd = new File(["x"], "enorme.zip");
    Object.defineProperty(lourd, "size", { value: 101 * 1024 * 1024 });
    joindre([lourd]);
    expect(await screen.findByText("Trop lourd : 100 Mo au plus.")).toBeInTheDocument();
    expect(appels.filter((a) => a.url.endsWith("/direct_uploads"))).toHaveLength(1);
  });

  it("glisser-déposer sur la conversation et coller une image dans le champ les joignent au message", async () => {
    const appels = stub();
    renderPage("/messaging/channel/40");
    const region = await screen.findByRole("region", { name: "Messages de Verger d'Erpent" });
    const section = region.closest("section")!;
    const transfert = { types: ["Files"], files: [new File(["a"], "photo.jpg", { type: "image/jpeg" })], dropEffect: "" };
    fireEvent.dragEnter(region, { dataTransfer: transfert });
    expect(within(section).getByText("Lâche tes fichiers ici")).toBeInTheDocument();
    fireEvent.drop(region, { dataTransfer: transfert });
    expect(within(section).queryByText("Lâche tes fichiers ici")).toBeNull();
    expect(await screen.findByText("photo.jpg")).toBeInTheDocument();

    const champ = screen.getByRole("textbox", { name: "Message à Verger d'Erpent" });
    fireEvent.paste(champ, { clipboardData: { files: [new File(["b"], "capture.png", { type: "image/png" })], getData: () => "" } });
    expect(await screen.findByText("capture.png")).toBeInTheDocument();
    await waitFor(() => expect(appels.filter((a) => a.url.endsWith("/direct_uploads"))).toHaveLength(2));
  });

  it("la note vocale : enregistrer, arrêter, réécouter, envoyer ; le micro refusé le dit", async () => {
    const appels = stub();
    const pistes = { stop: vi.fn() };
    // jsdom n'a pas d'URL d'objet : la réécoute en demande une.
    Object.assign(URL, { createObjectURL: () => "blob:note", revokeObjectURL: () => {} });
    class FauxEnregistreur {
      state = "inactive";
      mimeType = "audio/webm;codecs=opus";
      ecouteurs: Record<string, (e: { data?: Blob }) => void> = {};
      addEventListener(n: string, f: (e: { data?: Blob }) => void) {
        this.ecouteurs[n] = f;
      }
      start() {
        this.state = "recording";
      }
      stop() {
        this.state = "inactive";
        this.ecouteurs.dataavailable?.({ data: new Blob(["son"], { type: "audio/webm" }) });
        this.ecouteurs.stop?.({});
      }
    }
    vi.stubGlobal("MediaRecorder", FauxEnregistreur);
    const getUserMedia = vi.fn().mockResolvedValue({ getTracks: () => [pistes] });
    Object.defineProperty(navigator, "mediaDevices", { value: { getUserMedia }, configurable: true });
    renderPage("/messaging/channel/40");
    await screen.findByText("Les photos du verger");
    // À chaque étape, le bouton qui disparaît passe le focus au suivant.
    const micro = screen.getByRole("button", { name: "Enregistrer une note vocale" });
    micro.focus();
    fireEvent.click(micro);
    const arreter = await screen.findByRole("button", { name: "Arrêter l'enregistrement" });
    await waitFor(() => expect(arreter).toHaveFocus());
    fireEvent.click(arreter);
    expect(pistes.stop).toHaveBeenCalled();
    await attendreFocus("button", { name: "Retirer la note" });
    await waitFor(() => expect(FauxXHR.tous).toHaveLength(1));
    expect(appels.find((a) => a.url.endsWith("/direct_uploads"))?.body).toMatchObject({ filename: "voice-note.webm", content_type: "audio/webm;codecs=opus" });
    act(() => FauxXHR.tous[0]!.terminer());
    expect(await screen.findByText("Note vocale prête à partir.")).toBeInTheDocument();
    expect(screen.getByLabelText("Ta note vocale")).toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Retirer la note" })).toHaveFocus();
    fireEvent.click(screen.getByRole("button", { name: "Envoyer" }));
    await waitFor(() => expect(appels.find((a) => a.method === "POST" && a.url.endsWith("/messages"))?.body).toEqual({ rich_body: "", voice_note: "signe-1" }));

    getUserMedia.mockRejectedValueOnce(new Error("refus"));
    await waitFor(() => expect(screen.getByRole("button", { name: "Enregistrer une note vocale" })).toBeInTheDocument());
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer une note vocale" }));
    expect(await screen.findByText("Accès au micro refusé. Autorise-le dans les réglages de ton navigateur.")).toBeInTheDocument();

    // Annuler un enregistrement, ou retirer la note, rend le focus au 🎙.
    // (un vrai clic donne le focus au bouton : on le pose comme lui)
    const cliquer = (el: HTMLElement) => {
      el.focus();
      fireEvent.click(el);
    };
    cliquer(screen.getByRole("button", { name: "Enregistrer une note vocale" }));
    cliquer(await screen.findByRole("button", { name: "Annuler" }));
    await attendreFocus("button", { name: "Enregistrer une note vocale" });
    cliquer(screen.getByRole("button", { name: "Enregistrer une note vocale" }));
    cliquer(await screen.findByRole("button", { name: "Arrêter l'enregistrement" }));
    cliquer(await screen.findByRole("button", { name: "Retirer la note" }));
    await attendreFocus("button", { name: "Enregistrer une note vocale" });
    expect(await screen.findByText("Note vocale retirée du message.")).toBeInTheDocument();
    Object.defineProperty(navigator, "mediaDevices", { value: undefined, configurable: true });
  });

  it("une note dont l'envoi échoue se renvoie telle quelle avec « Réessayer », puis part", async () => {
    simulerMicro();
    const appels = stub();
    renderPage("/messaging/channel/40");
    await screen.findByText("Les photos du verger");
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer une note vocale" }));
    fireEvent.click(await screen.findByRole("button", { name: "Arrêter l'enregistrement" }));
    await waitFor(() => expect(FauxXHR.tous).toHaveLength(1));
    expect(screen.queryByRole("button", { name: "Réessayer" })).toBeNull();
    act(() => FauxXHR.tous[0]!.onerror?.());
    expect(await screen.findByText(/L'envoi de la note a échoué\. Ton enregistrement est gardé/)).toBeInTheDocument();
    expect(screen.getByLabelText("Ta note vocale")).toBeInTheDocument();

    fireEvent.click(screen.getByRole("button", { name: "Réessayer" }));
    await waitFor(() => expect(FauxXHR.tous).toHaveLength(2));
    expect(FauxXHR.tous[1]!.corps).toBe(FauxXHR.tous[0]!.corps);
    expect(screen.queryByText(/L'envoi de la note a échoué/)).toBeNull();
    act(() => FauxXHR.tous[1]!.terminer());
    expect(await screen.findByText("Note vocale prête à partir.")).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Envoyer" }));
    await waitFor(() => expect(appels.some((x) => x.method === "POST" && x.url.endsWith("/messages") && Boolean((x.body as { voice_note?: string }).voice_note))).toBe(true));
  });

  it("sans MediaRecorder, le 🎙 ne s'affiche pas ; la durée d'une note WebM se sonde avant lecture", async () => {
    stub();
    vi.stubGlobal("MediaRecorder", undefined);
    renderPage("/messaging/channel/40");
    await screen.findByText("Les photos du verger");
    expect(screen.getByRole("button", { name: "Joindre un fichier" })).toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "Enregistrer une note vocale" })).toBeNull();

    // `duration` vaut Infinity : on cherche loin, puis on revient à 0 dès que
    // la vraie durée est connue.
    const audio = document.createElement("audio");
    let duree = Infinity;
    Object.defineProperty(audio, "duration", { get: () => duree });
    let curseur = 0;
    Object.defineProperty(audio, "currentTime", { get: () => curseur, set: (v: number) => (curseur = v) });
    sonderDuree(audio);
    expect(curseur).toBe(Number.MAX_SAFE_INTEGER);
    duree = 12.4;
    audio.dispatchEvent(new Event("durationchange"));
    expect(curseur).toBe(0);
  });

  it("l'affichage : la note vocale se lit, le PDF et les fichiers se téléchargent avec leur taille", async () => {
    stub();
    renderPage("/messaging/channel/40");
    await screen.findByText("Les photos du verger");
    expect(screen.getByLabelText("Note vocale")).toHaveAttribute("src", "/rails/active_storage/blobs/9/voice-note.webm");
    const telecharger = screen.getByRole("link", { name: /plan\.pdf.*télécharger/ });
    expect(telecharger).toHaveAttribute("href", "/rails/active_storage/blobs/3/plan.pdf?disposition=attachment");
    expect(telecharger).toHaveTextContent("33 Ko");
  });

  it("la visionneuse : flèches entre les images de la conversation, focus piégé, Échap rend le focus à la vignette", async () => {
    stub();
    renderPage("/messaging/channel/40");
    const vignette = await screen.findByRole("button", { name: "Agrandir pommier.jpg" });
    vignette.focus();
    fireEvent.click(vignette);
    const boite = await trouverDialogue("pommier.jpg");
    expect(boite).toHaveAttribute("aria-modal", "true");
    expect(within(boite).getByRole("button", { name: "Fermer" })).toHaveFocus();
    // Les flèches ne passent que par les images (comme la galerie v1), et le
    // changement s'annonce.
    expect(within(boite).getByText("1 / 2")).toBeInTheDocument();
    fireEvent.keyDown(boite, { key: "ArrowRight" });
    expect(screen.getByRole("dialog", { name: "poirier.jpg" })).toBeInTheDocument();
    expect(within(boite).getByRole("status")).toHaveTextContent("2 sur 2 : poirier.jpg");
    fireEvent.keyDown(boite, { key: "ArrowRight" });
    expect(screen.getByRole("dialog", { name: "pommier.jpg" })).toBeInTheDocument();
    expect(within(boite).getByRole("link", { name: "Télécharger" })).toHaveAttribute("href", "/rails/active_storage/blobs/1/pommier.jpg?disposition=attachment");
    // Tab depuis le dernier élément revient au premier.
    const suivant = within(boite).getByRole("button", { name: "Aperçu suivant" });
    suivant.focus();
    fireEvent.keyDown(suivant, { key: "Tab" });
    expect(within(boite).getByRole("link", { name: "Télécharger" })).toHaveFocus();
    fireEvent.keyDown(boite, { key: "Escape" });
    expect(screen.queryByRole("dialog")).toBeNull();
    expect(vignette).toHaveFocus();

    // Un PDF s'ouvre seul : pas de flèches.
    fireEvent.click(screen.getByRole("button", { name: "Aperçu rapide de plan.pdf" }));
    const pdf = await trouverDialogue("plan.pdf");
    expect(within(pdf).queryByRole("button", { name: "Aperçu suivant" })).toBeNull();
    fireEvent.keyDown(pdf, { key: "Escape" });
  });

  it("le sélecteur d'emoji insère dans le message ; Échap le ferme et rend le focus", async () => {
    stub();
    renderPage("/messaging/channel/40");
    await screen.findByText("Les photos du verger");
    const bouton = screen.getByRole("button", { name: "Emoji" });
    fireEvent.click(bouton);
    const grille = screen.getByRole("dialog", { name: "Choisir un emoji" });
    expect(within(grille).getAllByRole("button")).toHaveLength(32);
    fireEvent.click(within(grille).getByRole("button", { name: "🌱" }));
    expect(screen.getByRole("textbox", { name: "Message à Verger d'Erpent" })).toHaveTextContent("🌱");
    // Le reste se cherche par son nom, comme sur Slack : le champ a le focus.
    fireEvent.click(bouton);
    const recherche = within(screen.getByRole("dialog", { name: "Choisir un emoji" })).getByRole("searchbox", { name: "Chercher un emoji" });
    expect(recherche).toHaveFocus();
    fireEvent.change(recherche, { target: { value: "sunflower" } });
    fireEvent.click(await within(screen.getByRole("dialog", { name: "Choisir un emoji" })).findByRole("button", { name: "🌻" }));
    expect(screen.getByRole("textbox", { name: "Message à Verger d'Erpent" })).toHaveTextContent("🌱🌻");
    fireEvent.click(bouton);
    fireEvent.keyDown(screen.getByRole("dialog", { name: "Choisir un emoji" }), { key: "Escape" });
    expect(screen.queryByRole("dialog", { name: "Choisir un emoji" })).toBeNull();
    expect(bouton).toHaveFocus();

    // Tab dans la grille (en portail) ne file pas en haut de la page : il
    // referme, et le focus revient sur « Emoji ».
    fireEvent.click(bouton);
    const tab = fireEvent.keyDown(within(screen.getByRole("dialog", { name: "Choisir un emoji" })).getAllByRole("button")[3]!, { key: "Tab" });
    expect(tab).toBe(false);
    expect(screen.queryByRole("dialog", { name: "Choisir un emoji" })).toBeNull();
    expect(bouton).toHaveFocus();
  });

  it("retirer un fichier : le focus va au suivant, au précédent, puis à Joindre ; et c'est annoncé", async () => {
    stub();
    renderPage("/messaging/channel/40");
    await screen.findByText("Les photos du verger");
    joindre([new File(["a"], "a.txt"), new File(["b"], "b.txt"), new File(["c"], "c.txt")]);
    await waitFor(() => expect(FauxXHR.tous).toHaveLength(3));
    act(() => FauxXHR.tous.forEach((x) => x.terminer()));
    expect(await screen.findByText("Fichiers prêts à partir.")).toBeInTheDocument();

    fireEvent.click(screen.getByRole("button", { name: "Retirer b.txt" }));
    await attendreFocus("button", { name: "Retirer c.txt" });
    expect(await screen.findByText("b.txt retiré du message.")).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Retirer c.txt" }));
    await attendreFocus("button", { name: "Retirer a.txt" });
    fireEvent.click(screen.getByRole("button", { name: "Retirer a.txt" }));
    await attendreFocus("button", { name: "Joindre un fichier" });

    joindre([new File(["d"], "d.txt")]);
    await waitFor(() => expect(FauxXHR.tous).toHaveLength(4));
    fireEvent.click(screen.getByRole("button", { name: "Annuler l'envoi de d.txt" }));
    expect(await screen.findByText("Envoi de d.txt annulé.")).toBeInTheDocument();
  });

  it("un fichier en échec bloque l'envoi et le dit ; le message ne dépasse pas 200 Mo", async () => {
    const appels = stub();
    renderPage("/messaging/channel/40");
    await screen.findByText("Les photos du verger");
    joindre([new File(["a"], "a.png", { type: "image/png" })]);
    await waitFor(() => expect(FauxXHR.tous).toHaveLength(1));
    act(() => FauxXHR.tous[0]!.onerror?.());
    expect(await screen.findByText("L'envoi a échoué. Retire-le et réessaie.")).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Envoyer" }));
    expect(await screen.findByRole("alert")).toHaveTextContent("a.png n'est pas parti. Retire-le ou réessaie.");
    expect(appels.filter((a) => a.method === "POST" && a.url.endsWith("/messages"))).toHaveLength(0);
    fireEvent.click(screen.getByRole("button", { name: "Retirer a.png" }));
    await waitFor(() => expect(screen.queryByText("a.png n'est pas parti. Retire-le ou réessaie.")).toBeNull());

    const gros = (nom: string) => {
      const f = new File(["x"], nom);
      Object.defineProperty(f, "size", { value: 90 * 1024 * 1024 });
      return f;
    };
    joindre([gros("un.zip"), gros("deux.zip"), gros("trois.zip")]);
    expect(await screen.findByText("Le message dépasserait 200 Mo.")).toBeInTheDocument();
    await waitFor(() => expect(appels.filter((a) => a.url.endsWith("/direct_uploads"))).toHaveLength(3));
  });

  it("dans le panneau d'un fil : joindre un fichier, et la réponse part dans le fil avec lui", async () => {
    const appels = stub();
    renderPage("/messaging/channel/40/thread/11");
    const panneau = await screen.findByRole("complementary", { name: "Fil" });
    const champ = await within(panneau).findByRole("textbox", { name: "Répondre dans le fil" });
    const input = panneau.querySelector<HTMLInputElement>("input[type=file]")!;
    Object.defineProperty(input, "files", { value: [new File(["abc"], "note.txt", { type: "text/plain" })], configurable: true });
    fireEvent.change(input);
    await waitFor(() => expect(FauxXHR.tous).toHaveLength(1));
    act(() => FauxXHR.tous[0]!.terminer());
    await within(panneau).findByRole("button", { name: "Retirer note.txt" });
    fireEvent.keyDown(champ, { key: "Enter" });
    await waitFor(() =>
      expect(appels.find((a) => a.method === "POST" && a.url.endsWith("/messages"))?.body).toEqual({ rich_body: "", thread_parent_id: 11, also_in_channel: true, files: ["signe-1"] }),
    );
  });
});
