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
      const refusal = refuse[`${method} ${path}`];
      if (refusal) return Promise.resolve(new Response(JSON.stringify({ error: { code: refusal[1] } }), { status: refusal[0] }));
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
  it("opens with edit, bookmark, copy link and trash; Escape gives the focus back", async () => {
    serve();
    show(BASE);
    expect(menu()).toHaveAttribute("aria-expanded", "false");
    press(menu());
    expect(menu()).toHaveAttribute("aria-expanded", "true");
    const panel = screen.getByTestId("comment-menu-panel");
    const names = within(panel)
      .getAllByRole("button")
      .map((b) => b.textContent?.trim());
    expect(names).toEqual(["Modifier", "Signet", "Copier le lien", "Mettre à la corbeille"]);
    expect(within(panel).queryByRole("group", { name: "Réagir" })).not.toBeInTheDocument();
    expect(panel).toHaveTextContent("Prévenus : Tom Exemple, Julie Exemple");

    fireEvent.keyDown(within(panel).getByRole("button", { name: "Copier le lien" }), { key: "Escape" });
    expect(menu()).toHaveAttribute("aria-expanded", "false");
    expect(document.activeElement).toBe(menu());
  });

  it("corrects one's comment in place: empty is refused on the field, saved goes back to the comment", async () => {
    const calls = serve();
    const { announce } = show(BASE);
    press(menu());
    press(screen.getByRole("button", { name: "Modifier" }));
    const field = await screen.findByRole("textbox", { name: "Modifier le commentaire" });
    await waitFor(() => expect(document.activeElement).toBe(field));
    expect(field).toHaveTextContent("Le lien du tableau.");

    field.innerHTML = "";
    fireEvent.input(field);
    press(screen.getByRole("button", { name: "Enregistrer" }));
    expect(await screen.findByRole("alert")).toHaveTextContent("Un commentaire ne peut pas être vide.");
    expect(field).toHaveAttribute("aria-invalid", "true");

    field.innerHTML = "<p>Le bon lien du tableau.</p>";
    fireEvent.input(field);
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

  it("bookmarks and copies the comment's own link", async () => {
    const calls = serve();
    const write = vi.fn().mockResolvedValue(undefined);
    Object.defineProperty(navigator, "clipboard", { value: { writeText: write }, configurable: true });
    const { announce } = show({ ...BASE, bookmarked: true });

    press(menu());
    press(screen.getByRole("button", { name: "Retirer le signet" }));
    await waitFor(() => expect(announce).toHaveBeenCalledWith("Le commentaire est retiré de tes signets."));
    expect(calls.at(-1)).toMatchObject({ method: "DELETE", path: "/recordings/7/bookmark" });

    press(screen.getByRole("button", { name: "Copier le lien" }));
    await waitFor(() => expect(announce).toHaveBeenCalledWith("Lien du commentaire copié."));
    expect(write).toHaveBeenCalledWith(expect.stringMatching(/#comment-7$/));
  });

  it("a rewrite refused as invalid speaks of the comment", async () => {
    serve({ "PATCH /recordings/7": [422, "invalid"] });
    show(BASE);
    press(menu());
    press(screen.getByRole("button", { name: "Modifier" }));
    const field = await screen.findByRole("textbox", { name: "Modifier le commentaire" });
    field.innerHTML = "<p>Autre chose.</p>";
    fireEvent.input(field);
    press(screen.getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(screen.getByRole("alert")).toHaveTextContent("Ce commentaire n'a pas pu être enregistré."));
  });

  it("trashes after a confirmation that names the destination; a refusal takes the focus", async () => {
    const calls = serve({ "DELETE /recordings/7": [403, "not_trashable"] });
    const { onTrashed } = show(BASE);
    press(menu());
    press(screen.getByRole("button", { name: "Mettre à la corbeille" }));
    const group = screen.getByRole("group", { name: "Envoyer à la corbeille ? Récupérable depuis la corbeille du projet." });
    const action = within(group).getByRole("button", { name: "Mettre à la corbeille" });
    expect(document.activeElement).toBe(action);
    press(action);
    const alert = await screen.findByRole("alert");
    expect(alert).toHaveTextContent("Seul son auteur met ce commentaire à la corbeille.");
    await waitFor(() => expect(document.activeElement).toBe(alert));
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

  it("someone else's comment, read only: no correction, no trash, but the link and the notified", () => {
    serve();
    show({ ...BASE, can_boost: false, can_edit: false, can_trash: false, notified: [] });
    press(menu());
    const panel = screen.getByTestId("comment-menu-panel");
    expect(
      within(panel)
        .getAllByRole("button")
        .map((b) => b.textContent?.trim()),
    ).toEqual(["Copier le lien"]);
    expect(panel).toHaveTextContent("Personne n'a été prévenu");
  });
});
