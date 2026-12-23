import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient } from "../app/App";
import type { LigneNotif, PourToi } from "../api/myNotifications";
import { ContenuPourToi } from "./PourToi";

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
  },
};

const il_y_a_deux_jours = new Date(Date.now() - 2 * 86_400_000).toISOString();

const ligne = (id: number, title: string, extra: Partial<LigneNotif> = {}): LigneNotif => ({
  ids: [id], kind: "mention", phrase: "t'a mentionné dans",  complement: null, acteurs: ["Julie"], acteurs_total: 1, title,
  recording_id: 100 + id, project: "Verger", hub_id: 1, created_at: il_y_a_deux_jours, count: 1, ...extra,
});

const DONNEES: PourToi = {
  hubs: [{ id: 1, name: "Semisto Wallonie" }, { id: 2, name: "Semisto Catalunya" }],
  a_toi: [
    ligne(1, "Tailler les pommiers"),
    ligne(2, "Commander les plants", { kind: "comment", phrase: "ont commenté", acteurs: ["Julie", "Tom", "Zoé"], acteurs_total: 5, ids: [2, 3, 4], count: 3, hub_id: 2 }),
  ],
  du_nouveau: [ligne(5, "Semer", { kind: "todo_completed", phrase: "a terminé la tâche" })],
};

function stub(initial: PourToi | null = DONNEES, lectureEchoue = false) {
  let etat = initial && structuredClone(initial);
  const appels: { url: string; body: unknown; keepalive: boolean }[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      if (url.endsWith("/me")) return Promise.resolve(new Response(JSON.stringify(ME), { status: 200 }));
      if (url.endsWith("/my/notifications/read")) {
        const body = JSON.parse(String(init.body ?? "{}")) as { ids?: number[] };
        appels.push({ url, body, keepalive: !!init.keepalive });
        if (lectureEchoue) return Promise.resolve(new Response("{}", { status: 500 }));
        if (etat) {
          const lus = (l: LigneNotif) => (body.ids ? l.ids.some((i) => body.ids!.includes(i)) : false);
          etat = { ...etat, a_toi: etat.a_toi.filter((l) => !lus(l)), du_nouveau: body.ids ? etat.du_nouveau.filter((l) => !lus(l)) : [] };
        }
        return Promise.resolve(new Response(JSON.stringify({ marked_read: 1 }), { status: 200 }));
      }
      if (!etat) return Promise.resolve(new Response("{}", { status: 500 }));
      return Promise.resolve(new Response(JSON.stringify({ my_notifications: etat }), { status: 200 }));
    }),
  );
  return appels;
}

function renderContenu() {
  const router = createMemoryRouter([{ path: "/", element: <ContenuPourToi /> }], { initialEntries: ["/"] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
}

describe("Pour toi (contenu du panneau)", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("deux blocs : à toi de jouer (avec Fait), du nouveau (sans)", async () => {
    stub();
    renderContenu();
    const aToi = await screen.findByRole("region", { name: "À toi de jouer" });
    const lien = within(aToi).getByRole("link", { name: /Julie t'a mentionné dans «\sTailler les pommiers\s»/ });
    expect(lien).toHaveAttribute("href", "/ouvrir/recording/101");
    expect(within(aToi).getByRole("link", { name: /Julie, Tom, Zoé et 2 autres ont commenté «\sCommander les plants\s»/ })).toBeInTheDocument();
    expect(within(aToi).getByText("3 notifications")).toBeInTheDocument();
    expect(within(aToi).getByText("Semisto Catalunya")).toBeInTheDocument();
    const nouveau = screen.getByRole("region", { name: "Du nouveau" });
    expect(within(nouveau).getByRole("link", { name: /a terminé la tâche «\sSemer\s»/ })).toBeInTheDocument();
    expect(within(nouveau).queryByRole("button", { name: /^Fait/ })).not.toBeInTheDocument();
  });

  it("a line about an email opens its conversation, on the comment when it speaks of one", async () => {
    stub({ ...DONNEES, du_nouveau: [], a_toi: [ligne(1, "La cour", { recording_id: null, mail_conversation_id: 7 }), ligne(2, "Le verger", { recording_id: null, mail_conversation_id: 8, kind: "mail_message" })] });
    renderContenu();
    expect(await screen.findByRole("link", { name: /La cour/ })).toHaveAttribute("href", "/ouvrir/mail/7?to=comments");
    expect(screen.getByRole("link", { name: /Le verger/ })).toHaveAttribute("href", "/ouvrir/mail/8");
  });

  it("Fait marque toute la ligne et passe le focus au suivant", async () => {
    const appels = stub();
    renderContenu();
    fireEvent.click(await screen.findByRole("button", { name: "Fait : Tailler les pommiers" }));
    await waitFor(() => expect(appels.some((a) => JSON.stringify(a.body) === JSON.stringify({ ids: [1] }))).toBe(true));
    await waitFor(() => expect(screen.queryByRole("link", { name: /Tailler les pommiers/ })).not.toBeInTheDocument());
    await waitFor(() => expect(document.activeElement).toBe(screen.getByRole("button", { name: "Fait : Commander les plants" })));
    expect(screen.getByRole("status")).toHaveTextContent("Tailler les pommiers : fait.");
  });

  it("si Fait échoue, la ligne reste et le focus aussi", async () => {
    stub(DONNEES, true);
    renderContenu();
    const bouton = await screen.findByRole("button", { name: "Fait : Tailler les pommiers" });
    bouton.focus();
    fireEvent.click(bouton);
    await waitFor(() => expect(screen.getByRole("status")).toHaveTextContent("Impossible de marquer cette ligne comme faite."));
    expect(document.activeElement).toBe(screen.getByRole("button", { name: "Fait : Tailler les pommiers" }));
  });

  it("le complément suit le titre", async () => {
    stub({ ...DONNEES, du_nouveau: [ligne(9, "Atelier taille", { kind: "cancelled", phrase: "a annulé", complement: "(pluie annoncée)" })] });
    renderContenu();
    expect(await screen.findByRole("link", { name: /a annulé «\sAtelier taille\s» \(pluie annoncée\)/ })).toBeInTheDocument();
  });

  it("ouvrir une ligne de nouveau la marque lue, même en quittant la page", async () => {
    const appels = stub();
    renderContenu();
    const lien = await screen.findByRole("link", { name: /«\sSemer\s»/ });
    lien.addEventListener("click", (e) => e.preventDefault());
    fireEvent.click(lien);
    await waitFor(() => expect(appels).toContainEqual({ url: "/api/v1/my/notifications/read", body: { ids: [5] }, keepalive: true }));
  });

  it("Tout vu vide du nouveau, sans toucher à ce qui attend", async () => {
    const appels = stub();
    renderContenu();
    fireEvent.click(await screen.findByRole("button", { name: "Tout vu" }));
    await waitFor(() => expect(screen.getByText("Rien de neuf cette semaine.")).toBeInTheDocument());
    expect(appels.at(-1)?.body).toEqual({});
    expect(screen.getByText(/Tailler les pommiers/)).toBeInTheDocument();
  });

  it("rien qui attend, rien de neuf", async () => {
    stub({ hubs: [{ id: 1, name: "Semisto Wallonie" }], a_toi: [], du_nouveau: [] });
    renderContenu();
    expect(await screen.findByText("Rien ne t'attend.")).toBeInTheDocument();
    expect(screen.getByText("Rien de neuf cette semaine.")).toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "Tout vu" })).not.toBeInTheDocument();
  });

  it("dit quand rien ne charge", async () => {
    stub(null);
    renderContenu();
    expect(await screen.findByText("Impossible de charger tes notifications.", {}, { timeout: 5000 })).toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Réessayer" })).toBeInTheDocument();
  });
});
