import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { PollList, Poll } from "../../api/polls";
import { answerEmptyTableOfContents } from "../../test/emptyTableOfContents";

const me = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
  },
};

const LIST: PollList = {
  compte: "2 sondages",
  sous_titre: "Trouver une date ou recueillir des avis : un lien ouvert, auquel tout le monde peut répondre, avec ou sans compte.",
  actions: { nouveau: "/app/tools/polls/new", outils: "/app/tools" },
  sondages: [
    { id: 7, titre: "Journée de greffe", sorte: "dates", sorte_libelle: "Trouver une date", ouvert: true, etat_libelle: "Ouvert",
      lignes_libelle: "2 dates", jusqu_au: "jusqu'au 12 déc.", reponses: 2, reponses_libelle: "2 réponses", url: "/app/tools/polls/7" },
    { id: 8, titre: "Ton avis sur la saison", sorte: "questions", sorte_libelle: "Réponses libres", ouvert: false, etat_libelle: "Clôturé",
      lignes_libelle: "1 question", jusqu_au: null, reponses: 0, reponses_libelle: "Aucune réponse", url: "/app/tools/polls/8" },
  ],
};

const record = (x: Partial<Poll> = {}): Poll => ({
  id: 7, titre: "Journée de greffe", sorte: "dates", sorte_libelle: "Trouver une date", ouvert: true, etat_libelle: "Ouvert",
  description: "Au verger", reponses: 2, reponses_libelle: "2 réponses", echeance: "jusqu'au 12 décembre 2026",
  lien_public: "http://localhost/poll/abc123", j_ai_repondu: false, gerable: true,
  liens: { modifier: "/app/tools/polls/7/edit", outils: "/app/tools" },
  suppression: { titre: "Supprimer « Journée de greffe » ?", impact: "Les 2 réponses reçues seront effacées, et le lien partagé ne mènera plus nulle part." },
  dates: {
    colonnes: [
      { id: 1, jour: "sam.", date: "14 nov.", heures: "09:00–12:00", en_tete: true, oui: 2, peut_etre: 0 },
      { id: 2, jour: "dim.", date: "15 nov.", heures: null, en_tete: false, oui: 0, peut_etre: 1 },
    ],
    lignes: [
      { id: 11, nom: "Alice", choix: ["yes", "maybe"] },
      { id: 12, nom: "Two", choix: ["yes", "no"] },
    ],
  },
  questions: null,
  invites: [
    { id: 3, nom: "Two", a_repondu: true },
    { id: 4, nom: "Bruno", a_repondu: false },
  ],
  ...x,
});

function stub({ detail = record(), refus: refusal = false }: { detail?: Poll; refus?: boolean } = {}) {
  const calls: { url: string; method: string }[] = [];
  let current = detail;
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      const method = init?.method ?? "GET";
      calls.push({ url, method });
      const ok = (body: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(body), { status: s }));
      if (url.endsWith("/me")) return ok(me);
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      if (method !== "GET" && refusal)
        return ok({ error: { code: "poll_managers_only", message: "Seuls l'auteur du sondage, les admins du hub et la coordination Academy peuvent le modifier." } }, 403);
      if (url.endsWith("/my/polls/7/close")) {
        current = { ...current, ouvert: false, etat_libelle: "Clôturé" };
        return ok({ sondage: current, message: "Sondage clôturé : il ne prend plus de réponses." });
      }
      if (url.endsWith("/my/polls/7/reopen")) {
        current = { ...current, ouvert: true, etat_libelle: "Ouvert" };
        return ok({ sondage: current, message: "Sondage rouvert." });
      }
      if (url.endsWith("/my/polls/7") && method === "DELETE") return ok({ message: "Sondage « Journée de greffe » supprimé." });
      if (url.endsWith("/my/polls/7")) return ok({ sondage: current });
      if (url.match(/\/my\/polls\/\d+$/)) return ok({ error: { code: "not_found" } }, 404);
      if (url.endsWith("/my/polls")) return ok({ sondages: LIST });
      return ok({});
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

describe("Outils d'équipe, Sondages", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("la liste : fil d'Ariane, compte, lignes, état, liens", async () => {
    stub();
    renderPage("/tools/polls");
    const rows = await screen.findAllByTestId("sondage");
    expect(rows).toHaveLength(2);
    const ariane = screen.getByRole("navigation", { name: "Fil d'Ariane" });
    expect(within(ariane).getByRole("link", { name: "Outils d'équipe" })).toHaveAttribute("href", "/tools");
    expect(within(ariane).getByText("Sondages")).toHaveAttribute("aria-current", "page");
    expect(screen.getByTestId("sondages-compte")).toHaveTextContent("2 sondages");
    expect(screen.getByTestId("nouveau-sondage")).toHaveAttribute("href", "/tools/polls/new");
    expect(screen.getByTestId("sondages-sous-titre")).toHaveTextContent("Trouver une date ou recueillir des avis");
    expect(within(rows[0]!).getByRole("link", { name: "Journée de greffe" })).toHaveAttribute("href", "/tools/polls/7");
    expect(rows[0]).toHaveTextContent("Trouver une date · 2 dates · jusqu'au 12 déc.");
    expect(rows[1]).toHaveTextContent("Clôturé");
    expect(rows[1]).toHaveTextContent("Aucune réponse");
    // L'icône de la sorte (décorative), et le sondage clôturé adouci sans opacité.
    const icons = screen.getAllByTestId("sondage-icone");
    expect(icons.map((i) => i.getAttribute("data-sort-of"))).toEqual(["dates", "questions"]);
    icons.forEach((i) => expect(i).toHaveAttribute("aria-hidden", "true"));
    expect(rows[0]).not.toHaveAttribute("data-closed");
    expect(rows[1]).toHaveAttribute("data-closed");
    expect(rows[1]!.className).not.toMatch(/opacity/);
  });

  it("la liste vide propose de créer un sondage", async () => {
    stub();
    vi.mocked(fetch).mockImplementation((url: string | URL | Request) => {
      const u = String(url);
      if (u.endsWith("/me")) return Promise.resolve(new Response(JSON.stringify(me)));
      return answerEmptyTableOfContents(u) ?? Promise.resolve(new Response(JSON.stringify({ sondages: { ...LIST, compte: "0 sondage", sondages: [] } })));
    });
    renderPage("/tools/polls");
    const empty = await screen.findByTestId("sondages-vide");
    expect(within(empty).getByRole("link", { name: "Nouveau sondage" })).toHaveAttribute("href", "/tools/polls/new");
  });

  it("la fiche d'un sondage de dates : tableau Doodle lisible sans couleur, totaux, invités, lien à partager", async () => {
    stub();
    renderPage("/tools/polls/7");
    expect(await screen.findByRole("heading", { level: 1, name: "Journée de greffe" })).toBeInTheDocument();
    expect(screen.getByTestId("sondage-meta")).toHaveTextContent("Trouver une date · 2 réponses · jusqu'au 12 décembre 2026");
    expect(screen.getByText("Au verger")).toBeInTheDocument();
    expect(screen.getByTestId("sondage-lien")).toHaveTextContent("http://localhost/poll/abc123");

    const table = screen.getByRole("table");
    expect(within(table).getAllByRole("columnheader")).toHaveLength(3);
    expect(within(table).getByRole("columnheader", { name: /14 nov\..*09:00–12:00.*En tête/ })).toBeInTheDocument();
    const alice = within(table).getByRole("row", { name: /Alice/ });
    expect(alice).toHaveTextContent("Oui");
    expect(alice).toHaveTextContent("Peut-être");
    const totals = screen.getAllByTestId("sondage-total");
    expect(totals[0]).toHaveTextContent("2 oui");
    expect(totals[1]).toHaveTextContent("0 oui + 1 peut-être");
    expect(screen.getByTestId("sondage-legende")).toHaveTextContent("Total : oui + peut-être");
    expect(screen.getByRole("region", { name: "Réponses à « Journée de greffe »" })).toHaveAttribute("tabindex", "0");

    const guests = screen.getAllByTestId("sondage-invite");
    expect(guests[0]).toHaveTextContent("Two");
    expect(guests[0]).toHaveTextContent("a répondu");
    expect(guests[1]).toHaveTextContent("en attente");
    expect(screen.getByTestId("sondage-modifier")).toHaveAttribute("href", "/tools/polls/7/edit");
  });

  it("un grand bouton Répondre ouvre la page de réponse ; une fois répondu, il sert à corriger ; clôturé, il disparaît", async () => {
    stub();
    renderPage("/tools/polls/7");
    const answer = await screen.findByRole("link", { name: "Répondre au sondage" });
    expect(answer).toHaveAttribute("href", "http://localhost/poll/abc123");
    expect(screen.getByRole("heading", { name: "À toi de répondre" })).toBeInTheDocument();
    cleanup();

    stub({ detail: record({ j_ai_repondu: true }) });
    renderPage("/tools/polls/7");
    expect(await screen.findByRole("link", { name: "Modifier ma réponse" })).toBeInTheDocument();
    cleanup();

    stub({ detail: record({ ouvert: false, etat_libelle: "Clôturé" }) });
    renderPage("/tools/polls/7");
    await screen.findByRole("heading", { level: 1, name: "Journée de greffe" });
    expect(screen.queryByTestId("sondage-repondre")).toBeNull();
  });

  it("un sondage de questions montre les réponses écrites, question par question", async () => {
    stub({
      detail: record({
        sorte: "questions", sorte_libelle: "Réponses libres", dates: null,
        questions: [
          { id: 1, libelle: "Quel thème ?", reponses: [{ id: 11, nom: "Alice", texte: "La greffe" }] },
          { id: 2, libelle: "Une remarque ?", reponses: [] },
        ],
      }),
    });
    renderPage("/tools/polls/7");
    const questions = await screen.findAllByTestId("sondage-question");
    expect(within(questions[0]!).getByRole("heading", { name: "Quel thème ?" })).toBeInTheDocument();
    expect(questions[0]).toHaveTextContent("AliceLa greffe");
    expect(questions[1]).toHaveTextContent("Pas encore de réponse.");
    expect(screen.queryByRole("table")).toBeNull();
  });

  it("sans la main sur le sondage, ni Modifier, ni Clôturer, ni Supprimer", async () => {
    stub({ detail: record({ gerable: false }) });
    renderPage("/tools/polls/7");
    await screen.findByRole("heading", { level: 1, name: "Journée de greffe" });
    expect(screen.queryByTestId("sondage-modifier")).toBeNull();
    expect(screen.queryByTestId("sondage-basculer")).toBeNull();
    expect(screen.queryByTestId("sondage-plus")).toBeNull();
  });

  it("Clôturer puis Rouvrir : le même bouton garde le focus et le message s'annonce", async () => {
    const calls = stub();
    renderPage("/tools/polls/7");
    const button = await screen.findByRole("button", { name: "Clôturer" });
    button.focus();
    fireEvent.click(button);
    await waitFor(() => expect(screen.getByTestId("sondage-annonce")).toHaveTextContent("Sondage clôturé : il ne prend plus de réponses."));
    expect(screen.getByTestId("sondage-annonce")).toHaveAttribute("role", "status");
    expect(screen.getByTestId("sondage-etat")).toHaveTextContent("Clôturé");
    expect(button).toHaveTextContent("Rouvrir");
    expect(document.activeElement).toBe(button);
    fireEvent.click(button);
    await waitFor(() => expect(screen.getByTestId("sondage-annonce")).toHaveTextContent("Sondage rouvert."));
    expect(calls.filter((a) => a.method === "POST").map((a) => a.url)).toEqual(["/api/v1/my/polls/7/close", "/api/v1/my/polls/7/reopen"]);
  });

  it("un refus du serveur se dit près des boutons", async () => {
    stub({ refus: true });
    renderPage("/tools/polls/7");
    fireEvent.click(await screen.findByRole("button", { name: "Clôturer" }));
    await waitFor(() => expect(screen.getByRole("alert")).toHaveTextContent("Seuls l'auteur du sondage"));
  });

  it("Supprimer : la modale dit l'impact, Annuler rend le focus, confirmer ramène à la liste annoncée", async () => {
    const calls = stub();
    const router = renderPage("/tools/polls/7");
    // Supprimer vit dans le menu ··· : le focus revient à son déclencheur.
    const remove = await screen.findByTestId("sondage-plus");
    fireEvent.click(remove);
    expect(screen.getByRole("menu", { name: "Plus d'actions" })).toBeInTheDocument();
    expect(document.activeElement).toBe(screen.getByTestId("sondage-supprimer"));
    fireEvent.click(screen.getByTestId("sondage-supprimer"));
    const dialog = screen.getByRole("dialog", { name: "Supprimer « Journée de greffe » ?" });
    expect(dialog).toHaveTextContent("Les 2 réponses reçues seront effacées");
    fireEvent.click(within(dialog).getByRole("button", { name: "Annuler" }));
    await waitFor(() => expect(document.activeElement).toBe(remove));

    fireEvent.click(remove);
    fireEvent.click(screen.getByTestId("sondage-supprimer"));
    fireEvent.click(within(screen.getByRole("dialog")).getByTestId("sondage-supprimer-confirmer"));
    await waitFor(() => expect(router.state.location.pathname).toBe("/tools/polls"));
    // L'annonce est posée après le montage de la liste : on l'attend, sans supposer l'ordre des rendus.
    await waitFor(() => expect(screen.getByTestId("sondages-annonce")).toHaveTextContent("Sondage « Journée de greffe » supprimé."));
    await waitFor(() => expect(document.activeElement).toBe(screen.getByRole("heading", { level: 1, name: "Sondages" })));
    expect(calls.some((a) => a.method === "DELETE" && a.url === "/api/v1/my/polls/7")).toBe(true);
    // L'annonce quitte l'historique : un rechargement ne la rejoue pas.
    expect(router.state.location.state).toBeNull();
    expect(router.state.historyAction).toBe("REPLACE");
  });

  it("la modale garde le focus : Tab et Maj+Tab depuis le titre restent dedans", async () => {
    stub();
    renderPage("/tools/polls/7");
    fireEvent.click(await screen.findByTestId("sondage-plus"));
    fireEvent.click(screen.getByTestId("sondage-supprimer"));
    const dialog = screen.getByRole("dialog");
    const title = within(dialog).getByRole("heading", { name: "Supprimer « Journée de greffe » ?" });
    expect(document.activeElement).toBe(title);
    const buttons = within(dialog).getAllByRole("button");
    fireEvent.keyDown(title, { key: "Tab", shiftKey: true });
    expect(document.activeElement).toBe(buttons[buttons.length - 1]);
    title.focus();
    fireEvent.keyDown(title, { key: "Tab" });
    expect(document.activeElement).toBe(buttons[0]);
    fireEvent.keyDown(buttons[0]!, { key: "Tab", shiftKey: true });
    expect(document.activeElement).toBe(buttons[buttons.length - 1]);
    fireEvent.keyDown(buttons[buttons.length - 1]!, { key: "Tab" });
    expect(document.activeElement).toBe(buttons[0]);
  });

  it("un sondage introuvable (autre hub, supprimé) le dit", async () => {
    stub();
    renderPage("/tools/polls/99");
    expect(await screen.findByTestId("sondage-introuvable")).toHaveTextContent("Sondage introuvable");
  });
});
