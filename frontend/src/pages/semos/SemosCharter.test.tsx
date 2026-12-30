import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { MySemos } from "../../api/mySemos";
import type { SemosCharter } from "../../api/mySemosCharter";
import { waitFocus } from "../../test/waitFor";
import { stubSemos, type Answer } from "../../test/semosStub";

// Textes et personnes fictifs.
const CHARTER: SemosCharter = {
  title: "La charte des Semos",
  version: 1,
  articles: [
    { number: 1, title: "Ce que sont les Semos", body: "Une reconnaissance du temps donné." },
    { number: 2, title: "Ce qu'ils ne sont jamais", body: "Ni de l'argent, ni un salaire." },
  ],
  accepted: null,
  gesture: "activate",
  initial_credit_cents: 500,
};

const MY_SEMOS: MySemos = {
  etat: "portefeuille", aujourdhui: "2026-10-20", activation: null,
  portefeuille: {
    status: "active", balance_cents: 500, floor_cents: -500, pending_hours_cents: 0, held_hours_cents: 0,
    pending_client_share_cents: 0, next_demurrage: null, historique_reconnu: null, nouvelle_charte: null,
  },
};

function stub(charter: Answer, action: Answer = { status: 201, body: { my_semos_charter: { ...CHARTER, gesture: null }, message: "Ton portefeuille Semos est ouvert. Bienvenue !" } }) {
  return stubSemos((url, method) => {
    if (url.endsWith("/my/semos/charter") && method === "GET") return charter;
    if ((url.endsWith("/my/semos/activation") || url.endsWith("/my/semos/charter_acceptance")) && method === "POST") return action;
    if (url.endsWith("/my/semos/wallet")) return { status: 200, body: { my_semos: MY_SEMOS } };
  });
}

const ok = (c: Partial<SemosCharter> = {}): Answer => ({ status: 200, body: { my_semos_charter: { ...structuredClone(CHARTER), ...c } } });

function renderPage() {
  const router = createMemoryRouter(routes, { initialEntries: ["/semos/charter"] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return router;
}

describe("La charte des Semos", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("activer : la charte article par article, le crédit, la case obligatoire, puis Mes Semos avec le message de la v1", async () => {
    const calls = stub(ok());
    const router = renderPage();
    await waitFocus("heading", { level: 1, name: "Activer mon portefeuille" });
    const list = screen.getByTestId("semos-charter");
    expect(within(list).getAllByRole("listitem")).toHaveLength(2);
    expect(within(list).getByRole("heading", { name: /Article 1\.\s*Ce que sont les Semos/ })).toBeInTheDocument();
    expect(screen.getByText("À l'activation, tu reçois 5 Semos pour commencer.")).toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Lire le guide des Semos" })).toHaveAttribute("href", "/semos/guide");

    // Sans la case : rien ne part, le focus va à la case, l'erreur la décrit.
    fireEvent.click(screen.getByRole("button", { name: "Activer mon portefeuille" }));
    const readCheckbox = screen.getByRole("checkbox", { name: "J'ai lu la charte des Semos (version 1) et je l'accepte." });
    await waitFor(() => expect(readCheckbox).toHaveFocus());
    expect(readCheckbox).toHaveAttribute("aria-invalid", "true");
    expect(readCheckbox).toHaveAccessibleDescription("Coche la case « J'ai lu la charte » avant de continuer.");
    expect(calls.some((a) => a.method === "POST")).toBe(false);

    fireEvent.click(readCheckbox);
    fireEvent.click(screen.getByRole("button", { name: "Activer mon portefeuille" }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/semos"));
    const post = calls.find((a) => a.method === "POST");
    expect(post?.url).toMatch(/\/my\/semos\/activation$/);
    expect(post?.body).toEqual({ charter_version: 1, confirm: true });
    // Le message voyage dans l'état de navigation, que la Shell (`NavigationMessage`)
    // lit puis efface aussitôt : on vérifie ce qu'elle affiche et annonce, pas l'état
    // de passage, qui peut déjà être vidé quand le chemin a changé.
    await waitFor(() => expect(screen.getByTestId("message-navigation")).toHaveTextContent("Ton portefeuille Semos est ouvert. Bienvenue !"));
  });

  it("« Réessayer » reste monté pendant le nouvel essai, puis le focus va au titre de la charte", async () => {
    let relacher: () => void = () => {};
    const retained = new Promise<void>((r) => (relacher = r));
    let attempts = 0;
    stubSemos((url, method) => {
      if (!url.endsWith("/my/semos/charter") || method !== "GET") return undefined;
      attempts += 1;
      return attempts === 1 ? { status: 422, body: { error: { code: "boom" } } } : retained.then(() => ok());
    });
    renderPage();
    const button = await screen.findByRole("button", { name: "Réessayer" });
    expect(screen.getByRole("alert")).toHaveTextContent("Impossible de charger la charte.");
    button.focus();
    fireEvent.click(button);
    // Pendant l'essai : le même bouton, occupé, garde le focus (jamais <body>).
    await waitFor(() => expect(button).toHaveAttribute("aria-disabled", "true"));
    expect(document.activeElement).toBe(button);
    expect(screen.queryByText("Chargement de la charte…")).toBeNull();
    relacher();
    await waitFocus("heading", { level: 1, name: "Activer mon portefeuille" });
    expect(screen.queryByRole("button", { name: "Réessayer" })).toBeNull();
  });

  it("une nouvelle version : le dire, et accepter part vers l'accord de la nouvelle version", async () => {
    const calls = stub(ok({ gesture: "accept", version: 2, initial_credit_cents: null, accepted: { version: 1, on: "2026-10-01", text: "Tu as accepté la version 1 le 1 octobre 2026." } }), {
      status: 200,
      body: { my_semos_charter: { ...CHARTER, gesture: null }, message: "Merci, ton accord à la nouvelle version de la charte est enregistré." },
    });
    const router = renderPage();
    await waitFocus("heading", { level: 1, name: "La charte des Semos" });
    expect(await screen.findByText("Version 2")).toBeInTheDocument();
    expect(screen.getByRole("region", { name: "Une nouvelle version de la charte (version 2)" })).toBeInTheDocument();
    expect(screen.getByTestId("semos-acceptance")).toHaveTextContent("Tu as accepté la version 1 le 1 octobre 2026.");
    expect(screen.queryByText(/tu reçois/)).toBeNull();
    fireEvent.click(screen.getByRole("checkbox", { name: "J'ai lu la charte des Semos (version 2) et je l'accepte." }));
    fireEvent.click(screen.getByRole("button", { name: "J'accepte la nouvelle version" }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/semos"));
    expect(calls.find((a) => a.method === "POST")?.url).toMatch(/\/my\/semos\/charter_acceptance$/);
  });

  it("relire seulement : ni case ni bouton quand rien n'est attendu", async () => {
    stub(ok({ gesture: null, initial_credit_cents: null, accepted: { version: 1, on: "2026-10-01", text: "Tu as accepté la version 1 le 1 octobre 2026." } }));
    renderPage();
    await waitFocus("heading", { level: 1, name: "La charte des Semos" });
    expect(await screen.findByTestId("semos-acceptance")).toBeInTheDocument();
    expect(screen.queryByRole("checkbox")).toBeNull();
    expect(screen.queryByRole("button", { name: /Activer|J'accepte/ })).toBeNull();
    expect(screen.getByRole("link", { name: "Mes Semos" })).toHaveAttribute("href", "/semos");
  });

  it("un refus du serveur (prise d'identité) : l'alerte dit son message et prend le focus", async () => {
    stub(ok(), { status: 403, body: { error: { code: "impersonation_refused", message: "Accepter la charte est un geste personnel. Seul le membre peut le faire depuis son propre portail." } } });
    const router = renderPage();
    await waitFocus("heading", { level: 1, name: "Activer mon portefeuille" });
    fireEvent.click(screen.getByRole("checkbox"));
    fireEvent.click(screen.getByRole("button", { name: "Activer mon portefeuille" }));
    const alert = await screen.findByText("Accepter la charte est un geste personnel. Seul le membre peut le faire depuis son propre portail.");
    expect(alert).toHaveAttribute("role", "alert");
    await waitFor(() => expect(alert).toHaveFocus());
    expect(router.state.location.pathname).toBe("/semos/charter");
  });

  it("les Semos pas encore ouverts, ou réservé aux membres", async () => {
    stub({ status: 404, body: { error: { code: "not_open" } } });
    renderPage();
    expect(await screen.findByTestId("semos-charter-not-open")).toHaveTextContent("Les Semos ne sont pas encore ouverts.");
    cleanup();
    vi.unstubAllGlobals();
    stub({ status: 403, body: { error: { code: "asbl_members_only" } } });
    renderPage();
    expect(await screen.findByText("Cet espace est réservé aux membres de l'association.")).toBeInTheDocument();
  });
});
