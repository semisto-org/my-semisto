import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { ChatbotsDuChat } from "../../api/chatbots";
import { repondreSommaireVide } from "../../test/sommaireVide";

const me = {
  me: {
    id: 1,
    name: "Léa Martin",
    first_name: "Léa",
    last_name: "Martin",
    email: "lea@exemple.org",
    kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
  },
};

const URL_WEBHOOK = "http://www.example.com/chatbots/jeton-fictif/lines";
const LISTE: ChatbotsDuChat = {
  chatbots: [{ id: 3, name: "GitHub", service: "github", active: true, created_at: "2026-12-01T10:00:00Z", token: "jeton-fictif", webhook_url: URL_WEBHOOK }],
  campfire: { id: 9, title: "Chat", href: "/campfires/9", project: { id: 4, name: "Cercle IT", href: "/app/projects/4" } },
};

type Appel = { url: string; method: string; body: unknown };

function stub(liste: ChatbotsDuChat | number, ecrire?: { status: number; json: unknown }) {
  const appels: Appel[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      if (url.endsWith("/me")) return Promise.resolve(new Response(JSON.stringify(me), { status: 200 }));
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      if (init?.method && init.method !== "GET") {
        appels.push({ url, method: init.method, body: init.body ? JSON.parse(String(init.body)) : null });
        if (ecrire?.status === 204) return Promise.resolve(new Response(null, { status: 204 }));
        return Promise.resolve(new Response(JSON.stringify(ecrire?.json ?? {}), { status: ecrire?.status ?? 200 }));
      }
      if (typeof liste === "number") return Promise.resolve(new Response(JSON.stringify({ error: { code: "not_found" } }), { status: liste }));
      return Promise.resolve(new Response(JSON.stringify(liste), { status: 200 }));
    }),
  );
  return appels;
}

function renderPage(entree: string) {
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={createMemoryRouter(routes, { initialEntries: [entree] })} />
    </QueryClientProvider>,
  );
}

afterEach(() => {
  cleanup();
  vi.unstubAllGlobals();
});

describe("Les chatbots d'un chat", () => {
  it("le fil d'Ariane, la ligne du bot, son URL de webhook à copier", async () => {
    stub(LISTE);
    const ecrit = vi.fn().mockResolvedValue(undefined);
    Object.defineProperty(navigator, "clipboard", { value: { writeText: ecrit }, configurable: true });
    renderPage("/chats/9/chatbots");
    await waitFor(() => expect(document.activeElement?.textContent).toBe("Chatbots"));
    const ariane = screen.getByRole("navigation", { name: "Fil d'Ariane" });
    expect(within(ariane).getByRole("link", { name: "Cercle IT" }).getAttribute("href")).toBe("/projects/4");
    expect(within(ariane).getByRole("link", { name: "Chat" }).getAttribute("href")).toBe("/campfires/9");
    const ligne = screen.getByTestId("chatbot-ligne");
    expect((within(ligne).getByLabelText("Nom") as HTMLInputElement).value).toBe("GitHub");
    expect(within(ligne).getByTestId("chatbot-etat").textContent).toBe("Actif");
    expect((within(ligne).getByLabelText("URL du webhook") as HTMLInputElement).value).toBe(URL_WEBHOOK);
    fireEvent.click(within(ligne).getByRole("button", { name: "Copier l'URL du webhook de GitHub" }));
    await waitFor(() => expect(within(ligne).getByText("URL copiée.")).toBeTruthy());
    expect(ecrit).toHaveBeenCalledWith(URL_WEBHOOK);
    // Une deuxième copie se redit : la même région, vidée puis remplie à nouveau.
    const region = within(ligne).getByTestId("chatbot-copie");
    fireEvent.click(within(ligne).getByRole("button", { name: "Copier l'URL du webhook de GitHub" }));
    await waitFor(() => expect(region.textContent).toBe(""));
    await waitFor(() => expect(region.textContent).toBe("URL copiée."));
    expect(within(ligne).getByTestId("chatbot-copie")).toBe(region);
  });

  it("ajouter : nom et service exigés, puis la création est annoncée", async () => {
    const appels = stub(LISTE, { status: 201, json: { chatbot: { id: 4, name: "Sentry", service: "sentry", active: true } } });
    renderPage("/chats/9/chatbots");
    const bloc = await screen.findByTestId("chatbot-ajouter");
    const nom = within(bloc).getByLabelText("Nom");
    fireEvent.click(within(bloc).getByRole("button", { name: "Ajouter un chatbot" }));
    expect((await within(bloc).findByRole("alert")).textContent).toBe("Donne un nom au chatbot. Indique le service émetteur.");
    expect(document.activeElement).toBe(nom);
    expect(nom.getAttribute("aria-invalid")).toBe("true");
    expect(appels).toHaveLength(0);

    fireEvent.change(nom, { target: { value: "Sentry" } });
    fireEvent.change(within(bloc).getByLabelText("Service"), { target: { value: "sentry" } });
    fireEvent.click(within(bloc).getByRole("button", { name: "Ajouter un chatbot" }));
    await waitFor(() => expect(screen.getByTestId("chatbots-annonce").textContent).toBe("Chatbot créé."));
    expect(appels).toEqual([{ url: expect.stringMatching(/\/recordings\/9\/chatbots$/), method: "POST", body: { name: "Sentry", service: "sentry" } }]);
    expect((nom as HTMLInputElement).value).toBe("");
  });

  it("renommer, désactiver, régénérer (avec confirmation) et supprimer", async () => {
    const appels = stub(LISTE, { status: 200, json: { chatbot: LISTE.chatbots[0] } });
    renderPage("/chats/9/chatbots");
    const ligne = await screen.findByTestId("chatbot-ligne");
    const nom = within(ligne).getByLabelText("Nom");
    expect(within(ligne).queryByRole("button", { name: "Renommer" })).toBeNull();
    fireEvent.change(nom, { target: { value: "GitLab" } });
    fireEvent.click(within(ligne).getByRole("button", { name: "Renommer" }));
    await waitFor(() => expect(screen.getByTestId("chatbots-annonce").textContent).toBe("Chatbot renommé."));
    expect(document.activeElement).toBe(nom);

    fireEvent.click(within(ligne).getByRole("button", { name: "Désactiver" }));
    await waitFor(() => expect(appels).toHaveLength(2));

    const regenerer = within(ligne).getByRole("button", { name: "Régénérer le token" });
    fireEvent.click(regenerer);
    const confirmation = screen.getByTestId("chatbot-confirmer-regenerer");
    expect(confirmation.textContent).toContain("L'ancienne URL de webhook cessera immédiatement de fonctionner.");
    fireEvent.click(within(confirmation).getByRole("button", { name: "Régénérer le token" }));
    await waitFor(() => expect(screen.getByTestId("chatbots-annonce").textContent).toContain("Nouveau token généré"));
    await waitFor(() => expect(document.activeElement).toBe(regenerer));

    fireEvent.click(within(ligne).getByRole("button", { name: "Supprimer" }));
    fireEvent.click(within(screen.getByTestId("chatbot-confirmer-supprimer")).getByRole("button", { name: "Supprimer" }));
    await waitFor(() => expect(screen.getByTestId("chatbots-annonce").textContent).toBe("Chatbot supprimé."));
    expect(appels.map((a) => [a.method, a.url.replace(/.*\/recordings/, ""), a.body])).toEqual([
      ["PATCH", "/9/chatbots/3", { name: "GitLab" }],
      ["PATCH", "/9/chatbots/3", { active: false }],
      ["POST", "/9/chatbots/3/regenerate", null],
      ["DELETE", "/9/chatbots/3", null],
    ]);
  });

  it("renommer à vide : le champ est marqué et décrit par l'erreur, rien ne part", async () => {
    const appels = stub(LISTE);
    renderPage("/chats/9/chatbots");
    const ligne = await screen.findByTestId("chatbot-ligne");
    const nom = within(ligne).getByLabelText("Nom");
    fireEvent.change(nom, { target: { value: "  " } });
    fireEvent.click(within(ligne).getByRole("button", { name: "Renommer" }));
    const alerte = await within(ligne).findByRole("alert");
    expect(alerte.textContent).toBe("Donne un nom au chatbot.");
    expect(nom.getAttribute("aria-invalid")).toBe("true");
    expect(nom.getAttribute("aria-describedby")).toBe(alerte.id);
    expect(document.activeElement).toBe(nom);
    expect(appels).toHaveLength(0);
  });

  it("un 422 qui nomme un champ le marque et y met le focus", async () => {
    stub(LISTE, { status: 422, json: { error: { code: "invalid", messages: ["Service doit être rempli(e)"], fields: ["service"] } } });
    renderPage("/chats/9/chatbots");
    const bloc = await screen.findByTestId("chatbot-ajouter");
    fireEvent.change(within(bloc).getByLabelText("Nom"), { target: { value: "Sentry" } });
    const service = within(bloc).getByLabelText("Service");
    fireEvent.change(service, { target: { value: "sentry" } });
    fireEvent.click(within(bloc).getByRole("button", { name: "Ajouter un chatbot" }));
    expect((await within(bloc).findByRole("alert")).textContent).toBe("Service doit être rempli(e)");
    expect(document.activeElement).toBe(service);
    expect(service.getAttribute("aria-invalid")).toBe("true");
    expect(within(bloc).getByLabelText("Nom").getAttribute("aria-invalid")).toBeNull();
  });

  it("un échec de chargement garde « Réessayer » monté pendant le nouvel essai", async () => {
    stub(500);
    renderPage("/chats/9/chatbots");
    const reessayer = await screen.findByRole("button", { name: "Réessayer" });
    reessayer.focus();
    fireEvent.click(reessayer);
    expect(screen.getByTestId("chatbots-echec").contains(document.activeElement)).toBe(true);
    await waitFor(() => expect(reessayer.getAttribute("aria-disabled")).toBeNull());
    expect(reessayer.isConnected).toBe(true);
  });

  it("un refus du serveur se dit sur la ligne ; un chat qui n'est pas le mien n'est pas accessible, sans « Réessayer »", async () => {
    stub(LISTE, { status: 403, json: { error: { code: "read_only_project" } } });
    renderPage("/chats/9/chatbots");
    const ligne = await screen.findByTestId("chatbot-ligne");
    const desactiver = within(ligne).getByRole("button", { name: "Désactiver" });
    fireEvent.click(desactiver);
    expect((await within(ligne).findByRole("alert")).textContent).toBe("Ce chat est en lecture seule : ses chatbots ne se modifient plus.");
    expect(document.activeElement).toBe(desactiver);
    cleanup();
    vi.unstubAllGlobals();

    stub(404);
    renderPage("/chats/99/chatbots");
    expect((await screen.findByRole("alert")).textContent).toBe("Ce chat n'est pas accessible.");
    expect(screen.getByRole("heading", { level: 1, name: "Chatbots" })).toBeTruthy();
    expect(screen.queryByRole("button", { name: "Réessayer" })).toBeNull();
  });
});
