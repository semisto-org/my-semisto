import { QueryClientProvider } from "@tanstack/react-query";
import { act, cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { Pane, DiscussionThread, FileItem, Message } from "../../api/messaging";
import { sonderDuration, VoiceNoteReader } from "./Records";
import { waitFocus, findDialog } from "../../test/waitFor";
import { simulateMicrophone } from "../../test/voiceNote";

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
const TABLE_OF_CONTENTS = {
  hub: { id: 1, name: "Semisto Wallonie" }, unread: [], favorites: [], qg: null, sections: [], directs: [],
  no_channel: false, no_direct_message: false, guards_to_process: 0, unread_threads: null,
};
const JULIE = { id: 2, name: "Julie Exemple" };

const file = (id: number, name: string, kind: FileItem["kind"], extra: Partial<FileItem> = {}): FileItem => ({
  id, name: name, type: kind === "image" ? "image/jpeg" : "application/pdf", size: 34_000, kind: kind,
  url: `/rails/active_storage/blobs/${id}/${name}?disposition=inline`, download: `/rails/active_storage/blobs/${id}/${name}?disposition=attachment`, ...extra,
});
const msg = (id: number, body: string, extra: Partial<Message> = {}): Message => ({
  id, body: body, body_html: body ? `<p>${body}</p>` : null, edit_body: null, author: JULIE, mine: false, created_at: `2026-12-01T10:${String(id).padStart(2, "0")}:00Z`,
  replies: 0, thread_of: null, root_thread_id: null, last_responders: [], last_answer_at: null, guard_id: null, files: [], voice_note: null,
  boosts: [], reply_to: null, editable: false, destroyable: false, previews: [], preview_hideable: false, ...extra,
});
const CONVERSATION = { location: "canal" as const, id: 40, name: "Verger d'Erpent", project: { id: 4, name: "Verger d'Erpent" }, archive: false, read_only: false, mute: false};
const CHANNEL: Pane = {
  conversation: CONVERSATION,
  messages: [
    msg(11, "Les photos du verger", { files: [file(1, "pommier.jpg", "image"), file(2, "poirier.jpg", "image")] }),
    msg(12, "", { files: [file(3, "plan.pdf", "pdf")], voice_note: { url: "/rails/active_storage/blobs/9/voice-note.webm", type: "audio/webm", size: 9000 } }),
  ],
  older: false,
  boundary_id: null,
};
const DISCUSSION: DiscussionThread = { conversation: CONVERSATION, root: CHANNEL.messages[0]!, replies: [], tracked: true, concerned: false };

// Le PUT des octets : un XMLHttpRequest que le test fait aboutir.
class FalseXHR {
  static all: FalseXHR[] = [];
  upload: { onprogress: ((e: { lengthComputable: boolean; loaded: number; total: number }) => void) | null } = { onprogress: null };
  onload: (() => void) | null = null;
  onerror: (() => void) | null = null;
  onabort: (() => void) | null = null;
  status = 0;
  url = "";
  headers: Record<string, string> = {};
  body: unknown = null;
  canceled = false;
  open(_m: string, url: string) {
    this.url = url;
  }
  setRequestHeader(n: string, v: string) {
    this.headers[n] = v;
  }
  send(body: unknown) {
    this.body = body;
    FalseXHR.all.push(this);
  }
  abort() {
    this.canceled = true;
    this.onabort?.();
  }
  progress(fraction: number) {
    this.upload.onprogress?.({ lengthComputable: true, loaded: fraction * 100, total: 100 });
  }
  finish() {
    this.status = 204;
    this.onload?.();
  }
}

type Call = { url: string; method: string; body: Record<string, unknown> | undefined };

function stub() {
  const calls: Call[] = [];
  let n = 0;
  vi.stubGlobal("XMLHttpRequest", FalseXHR);
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      const method = init.method ?? "GET";
      const body = init.body ? JSON.parse(String(init.body)) : undefined;
      calls.push({ url, method, body });
      const ok = (body: unknown, status = 200) => Promise.resolve(new Response(JSON.stringify(body), { status }));
      if (url.endsWith("/me")) return ok(ME);
      if (url.endsWith("/my/messaging")) return ok({ messaging: TABLE_OF_CONTENTS });
      if (url.endsWith("/read")) return Promise.resolve(new Response(null, { status: 204 }));
      if (url.endsWith("/direct_uploads")) {
        n += 1;
        return ok({ signed_id: `signe-${n}`, upload_url: `/rails/active_storage/disk/cle-${n}`, headers: { "Content-Type": body.content_type ?? "" } }, 201);
      }
      if (url.endsWith("/messages") && method === "POST") return ok({ message: msg(30, "") }, 201);
      if (url.includes("/threads/")) return ok(structuredClone(DISCUSSION));
      return ok(structuredClone(CHANNEL));
    }),
  );
  return calls;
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

const attach = (files: File[]) => {
  const field = document.querySelector<HTMLInputElement>("form input[type=file]")!;
  Object.defineProperty(field, "files", { value: files, configurable: true });
  fireEvent.change(field);
};

describe("Messagerie : fichiers et notes vocales", () => {
  beforeEach(() => {
    window.localStorage.clear();
    FalseXHR.all = [];
  });
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("Joindre : l'envoi direct (checksum, PUT), la progression, puis le message part avec ses fichiers seuls", async () => {
    const calls = stub();
    renderPage("/messaging/channel/40");
    await screen.findByText("Les photos du verger");
    expect(screen.getByRole("button", { name: "Joindre un fichier" })).toBeInTheDocument();
    attach([new File(["abc"], "devis.pdf", { type: "application/pdf" })]);
    await waitFor(() => expect(calls.find((a) => a.url.endsWith("/direct_uploads"))?.body).toEqual({ filename: "devis.pdf", byte_size: 3, checksum: "kAFQmDzST7DWlj99KOF/cg==", content_type: "application/pdf" }));
    await waitFor(() => expect(FalseXHR.all).toHaveLength(1));
    const xhr = FalseXHR.all[0]!;
    expect(xhr.url).toBe("/rails/active_storage/disk/cle-1");
    expect(xhr.headers).toEqual({ "Content-Type": "application/pdf" });
    act(() => xhr.progress(0.4));
    expect(screen.getByRole("progressbar", { name: "Envoi de devis.pdf" })).toHaveAttribute("aria-valuenow", "40");
    // Tant que l'envoi court, Envoyer attend et le dit.
    const send = screen.getByRole("button", { name: "Envoyer" });
    expect(send).toHaveAttribute("aria-disabled", "true");
    fireEvent.click(send);
    expect(await screen.findByText("Attends la fin de l'envoi des fichiers.")).toBeInTheDocument();
    act(() => xhr.finish());
    await waitFor(() => expect(screen.queryByRole("progressbar")).toBeNull());
    expect(screen.getByRole("button", { name: "Retirer devis.pdf" })).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Envoyer" }));
    await waitFor(() => expect(calls.find((a) => a.method === "POST" && a.url.endsWith("/channels/40/messages"))?.body).toEqual({ rich_body: "", files: ["signe-1"] }));
    await waitFor(() => expect(screen.queryByRole("button", { name: "Retirer devis.pdf" })).toBeNull());
  });

  it("annuler un envoi en cours l'interrompt ; un fichier de plus de 100 Mo est refusé sans partir", async () => {
    const calls = stub();
    renderPage("/messaging/channel/40");
    await screen.findByText("Les photos du verger");
    attach([new File(["abc"], "film.mp4", { type: "video/mp4" })]);
    await waitFor(() => expect(FalseXHR.all).toHaveLength(1));
    fireEvent.click(screen.getByRole("button", { name: "Annuler l'envoi de film.mp4" }));
    expect(FalseXHR.all[0]!.canceled).toBe(true);
    expect(screen.queryByText("film.mp4")).toBeNull();

    const heavy = new File(["x"], "enorme.zip");
    Object.defineProperty(heavy, "size", { value: 101 * 1024 * 1024 });
    attach([heavy]);
    expect(await screen.findByText("Trop lourd : 100 Mo au plus.")).toBeInTheDocument();
    expect(calls.filter((a) => a.url.endsWith("/direct_uploads"))).toHaveLength(1);
  });

  it("glisser-déposer sur la conversation et coller une image dans le champ les joignent au message", async () => {
    const calls = stub();
    renderPage("/messaging/channel/40");
    const region = await screen.findByRole("region", { name: "Messages de Verger d'Erpent" });
    const section = region.closest("section")!;
    const transfer = { types: ["Files"], files: [new File(["a"], "photo.jpg", { type: "image/jpeg" })], dropEffect: "" };
    fireEvent.dragEnter(region, { dataTransfer: transfer });
    expect(within(section).getByText("Lâche tes fichiers ici")).toBeInTheDocument();
    fireEvent.drop(region, { dataTransfer: transfer });
    expect(within(section).queryByText("Lâche tes fichiers ici")).toBeNull();
    expect(await screen.findByText("photo.jpg")).toBeInTheDocument();

    const field = screen.getByRole("textbox", { name: "Message à Verger d'Erpent" });
    fireEvent.paste(field, { clipboardData: { files: [new File(["b"], "capture.png", { type: "image/png" })], getData: () => "" } });
    expect(await screen.findByText("capture.png")).toBeInTheDocument();
    await waitFor(() => expect(calls.filter((a) => a.url.endsWith("/direct_uploads"))).toHaveLength(2));
  });

  it("la note vocale : enregistrer, arrêter, réécouter, envoyer ; le micro refusé le dit", async () => {
    const calls = stub();
    const tracks = { stop: vi.fn() };
    // jsdom n'a pas d'URL d'objet : la réécoute en demande une.
    Object.assign(URL, { createObjectURL: () => "blob:note", revokeObjectURL: () => {} });
    class FalseRecorder {
      state = "inactive";
      mimeType = "audio/webm;codecs=opus";
      listeners: Record<string, (e: { data?: Blob }) => void> = {};
      addEventListener(n: string, f: (e: { data?: Blob }) => void) {
        this.listeners[n] = f;
      }
      start() {
        this.state = "recording";
      }
      stop() {
        this.state = "inactive";
        this.listeners.dataavailable?.({ data: new Blob(["son"], { type: "audio/webm" }) });
        this.listeners.stop?.({});
      }
    }
    vi.stubGlobal("MediaRecorder", FalseRecorder);
    const getUserMedia = vi.fn().mockResolvedValue({ getTracks: () => [tracks] });
    Object.defineProperty(navigator, "mediaDevices", { value: { getUserMedia }, configurable: true });
    renderPage("/messaging/channel/40");
    await screen.findByText("Les photos du verger");
    // À chaque étape, le bouton qui disparaît passe le focus au suivant.
    const microphone = screen.getByRole("button", { name: "Enregistrer une note vocale" });
    microphone.focus();
    fireEvent.click(microphone);
    const stop = await screen.findByRole("button", { name: "Arrêter l'enregistrement" });
    await waitFor(() => expect(stop).toHaveFocus());
    fireEvent.click(stop);
    expect(tracks.stop).toHaveBeenCalled();
    await waitFocus("button", { name: "Retirer la note" });
    await waitFor(() => expect(FalseXHR.all).toHaveLength(1));
    expect(calls.find((a) => a.url.endsWith("/direct_uploads"))?.body).toMatchObject({ filename: "voice-note.webm", content_type: "audio/webm;codecs=opus" });
    act(() => FalseXHR.all[0]!.finish());
    expect(await screen.findByText("Note vocale prête à partir.")).toBeInTheDocument();
    expect(screen.getByLabelText("Ta note vocale")).toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Retirer la note" })).toHaveFocus();
    fireEvent.click(screen.getByRole("button", { name: "Envoyer" }));
    await waitFor(() => expect(calls.find((a) => a.method === "POST" && a.url.endsWith("/messages"))?.body).toEqual({ rich_body: "", voice_note: "signe-1" }));

    getUserMedia.mockRejectedValueOnce(new Error("refus"));
    await waitFor(() => expect(screen.getByRole("button", { name: "Enregistrer une note vocale" })).toBeInTheDocument());
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer une note vocale" }));
    expect(await screen.findByText("Accès au micro refusé. Autorise-le dans les réglages de ton navigateur.")).toBeInTheDocument();

    // Annuler un enregistrement, ou retirer la note, rend le focus au 🎙.
    // (un vrai clic donne le focus au bouton : on le pose comme lui)
    const click = (el: HTMLElement) => {
      el.focus();
      fireEvent.click(el);
    };
    click(screen.getByRole("button", { name: "Enregistrer une note vocale" }));
    click(await screen.findByRole("button", { name: "Annuler" }));
    await waitFocus("button", { name: "Enregistrer une note vocale" });
    click(screen.getByRole("button", { name: "Enregistrer une note vocale" }));
    click(await screen.findByRole("button", { name: "Arrêter l'enregistrement" }));
    click(await screen.findByRole("button", { name: "Retirer la note" }));
    await waitFocus("button", { name: "Enregistrer une note vocale" });
    expect(await screen.findByText("Note vocale retirée du message.")).toBeInTheDocument();
    Object.defineProperty(navigator, "mediaDevices", { value: undefined, configurable: true });
  });

  it("une note dont l'envoi échoue se renvoie telle quelle avec « Réessayer », puis part", async () => {
    simulateMicrophone();
    const calls = stub();
    renderPage("/messaging/channel/40");
    await screen.findByText("Les photos du verger");
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer une note vocale" }));
    fireEvent.click(await screen.findByRole("button", { name: "Arrêter l'enregistrement" }));
    await waitFor(() => expect(FalseXHR.all).toHaveLength(1));
    expect(screen.queryByRole("button", { name: "Réessayer" })).toBeNull();
    act(() => FalseXHR.all[0]!.onerror?.());
    expect(await screen.findByText(/L'envoi de la note a échoué\. Ton enregistrement est gardé/)).toBeInTheDocument();
    expect(screen.getByLabelText("Ta note vocale")).toBeInTheDocument();

    fireEvent.click(screen.getByRole("button", { name: "Réessayer" }));
    await waitFor(() => expect(FalseXHR.all).toHaveLength(2));
    expect(FalseXHR.all[1]!.body).toBe(FalseXHR.all[0]!.body);
    expect(screen.queryByText(/L'envoi de la note a échoué/)).toBeNull();
    act(() => FalseXHR.all[1]!.finish());
    expect(await screen.findByText("Note vocale prête à partir.")).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Envoyer" }));
    await waitFor(() => expect(calls.some((x) => x.method === "POST" && x.url.endsWith("/messages") && Boolean((x.body as { voice_note?: string }).voice_note))).toBe(true));
  });

  it("une note sans un son ne part pas : elle le dit et rend le 🎙 ; une note vide déjà envoyée le dit aussi", async () => {
    const calls = stub();
    simulateMicrophone();
    vi.stubGlobal(
      "OfflineAudioContext",
      class {
        decodeAudioData() {
          return Promise.reject(new Error("EncodingError"));
        }
      },
    );
    renderPage("/messaging/channel/40");
    fireEvent.click(await screen.findByRole("button", { name: "Enregistrer une note vocale" }));
    fireEvent.click(await screen.findByRole("button", { name: "Arrêter l'enregistrement" }));
    expect(await screen.findByText(/L'enregistrement est vide ou trop court/)).toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Enregistrer une note vocale" })).toBeInTheDocument();
    expect(calls.some((c) => c.url.endsWith("/direct_uploads"))).toBe(false);

    const { unmount } = render(<VoiceNoteReader note={{ url: "/vide.webm", type: "video/webm", size: 110 }} />);
    fireEvent.error(document.querySelector('audio[src="/vide.webm"]')!);
    expect(screen.getByText(/Cette note vocale est vide/)).toBeInTheDocument();
    unmount();
    render(<VoiceNoteReader note={{ url: "/longue.webm", type: "video/webm", size: 90000 }} />);
    fireEvent.error(document.querySelector('audio[src="/longue.webm"]')!);
    expect(screen.getByRole("link", { name: "Télécharger la note" })).toHaveAttribute("href", "/longue.webm");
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
    let duration = Infinity;
    Object.defineProperty(audio, "duration", { get: () => duration });
    let cursor = 0;
    Object.defineProperty(audio, "currentTime", { get: () => cursor, set: (v: number) => (cursor = v) });
    sonderDuration(audio);
    expect(cursor).toBe(Number.MAX_SAFE_INTEGER);
    duration = 12.4;
    audio.dispatchEvent(new Event("durationchange"));
    expect(cursor).toBe(0);
  });

  it("l'affichage : la note vocale se lit, le PDF et les fichiers se téléchargent avec leur taille", async () => {
    stub();
    renderPage("/messaging/channel/40");
    await screen.findByText("Les photos du verger");
    expect(screen.getByLabelText("Note vocale")).toHaveAttribute("src", "/rails/active_storage/blobs/9/voice-note.webm");
    const download = screen.getByRole("link", { name: /plan\.pdf.*télécharger/ });
    expect(download).toHaveAttribute("href", "/rails/active_storage/blobs/3/plan.pdf?disposition=attachment");
    expect(download).toHaveTextContent("33 Ko");
  });

  it("la visionneuse : flèches entre les images de la conversation, focus piégé, Échap rend le focus à la vignette", async () => {
    stub();
    renderPage("/messaging/channel/40");
    const thumbnail = await screen.findByRole("button", { name: "Agrandir pommier.jpg" });
    thumbnail.focus();
    fireEvent.click(thumbnail);
    const box = await findDialog("pommier.jpg");
    expect(box).toHaveAttribute("aria-modal", "true");
    expect(within(box).getByRole("button", { name: "Fermer" })).toHaveFocus();
    // Les flèches ne passent que par les images (comme la galerie v1), et le
    // changement s'annonce.
    expect(within(box).getByText("1 / 2")).toBeInTheDocument();
    fireEvent.keyDown(box, { key: "ArrowRight" });
    expect(screen.getByRole("dialog", { name: "poirier.jpg" })).toBeInTheDocument();
    expect(within(box).getByRole("status")).toHaveTextContent("2 sur 2 : poirier.jpg");
    fireEvent.keyDown(box, { key: "ArrowRight" });
    expect(screen.getByRole("dialog", { name: "pommier.jpg" })).toBeInTheDocument();
    expect(within(box).getByRole("link", { name: "Télécharger" })).toHaveAttribute("href", "/rails/active_storage/blobs/1/pommier.jpg?disposition=attachment");
    // Tab depuis le dernier élément revient au premier.
    const next = within(box).getByRole("button", { name: "Aperçu suivant" });
    next.focus();
    fireEvent.keyDown(next, { key: "Tab" });
    expect(within(box).getByRole("link", { name: "Télécharger" })).toHaveFocus();
    fireEvent.keyDown(box, { key: "Escape" });
    expect(screen.queryByRole("dialog")).toBeNull();
    expect(thumbnail).toHaveFocus();

    // Un PDF s'ouvre seul : pas de flèches.
    fireEvent.click(screen.getByRole("button", { name: "Aperçu rapide de plan.pdf" }));
    const pdf = await findDialog("plan.pdf");
    expect(within(pdf).queryByRole("button", { name: "Aperçu suivant" })).toBeNull();
    fireEvent.keyDown(pdf, { key: "Escape" });
  });

  it("le sélecteur d'emoji insère dans le message ; Échap le ferme et rend le focus", async () => {
    stub();
    renderPage("/messaging/channel/40");
    await screen.findByText("Les photos du verger");
    const button = screen.getByRole("button", { name: "Emoji" });
    fireEvent.click(button);
    const grid = screen.getByRole("dialog", { name: "Choisir un emoji" });
    expect(within(grid).getAllByRole("button")).toHaveLength(32);
    fireEvent.click(within(grid).getByRole("button", { name: "🌱" }));
    expect(screen.getByRole("textbox", { name: "Message à Verger d'Erpent" })).toHaveTextContent("🌱");
    // Le reste se cherche par son nom, comme sur Slack : le champ a le focus.
    fireEvent.click(button);
    const search = within(screen.getByRole("dialog", { name: "Choisir un emoji" })).getByRole("searchbox", { name: "Chercher un emoji" });
    expect(search).toHaveFocus();
    fireEvent.change(search, { target: { value: "sunflower" } });
    fireEvent.click(await within(screen.getByRole("dialog", { name: "Choisir un emoji" })).findByRole("button", { name: "🌻" }));
    expect(screen.getByRole("textbox", { name: "Message à Verger d'Erpent" })).toHaveTextContent("🌱🌻");
    fireEvent.click(button);
    fireEvent.keyDown(screen.getByRole("dialog", { name: "Choisir un emoji" }), { key: "Escape" });
    expect(screen.queryByRole("dialog", { name: "Choisir un emoji" })).toBeNull();
    expect(button).toHaveFocus();

    // Tab dans la grille (en portail) ne file pas en haut de la page : il
    // referme, et le focus revient sur « Emoji ».
    fireEvent.click(button);
    const tab = fireEvent.keyDown(within(screen.getByRole("dialog", { name: "Choisir un emoji" })).getAllByRole("button")[3]!, { key: "Tab" });
    expect(tab).toBe(false);
    expect(screen.queryByRole("dialog", { name: "Choisir un emoji" })).toBeNull();
    expect(button).toHaveFocus();
  });

  it("retirer un fichier : le focus va au suivant, au précédent, puis à Joindre ; et c'est annoncé", async () => {
    stub();
    renderPage("/messaging/channel/40");
    await screen.findByText("Les photos du verger");
    attach([new File(["a"], "a.txt"), new File(["b"], "b.txt"), new File(["c"], "c.txt")]);
    await waitFor(() => expect(FalseXHR.all).toHaveLength(3));
    act(() => FalseXHR.all.forEach((x) => x.finish()));
    expect(await screen.findByText("Fichiers prêts à partir.")).toBeInTheDocument();

    fireEvent.click(screen.getByRole("button", { name: "Retirer b.txt" }));
    await waitFocus("button", { name: "Retirer c.txt" });
    expect(await screen.findByText("b.txt retiré du message.")).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Retirer c.txt" }));
    await waitFocus("button", { name: "Retirer a.txt" });
    fireEvent.click(screen.getByRole("button", { name: "Retirer a.txt" }));
    await waitFocus("button", { name: "Joindre un fichier" });

    attach([new File(["d"], "d.txt")]);
    await waitFor(() => expect(FalseXHR.all).toHaveLength(4));
    fireEvent.click(screen.getByRole("button", { name: "Annuler l'envoi de d.txt" }));
    expect(await screen.findByText("Envoi de d.txt annulé.")).toBeInTheDocument();
  });

  it("un fichier en échec bloque l'envoi et le dit ; le message ne dépasse pas 200 Mo", async () => {
    const calls = stub();
    renderPage("/messaging/channel/40");
    await screen.findByText("Les photos du verger");
    attach([new File(["a"], "a.png", { type: "image/png" })]);
    await waitFor(() => expect(FalseXHR.all).toHaveLength(1));
    act(() => FalseXHR.all[0]!.onerror?.());
    expect(await screen.findByText("L'envoi a échoué. Retire-le et réessaie.")).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Envoyer" }));
    expect(await screen.findByRole("alert")).toHaveTextContent("a.png n'est pas parti. Retire-le ou réessaie.");
    expect(calls.filter((a) => a.method === "POST" && a.url.endsWith("/messages"))).toHaveLength(0);
    fireEvent.click(screen.getByRole("button", { name: "Retirer a.png" }));
    await waitFor(() => expect(screen.queryByText("a.png n'est pas parti. Retire-le ou réessaie.")).toBeNull());

    const big = (name: string) => {
      const f = new File(["x"], name);
      Object.defineProperty(f, "size", { value: 90 * 1024 * 1024 });
      return f;
    };
    attach([big("un.zip"), big("deux.zip"), big("trois.zip")]);
    expect(await screen.findByText("Le message dépasserait 200 Mo.")).toBeInTheDocument();
    await waitFor(() => expect(calls.filter((a) => a.url.endsWith("/direct_uploads"))).toHaveLength(3));
  });

  it("dans le panneau d'un fil : joindre un fichier, et la réponse part dans le fil avec lui", async () => {
    const calls = stub();
    renderPage("/messaging/channel/40/thread/11");
    const panel = await screen.findByRole("complementary", { name: "Fil" });
    const field = await within(panel).findByRole("textbox", { name: "Répondre dans le fil" });
    const input = panel.querySelector<HTMLInputElement>("input[type=file]")!;
    Object.defineProperty(input, "files", { value: [new File(["abc"], "note.txt", { type: "text/plain" })], configurable: true });
    fireEvent.change(input);
    await waitFor(() => expect(FalseXHR.all).toHaveLength(1));
    act(() => FalseXHR.all[0]!.finish());
    await within(panel).findByRole("button", { name: "Retirer note.txt" });
    fireEvent.keyDown(field, { key: "Enter" });
    await waitFor(() =>
      expect(calls.find((a) => a.method === "POST" && a.url.endsWith("/messages"))?.body).toEqual({ rich_body: "", thread_parent_id: 11, also_in_channel: true, files: ["signe-1"] }),
    );
  });
});
