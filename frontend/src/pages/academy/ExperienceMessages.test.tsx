import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { PageFil, PageFils } from "../../api/academyExperienceMessages";
import { repondreSommaireVide } from "../../test/sommaireVide";

const me = (grants: string[]) => ({
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants,
  },
});

const o = (cle: string, libelle: string, url: string) => ({ cle, libelle, url });
const VOLETS = {
  onglets: [o("activities", "Activités", "/app/academy")],
  sous_onglets: [o("experience", "Experience", "/app/academy/experience")],
  volets: [o("dates", "Dates", "/app/academy/experience"), o("conversations", "Messages", "/app/academy/experience/messages")],
};

const FILS: PageFils = {
  ...VOLETS,
  fils: [
    { id: 4, inscrit: "Lou Inscrite", session: "Greffer ses fruitiers", formateur: "Julien EXEMPLE", extrait: "Faut-il des gants ?", a_repondre: true,
      messages: 1, messages_libelle: "1 message", dernier_le: "2026-10-08T10:05:00+02:00", url: "/app/academy/experience/messages/4" },
    { id: 5, inscrit: "Noé Inscrit", session: "Greffer ses fruitiers", formateur: null, extrait: "Bienvenue.", a_repondre: false,
      messages: 3, messages_libelle: "3 messages", dernier_le: "2026-10-07T09:00:00+02:00", url: "/app/academy/experience/messages/5" },
  ],
};

const fil = (x: Partial<PageFil> = {}): PageFil => ({
  ...VOLETS,
  fil: { id: 4, inscrit: "Lou Inscrite", session: "Greffer ses fruitiers", formateur: "Julien EXEMPLE" },
  messages: [
    { id: 11, sens: "to_trainer", de: "Lou Inscrite", coordination: false, objet: "Question", corps: "Faut-il des gants ?\nEt des bottes ?",
      pieces_jointes: "1 pièce jointe transmise par email", le: "2026-10-08T10:05:00+02:00" },
    { id: 12, sens: "to_participant", de: "Julien EXEMPLE", coordination: false, objet: null, corps: "Oui.", pieces_jointes: null, le: "2026-10-08T11:00:00+02:00" },
  ],
  reponse: { possible: true, refus: null },
  liens: { fils: "/app/academy/experience/messages" },
  ...x,
});

type Appel = { url: string; method: string; body?: unknown };

function stub({ page = fil(), reponse, grants = ["academio"] }: { page?: PageFil; reponse?: [unknown, number]; grants?: string[] } = {}) {
  const appels: Appel[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      const method = init?.method ?? "GET";
      appels.push({ url, method, body: init?.body ? JSON.parse(String(init.body)) : undefined });
      const ok = (corps: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(corps), { status: s }));
      if (url.endsWith("/me")) return ok(me(grants));
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      if (method === "POST" && reponse) return ok(reponse[0], reponse[1]);
      if (url === "/api/v1/my/academy/experience/messages") return ok({ academy_experience_messages: FILS });
      if (url === "/api/v1/my/academy/experience/messages/4") return ok({ academy_experience_fil: page });
      if (url.startsWith("/api/v1/my/academy/experience/messages/")) return ok({ error: { code: "not_found" } }, 404);
      return ok({});
    }),
  );
  return appels;
}

const annonce = () => screen.getAllByRole("status").find((n) => n.className.includes("empty:sr-only"))!;

function renderPage(entree: string) {
  const router = createMemoryRouter(routes, { initialEntries: [entree] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return router;
}

describe("Academy, Semisto Experience : messages", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("la liste : le plus récent d'abord, « À répondre », le nombre de messages, un lien vers le fil", async () => {
    stub();
    const router = renderPage("/academy/experience/messages");
    const liste = await screen.findByRole("list", { name: "Fils de messages" });
    expect(within(screen.getByRole("navigation", { name: "Semisto Experience" })).getByRole("link", { name: "Messages" })).toHaveAttribute("aria-current", "page");
    const liens = within(liste).getAllByRole("link");
    expect(liens[0]).toHaveTextContent("Lou Inscrite · Greffer ses fruitiers · Julien EXEMPLE");
    expect(liens[0]).toHaveTextContent("À répondre");
    expect(liens[0]).toHaveTextContent("1 message");
    expect(liens[0]).toHaveTextContent("8 oct. 2026 à 10:05");
    expect(liens[1]).not.toHaveTextContent("À répondre");
    expect(liens[0]).toHaveAttribute("href", "/academy/experience/messages/4");
    fireEvent.click(liens[0]!);
    await waitFor(() => expect(router.state.location.pathname).toBe("/academy/experience/messages/4"));
    expect(await screen.findByRole("heading", { level: 1, name: "Messages avec Lou Inscrite" })).toBeInTheDocument();
  });

  it("un fil : qui parle, l'objet, le texte, les pièces jointes ; le fil d'Ariane passe par Messages", async () => {
    stub();
    renderPage("/academy/experience/messages/4");
    const h1 = await screen.findByRole("heading", { level: 1, name: "Messages avec Lou Inscrite" });
    await waitFor(() => expect(h1).toHaveFocus());
    expect(screen.getByText("Greffer ses fruitiers · formateur·rice : Julien EXEMPLE")).toBeInTheDocument();
    const ariane = screen.getByRole("navigation", { name: "Fil d'Ariane" });
    expect(within(ariane).getByRole("link", { name: "Messages" })).toHaveAttribute("href", "/academy/experience/messages");
    const messages = within(screen.getByRole("region", { name: "Messages du fil" })).getAllByRole("listitem");
    expect(messages[0]).toHaveTextContent("Lou Inscrite, à l'attention du ou de la formateur·rice");
    expect(messages[0]).toHaveTextContent("Question");
    expect(messages[0]).toHaveTextContent("1 pièce jointe transmise par email");
    expect(messages[1]).toHaveTextContent("Julien EXEMPLE, à l'inscrit·e");
  });

  it("répondre : un message vide reçoit le focus ; l'envoi part au bouton, s'annonce, vide le formulaire", async () => {
    const appels = stub({ reponse: [{ experience_message: { id: 13 }, annonce: "Message envoyé à Lou Inscrite." }, 201] });
    renderPage("/academy/experience/messages/4");
    const form = await screen.findByRole("form", { name: "Répondre à la place du ou de la formateur·rice" });
    fireEvent.click(within(form).getByRole("button", { name: "Envoyer" }));
    expect(within(form).getByLabelText("Message")).toHaveFocus();
    expect(within(form).getByText("Message : à remplir.")).toBeInTheDocument();
    expect(appels.some((a) => a.method === "POST")).toBe(false);
    fireEvent.change(within(form).getByLabelText("Objet (facultatif)"), { target: { value: " Gants " } });
    fireEvent.change(within(form).getByLabelText("Message"), { target: { value: "Oui, des gants de jardin." } });
    fireEvent.click(within(form).getByRole("button", { name: "Envoyer" }));
    await waitFor(() =>
      expect(appels.find((a) => a.method === "POST")).toEqual({
        url: "/api/v1/my/academy/experience/messages/4/reponses", method: "POST", body: { subject: "Gants", body: "Oui, des gants de jardin." },
      }),
    );
    await waitFor(() => expect(annonce()).toHaveTextContent("Message envoyé à Lou Inscrite."));
    // La confirmation se lit aussi près du bouton, sans seconde annonce.
    const pres = within(form).getByTestId("reponse-envoyee");
    expect(pres).toHaveTextContent("Message envoyé à Lou Inscrite.");
    expect(pres).not.toHaveAttribute("role");
    expect(within(form).getByLabelText("Message")).toHaveValue("");
    fireEvent.change(within(form).getByLabelText("Message"), { target: { value: "Encore" } });
    expect(within(form).queryByTestId("reponse-envoyee")).toBeNull();
  });

  it("un refus du serveur s'affiche à côté du bouton", async () => {
    stub({ reponse: [{ error: { code: "relay_closed" } }, 422] });
    renderPage("/academy/experience/messages/4");
    const form = await screen.findByRole("form", { name: "Répondre à la place du ou de la formateur·rice" });
    fireEvent.change(within(form).getByLabelText("Message"), { target: { value: "Bonjour" } });
    fireEvent.click(within(form).getByRole("button", { name: "Envoyer" }));
    expect(await within(form).findByRole("alert")).toHaveTextContent(
      "Pas envoyé : Ce fil est fermé : l'inscription est annulée ou la session n'a plus de formateur.",
    );
  });

  it("un fil fermé dit pourquoi, sans formulaire", async () => {
    stub({ page: fil({ reponse: { possible: false, refus: "Cet inscrit n'a pas d'adresse email : la coordination peut le joindre autrement." } }) });
    renderPage("/academy/experience/messages/4");
    expect(await screen.findByText("Cet inscrit n'a pas d'adresse email : la coordination peut le joindre autrement.")).toBeInTheDocument();
    expect(screen.queryByRole("form")).toBeNull();
  });

  it("un fil d'un autre hub est introuvable ; sans la lentille, accès réservé", async () => {
    stub();
    renderPage("/academy/experience/messages/99");
    expect(await screen.findByRole("heading", { name: "Fil introuvable" })).toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Retour aux messages" })).toHaveAttribute("href", "/academy/experience/messages");
    cleanup();
    vi.unstubAllGlobals();
    const appels = stub({ grants: [] });
    renderPage("/academy/experience/messages");
    expect(await screen.findByRole("heading", { name: "Accès réservé" })).toBeInTheDocument();
    expect(appels.some((a) => a.url.includes("/experience/messages"))).toBe(false);
  });
});
