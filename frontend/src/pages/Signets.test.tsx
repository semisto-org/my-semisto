import { cleanup, fireEvent, screen, waitFor, within } from "@testing-library/react";
import { afterEach, describe, expect, it, vi } from "vitest";
import type { Bookmark } from "../api/bookmarks";
import { attendreFocus } from "../test/attentes";
import { renderPage } from "../test/hubSettings";
import { repondreSommaireVide } from "../test/sommaireVide";

const signet = (id: number, title: string | null, type_label: string, project: string, lien: string | null = null): Bookmark => ({
  bookmark_id: id + 100,
  id,
  type: "Message",
  type_label,
  title,
  detail: null,
  project,
  project_id: 4,
  lien,
});

function stub(signets: Bookmark[], { refus = false, disparu = 0 } = {}) {
  const calls: { url: string; method: string }[] = [];
  let liste = [...signets];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      const method = init?.method ?? "GET";
      calls.push({ url, method });
      const ok = (b: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(b), { status: s }));
      if (url.endsWith("/me")) {
        return ok({ me: { id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member", current_hub: { id: 1, name: "Semisto Wallonie" }, hubs: [], grants: [] } });
      }
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      if (url === "/api/v1/my/bookmarks") return ok({ bookmarks: liste });
      const m = url.match(/^\/api\/v1\/my\/bookmarks\/1(\d+)$/);
      if (m && method === "DELETE") {
        if (Number(m[1]) === disparu) {
          // L'élément a disparu entre-temps : 404, et la liste relue ne l'a plus.
          liste = liste.filter((b) => b.id !== disparu);
          return ok({ error: { code: "not_found" } }, 404);
        }
        if (refus) return ok({ error: { code: "internal" } }, 500);
        liste = liste.filter((b) => b.id !== Number(m[1]));
        return ok({ bookmarked: false, id: Number(m[1]) });
      }
      return ok({});
    }),
  );
  return { calls };
}

describe("Signets", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("chaque signet mène à l'élément lui-même ; sans titre, son type le nomme", async () => {
    stub([
      signet(7, "Commander du BRF", "Message", "Jardin des Tilleuls", "/projects/4/messages/7"),
      signet(8, null, "Commentaire", "Jardin des Tilleuls"),
    ]);
    renderPage("/bookmarks");
    const lien = await screen.findByRole("link", { name: /Commander du BRF/ });
    expect(lien).toHaveAttribute("href", "/projects/4/messages/7");
    expect(lien).toHaveTextContent("Message · Jardin des Tilleuls");
    expect(screen.getByRole("link", { name: /Commentaire/ })).toHaveAttribute("href", "/ouvrir/recording/8");
    await attendreFocus("heading", { level: 1, name: "Signets" });
  });

  it("un mail dit avec qui et dans quelle boîte, et se retire sans toucher à l'élément de même numéro", async () => {
    const { calls } = stub([
      { ...signet(7, "Visite du verger", "Mail", "", "/mail/conversations/7"), bookmark_id: 108, type: "MailConversation", project: null, detail: "Odile Garnier · Wallonie" },
      signet(7, "Commander du BRF", "Message", "Pépinière"),
    ]);
    renderPage("/bookmarks");
    const lien = await screen.findByRole("link", { name: /Visite du verger/ });
    expect(lien).toHaveAttribute("href", "/mail/conversations/7");
    expect(lien).toHaveTextContent("Mail · Odile Garnier · Wallonie");
    fireEvent.change(screen.getByLabelText("Chercher dans mes signets"), { target: { value: "odile" } });
    expect(within(screen.getByTestId("signets-liste")).getAllByRole("listitem")).toHaveLength(1);
    fireEvent.change(screen.getByLabelText("Chercher dans mes signets"), { target: { value: "" } });
    fireEvent.click(screen.getByRole("button", { name: "Retirer « Visite du verger » des signets" }));
    await waitFor(() => expect(screen.queryByRole("link", { name: /Visite du verger/ })).toBeNull());
    expect(screen.getByRole("link", { name: /Commander du BRF/ })).toBeInTheDocument();
    expect(calls.filter((c) => c.method === "DELETE").map((c) => c.url)).toEqual(["/api/v1/my/bookmarks/108"]);
  });

  it("la liste se filtre en tapant, sans accents, et dit combien il en reste", async () => {
    stub([signet(7, "Commander du BRF", "Message", "Pépinière"), signet(8, "Taille des pommiers", "Tâche", "Verger"), signet(9, "Réunion", "Événement", "Pépinière")]);
    renderPage("/bookmarks");
    const filtre = await screen.findByLabelText("Chercher dans mes signets");
    fireEvent.change(filtre, { target: { value: "pepiniere" } });
    expect(within(screen.getByTestId("signets-liste")).getAllByRole("listitem")).toHaveLength(2);
    expect(filtre).toHaveAccessibleDescription("2 signets sur 3");
    fireEvent.change(filtre, { target: { value: "xyz" } });
    expect(screen.getByText("Aucun signet ne correspond à « xyz ».")).toBeInTheDocument();
  });

  it("retirer un signet l'annonce et pose le focus sur le voisin ; le dernier rend le focus au titre", async () => {
    const { calls } = stub([signet(7, "Commander du BRF", "Message", "Pépinière"), signet(8, "Taille des pommiers", "Tâche", "Verger")]);
    renderPage("/bookmarks");
    fireEvent.click(await screen.findByRole("button", { name: "Retirer « Commander du BRF » des signets" }));
    await waitFor(() => expect(screen.getByTestId("signets-annonce")).toHaveTextContent("« Commander du BRF » est retiré de tes signets."));
    await attendreFocus("link", { name: /Taille des pommiers/ });
    fireEvent.click(screen.getByRole("button", { name: "Retirer « Taille des pommiers » des signets" }));
    expect(await screen.findByTestId("signets-vide")).toBeInTheDocument();
    await attendreFocus("heading", { level: 1, name: "Signets" });
    expect(calls.filter((c) => c.method !== "GET")).toEqual([
      { url: "/api/v1/my/bookmarks/107", method: "DELETE" },
      { url: "/api/v1/my/bookmarks/108", method: "DELETE" },
    ]);
  });

  it("un retrait qui échoue le dit dans une alerte et garde le signet", async () => {
    stub([signet(7, "Commander du BRF", "Message", "Pépinière")], { refus: true });
    renderPage("/bookmarks");
    fireEvent.click(await screen.findByRole("button", { name: "Retirer « Commander du BRF » des signets" }));
    expect(await screen.findByRole("alert")).toHaveTextContent("Le signet n'a pas pu être retiré.");
    expect(screen.getByRole("link", { name: /Commander du BRF/ })).toBeInTheDocument();
  });

  it("un signet disparu (404) le dit, s'efface de la liste et pose le focus sur le voisin, jamais sur la page", async () => {
    stub([signet(7, "Commander du BRF", "Message", "Pépinière"), signet(8, "Taille des pommiers", "Tâche", "Verger"), signet(9, "Réunion", "Événement", "Pépinière")], {
      disparu: 8,
    });
    renderPage("/bookmarks");
    fireEvent.click(await screen.findByRole("button", { name: "Retirer « Commander du BRF » des signets" }));
    await waitFor(() => expect(screen.getByTestId("signets-annonce")).toHaveTextContent("est retiré de tes signets."));
    fireEvent.click(screen.getByRole("button", { name: "Retirer « Taille des pommiers » des signets" }));
    expect(await screen.findByRole("alert")).toHaveTextContent("Ce signet n'existe plus.");
    // L'annonce du retrait précédent s'efface.
    await waitFor(() => expect(screen.getByTestId("signets-annonce")).toBeEmptyDOMElement());
    await waitFor(() => expect(screen.queryByRole("link", { name: /Taille des pommiers/ })).toBeNull());
    await attendreFocus("link", { name: /Réunion/ });
    expect(document.activeElement).not.toBe(document.body);
  });

  it("deux signets, le filtre n'en montre qu'un : un 404 sur lui pose le focus sur le titre (le filtre disparaît avec le second signet)", async () => {
    stub([signet(7, "Commander du BRF", "Message", "Pépinière"), signet(8, "Taille des pommiers", "Tâche", "Verger")], { disparu: 7 });
    renderPage("/bookmarks");
    fireEvent.change(await screen.findByLabelText("Chercher dans mes signets"), { target: { value: "brf" } });
    fireEvent.click(screen.getByRole("button", { name: "Retirer « Commander du BRF » des signets" }));
    expect(await screen.findByRole("alert")).toHaveTextContent("Ce signet n'existe plus.");
    await attendreFocus("heading", { level: 1, name: "Signets" });
    expect(screen.queryByLabelText("Chercher dans mes signets")).toBeNull();
  });

  it("trois signets, le filtre n'en montre qu'un : le retirer pose le focus sur le filtre, qui reste", async () => {
    stub([signet(7, "Commander du BRF", "Message", "Pépinière"), signet(8, "Taille des pommiers", "Tâche", "Verger"), signet(9, "Réunion", "Événement", "Pépinière")]);
    renderPage("/bookmarks");
    fireEvent.change(await screen.findByLabelText("Chercher dans mes signets"), { target: { value: "brf" } });
    fireEvent.click(screen.getByRole("button", { name: "Retirer « Commander du BRF » des signets" }));
    await attendreFocus("searchbox", { name: "Chercher dans mes signets" });
  });
});
