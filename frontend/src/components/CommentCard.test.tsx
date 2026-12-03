import { QueryClient, QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { afterEach, describe, expect, it, vi } from "vitest";
import { CommentCard, type CommentMenuData } from "./CommentCard";

type Call = { method: string; path: string; body: unknown };

function serve(refuse: Record<string, [number, string]> = {}) {
  const calls: Call[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      const path = url.replace(/^\/api\/v1/, "");
      const method = init.method ?? "GET";
      calls.push({ method, path, body: init.body ? JSON.parse(String(init.body)) : undefined });
      const refus = refuse[`${method} ${path}`];
      if (refus) return Promise.resolve(new Response(JSON.stringify({ error: { code: refus[1] } }), { status: refus[0] }));
      return Promise.resolve(new Response(null, { status: 204 }));
    }),
  );
  return calls;
}

const BASE: CommentMenuData = {
  id: 7,
  body_html: "<p>Le lien du tableau.</p>",
  boosts: [],
  can_boost: true,
  can_edit: true,
  can_trash: true,
  bookmarked: false,
  notified: ["Tom Exemple", "Julie Exemple"],
};

function show(c: CommentMenuData, extra: { onTrashed?: () => void } = {}) {
  const announce = vi.fn();
  const onTrashed = extra.onTrashed ?? vi.fn();
  render(
    <QueryClientProvider client={new QueryClient({ defaultOptions: { mutations: { retry: false } } })}>
      <ol>
        <CommentCard
          c={c}
          author="Léa Martin"
          meta={<time>1 décembre 2026 à 09:40</time>}
          body={<p>Le lien du tableau.</p>}
          queryKey={["page"]}
          announce={announce}
          onTrashed={onTrashed}
        />
      </ol>
    </QueryClientProvider>,
  );
  return { announce, onTrashed };
}

function press(el: HTMLElement) {
  el.focus();
  fireEvent.click(el);
}

const menu = () => screen.getByRole("button", { name: "Actions sur le commentaire de Léa Martin" });

afterEach(() => {
  cleanup();
  vi.unstubAllGlobals();
});

describe("CommentCard: the ••• menu of a comment", () => {
  it("opens in the v1 order, says who was notified, reacts, and Escape gives the focus back", async () => {
    const calls = serve();
    const { announce } = show(BASE);
    expect(menu()).toHaveAttribute("aria-expanded", "false");
    press(menu());
    expect(menu()).toHaveAttribute("aria-expanded", "true");
    const panneau = screen.getByTestId("comment-menu-panel");
    const noms = within(panneau)
      .getAllByRole("button")
      .map((b) => b.textContent?.trim());
    expect(noms.slice(8)).toEqual(["Modifier", "Signet", "Copier le lien", "Mettre à la corbeille"]);
    expect(within(panneau).getByRole("group", { name: "Réagir" })).toBeInTheDocument();
    expect(panneau).toHaveTextContent("Prévenus : Tom Exemple, Julie Exemple");

    fireEvent.keyDown(within(panneau).getByRole("button", { name: "Copier le lien" }), { key: "Escape" });
    expect(menu()).toHaveAttribute("aria-expanded", "false");
    expect(document.activeElement).toBe(menu());

    press(menu());
    press(screen.getByRole("button", { name: "Réagir avec 🎉" }));
    await waitFor(() => expect(announce).toHaveBeenCalledWith("Ta réaction 🎉 est posée sur le commentaire de Léa Martin."));
    expect(calls.at(-1)).toEqual({ method: "POST", path: "/recordings/7/boost", body: { content: "🎉" } });
    expect(document.activeElement).toBe(menu());
  });

  it("corrects one's comment in place: empty is refused on the field, saved goes back to the comment", async () => {
    const calls = serve();
    const { announce } = show(BASE);
    press(menu());
    press(screen.getByRole("button", { name: "Modifier" }));
    const champ = await screen.findByRole("textbox", { name: "Modifier le commentaire" });
    await waitFor(() => expect(document.activeElement).toBe(champ));
    expect(champ).toHaveTextContent("Le lien du tableau.");

    champ.innerHTML = "";
    fireEvent.input(champ);
    press(screen.getByRole("button", { name: "Enregistrer" }));
    expect(await screen.findByRole("alert")).toHaveTextContent("Un commentaire ne peut pas être vide.");
    expect(champ).toHaveAttribute("aria-invalid", "true");

    champ.innerHTML = "<p>Le bon lien du tableau.</p>";
    fireEvent.input(champ);
    press(screen.getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(announce).toHaveBeenCalledWith("Commentaire corrigé."));
    expect(calls.at(-1)).toEqual({ method: "PATCH", path: "/recordings/7", body: { body: "<p>Le bon lien du tableau.</p>" } });
    expect(document.activeElement?.id).toBe("comment-7");
  });

  it("Annuler leaves the correction and gives the focus back to the menu", async () => {
    serve();
    show(BASE);
    press(menu());
    press(screen.getByRole("button", { name: "Modifier" }));
    press(await screen.findByRole("button", { name: "Annuler" }));
    await waitFor(() => expect(document.activeElement).toBe(menu()));
    expect(screen.queryByRole("textbox")).not.toBeInTheDocument();
  });

  it("bookmarks, copies the comment's own link, and removes one's reaction", async () => {
    const calls = serve();
    const ecrire = vi.fn().mockResolvedValue(undefined);
    Object.defineProperty(navigator, "clipboard", { value: { writeText: ecrire }, configurable: true });
    const { announce } = show({ ...BASE, bookmarked: true, boosts: [{ id: 3, content: "👍", author: "Léa Martin", mine: true }] });

    press(menu());
    press(screen.getByRole("button", { name: "Retirer le signet" }));
    await waitFor(() => expect(announce).toHaveBeenCalledWith("Le commentaire est retiré de tes signets."));
    expect(calls.at(-1)).toMatchObject({ method: "DELETE", path: "/recordings/7/bookmark" });

    press(screen.getByRole("button", { name: "Copier le lien" }));
    await waitFor(() => expect(announce).toHaveBeenCalledWith("Lien du commentaire copié."));
    expect(ecrire).toHaveBeenCalledWith(expect.stringMatching(/#comment-7$/));

    const reactions = screen.getByRole("list", { name: "Réactions au commentaire de Léa Martin" });
    press(within(reactions).getByRole("button", { name: "Retirer ta réaction 👍" }));
    await waitFor(() => expect(announce).toHaveBeenCalledWith("Ta réaction 👍 est retirée."));
    expect(calls.at(-1)).toEqual({ method: "DELETE", path: "/recordings/7/boost", body: { boost_id: 3 } });
    expect(document.activeElement).toBe(menu());
  });

  it("a rewrite refused as invalid speaks of the comment, not of a reaction", async () => {
    serve({ "PATCH /recordings/7": [422, "invalid"] });
    show(BASE);
    press(menu());
    press(screen.getByRole("button", { name: "Modifier" }));
    const champ = await screen.findByRole("textbox", { name: "Modifier le commentaire" });
    champ.innerHTML = "<p>Autre chose.</p>";
    fireEvent.input(champ);
    press(screen.getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(screen.getByRole("alert")).toHaveTextContent("Ce commentaire n'a pas pu être enregistré."));
  });

  it("trashes after a confirmation that names the destination; a refusal takes the focus", async () => {
    const calls = serve({ "DELETE /recordings/7": [403, "not_trashable"] });
    const { onTrashed } = show(BASE);
    press(menu());
    press(screen.getByRole("button", { name: "Mettre à la corbeille" }));
    const groupe = screen.getByRole("group", { name: "Envoyer à la corbeille ? Récupérable depuis la corbeille du projet." });
    const geste = within(groupe).getByRole("button", { name: "Mettre à la corbeille" });
    expect(document.activeElement).toBe(geste);
    press(geste);
    const alerte = await screen.findByRole("alert");
    expect(alerte).toHaveTextContent("Seul son auteur met ce commentaire à la corbeille.");
    await waitFor(() => expect(document.activeElement).toBe(alerte));
    expect(calls.at(-1)).toMatchObject({ method: "DELETE", path: "/recordings/7" });
    expect(onTrashed).not.toHaveBeenCalled();
  });

  it("a trash that succeeds hands the focus to the screen", async () => {
    serve();
    const { onTrashed, announce } = show(BASE);
    press(menu());
    press(screen.getByRole("button", { name: "Mettre à la corbeille" }));
    press(within(screen.getByRole("group", { name: /corbeille du projet/ })).getByRole("button", { name: "Mettre à la corbeille" }));
    await waitFor(() => expect(onTrashed).toHaveBeenCalled());
    expect(announce).toHaveBeenCalledWith("Le commentaire de Léa Martin est dans la corbeille du projet.");
  });

  it("someone else's comment, read only: no reaction, no correction, no trash, but the link and the notified", () => {
    serve();
    show({ ...BASE, can_boost: false, can_edit: false, can_trash: false, notified: [] });
    press(menu());
    const panneau = screen.getByTestId("comment-menu-panel");
    expect(within(panneau).queryByRole("group", { name: "Réagir" })).not.toBeInTheDocument();
    expect(
      within(panneau)
        .getAllByRole("button")
        .map((b) => b.textContent?.trim()),
    ).toEqual(["Copier le lien"]);
    expect(panneau).toHaveTextContent("Personne n'a été prévenu");
  });
});
