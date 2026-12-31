import { QueryClientProvider } from "@tanstack/react-query";
import { act, cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { ProjectMessage } from "../../api/projectMessage";

// Le fil d'un élément : « Référencé dans » (jamais vers un élément illisible, le
// serveur filtre) et la note vocale d'un commentaire (v1 `shared/_voice_recorder`).

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }, { id: 3, name: "Semisto Catalunya", role: "member", default: false }],
    grants: [],
  },
};
const JULIE = { id: 2, name: "Julie Exemple" };

const DATA: ProjectMessage = {
  projet: { id: 7, name: "Forêt comestible d'Erpent", hub_id: 3, archived: false, writable: true },
  tableau: { id: 72, title: "Tableau de messages", premier: true },
  message: {
    id: 101, title: "Plantation samedi", status: "active", category: null, author: JULIE,
    created_at: "2026-11-20T10:00:00Z", body_html: "<p>On commence à 9 h.</p>", pinned: false, voice_note: null,
  },
  commentaires: [],
  boosts: [],
  subscribers: [],
  abonne: false,
  lecteurs: { seen: [], not_seen: [] },
  edit: null,
};

class FalseXHR {
  static all: FalseXHR[] = [];
  upload = { onprogress: null };
  onload: (() => void) | null = null;
  onerror: (() => void) | null = null;
  onabort: (() => void) | null = null;
  status = 0;
  open() {}
  setRequestHeader() {}
  send() {
    FalseXHR.all.push(this);
  }
  abort() {}
  finish() {
    this.status = 200;
    this.onload?.();
  }
}

type Call = { url: string; method: string; body?: Record<string, unknown> };

function stub(state: ProjectMessage) {
  const calls: Call[] = [];
  vi.stubGlobal("XMLHttpRequest", FalseXHR);
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      const method = init.method ?? "GET";
      const body = init.body ? (JSON.parse(init.body as string) as Record<string, unknown>) : undefined;
      calls.push({ url, method, body });
      const json = (body: unknown, status = 200) => Promise.resolve(new Response(JSON.stringify(body), { status }));
      if (url.endsWith("/me")) return json(ME);
      if (url.endsWith("/read")) return Promise.resolve(new Response(null, { status: 204 }));
      if (url.endsWith("/direct_uploads")) return json({ signed_id: "signe-1", upload_url: "/rails/active_storage/disk/cle-1", headers: {} }, 201);
      if (url.endsWith("/comments") && method === "POST") return json({ id: 300 }, 201);
      return json({ project_message: structuredClone(state) });
    }),
  );
  return calls;
}

function renderPage() {
  const router = createMemoryRouter(routes, { initialEntries: ["/projects/7/messages/101"] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
}

describe("Fil d'un élément : références et note vocale", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
    FalseXHR.all = [];
    Object.defineProperty(navigator, "mediaDevices", { value: undefined, configurable: true });
  });

  it("« Références » : chaque endroit qui lie l'élément, avec la phrase sur la portée", async () => {
    stub({ ...DATA, references: [{ id: 555, titre: "Liste de courses", genre: "Tâche", projet: "Verger partagé" }] });
    renderPage();
    const section = await screen.findByRole("region", { name: "Références" });
    const link = within(section).getByRole("link", { name: "« Liste de courses »" });
    expect(link).toHaveAttribute("href", "/open/recording/555");
    expect(section).toHaveTextContent("Tâche · Verger partagé");
    expect(section).toHaveTextContent("Tu ne vois que les références venant de projets auxquels tu as accès.");
  });

  it("sans référence visible, la section ne s'affiche pas", async () => {
    stub({ ...DATA, references: [] });
    renderPage();
    await screen.findByRole("heading", { level: 1, name: "Plantation samedi" });
    expect(screen.queryByRole("region", { name: "Références" })).toBeNull();
  });

  it("une note vocale enregistrée part seule, avec son signed_id, sans texte", async () => {
    const calls = stub(DATA);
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
    Object.defineProperty(navigator, "mediaDevices", { value: { getUserMedia: vi.fn().mockResolvedValue({ getTracks: () => [{ stop: vi.fn() }] }) }, configurable: true });
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Enregistrer une note vocale" }));
    fireEvent.click(await screen.findByRole("button", { name: "Arrêter l'enregistrement" }));
    await waitFor(() => expect(FalseXHR.all).toHaveLength(1));
    // Tant que la note part, publier attend et le dit.
    fireEvent.click(screen.getByRole("button", { name: "Commenter" }));
    expect(await screen.findByText("Attends la fin de l'envoi de la note vocale.")).toBeInTheDocument();
    act(() => FalseXHR.all[0]!.finish());
    await screen.findByLabelText("Ta note vocale");
    fireEvent.click(screen.getByRole("button", { name: "Commenter" }));
    await waitFor(() => expect(calls.find((a) => a.method === "POST" && a.url.endsWith("/recordings/101/comments"))).toBeTruthy());
    const post = calls.find((a) => a.url.endsWith("/recordings/101/comments"))!;
    expect(post.body).toMatchObject({ voice_note: "signe-1" });
    expect(post.body?.body).toBe("");
  });

  it("sans texte ni note, le champ est signalé", async () => {
    const calls = stub(DATA);
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Commenter" }));
    expect(await screen.findByText("Écris ton commentaire ou enregistre une note vocale avant de le publier.")).toBeInTheDocument();
    expect(calls.some((a) => a.url.endsWith("/comments"))).toBe(false);
  });
});
