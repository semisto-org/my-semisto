import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { NovaReseau } from "../../api/networkNova";
import { attendreFocus } from "../../test/attentes";
import { envoyerFichier } from "../../api/envoiDirect";
import { repondreSommaireVide } from "../../test/sommaireVide";

// L'envoi direct : les octets ne partent pas en test. « attente… » ne finit jamais (un fichier encore en route).
vi.mock("../../api/envoiDirect", async (original) => ({
  ...(await original<typeof import("../../api/envoiDirect")>()),
  envoyerFichier: vi.fn((file: File) => (file.name.startsWith("attente") ? new Promise<string>(() => {}) : Promise.resolve(`signed-${file.name}`))),
}));

const me = {
  me: {
    id: 1,
    name: "Léa Martin",
    first_name: "Léa",
    last_name: "Martin",
    email: "lea@exemple.org",
    kind: "human",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "admin", default: true }],
    grants: [],
  },
};

const DONNEES: NovaReseau = {
  skills: [
    {
      id: 1,
      title: "Comment fonctionne Terranova",
      usage: "Pour se repérer",
      enabled: true,
      updated_on: "2026-11-30",
      body_html: "<p>Tout est un Recording.</p>",
      body_source_html: "<p>Tout est un Recording.</p>",
    },
    {
      id: 2,
      title: "Savoir en pause",
      usage: null,
      enabled: false,
      updated_on: "2026-11-02",
      body_html: "<p>Repos.</p>",
      body_source_html: null,
    },
  ],
  repos: [{ id: 5, url: "https://github.com/semisto/nova-skills", enabled: true, has_token: true }],
  max_body: 20000,
};

type Appel = { url: string; method: string; body: unknown };

function stub({ lire = { status: 200, json: { network_nova: DONNEES } as unknown }, ecrire = { status: 200, json: {} as unknown } } = {}) {
  const appels: Appel[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      if (url.endsWith("/me")) return Promise.resolve(new Response(JSON.stringify(me), { status: 200 }));
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      if (init?.method && init.method !== "GET") {
        appels.push({ url, method: init.method, body: init.body ? JSON.parse(String(init.body)) : null });
        if (ecrire.status === 204) return Promise.resolve(new Response(null, { status: 204 }));
        return Promise.resolve(new Response(JSON.stringify(ecrire.json), { status: ecrire.status }));
      }
      return Promise.resolve(new Response(JSON.stringify(lire.json), { status: lire.status }));
    }),
  );
  return appels;
}

function renderPage(entree = "/network/nova") {
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={createMemoryRouter(routes, { initialEntries: [entree] })} />
    </QueryClientProvider>,
  );
}

const annonce = () => screen.getByTestId("settings-announcement");

afterEach(() => {
  cleanup();
  vi.unstubAllGlobals();
});

describe("Les savoirs de Nova du réseau", () => {
  it("les savoirs (état, usage, date), un corps que l'éditeur ne garde pas se lit sans se réécrire, les dépôts disent s'ils ont un jeton sans le montrer", async () => {
    stub();
    renderPage();
    await waitFor(() => expect(document.activeElement?.textContent).toBe("Savoirs de Nova"));
    const liste = screen.getByTestId("network-nova-skills-list");
    const [premier, second] = within(liste).getAllByTestId("network-nova-skill");
    expect(within(premier!).getByTestId("network-nova-skill-state").textContent).toBe("Actif");
    expect(premier!.textContent).toContain("Pour se repérer");
    expect(premier!.textContent).toContain("Modifié le 30 novembre 2026");
    expect(within(second!).getByTestId("network-nova-skill-state").textContent).toBe("Désactivé");
    expect(within(second!).getByRole("button", { name: "Modifier « Savoir en pause »" })).toBeInTheDocument();
    expect(document.querySelector('a[href*="nova_skills"]')).toBeNull();
    const depot = screen.getByTestId("network-nova-repo");
    expect(depot.textContent).toContain("https://github.com/semisto/nova-skills");
    expect(depot.textContent).toContain("(avec jeton)");
    expect(
      within(screen.getByRole("navigation", { name: "Fil d'Ariane" }))
        .getByRole("link", { name: "Réseau des hubs" })
        .getAttribute("href"),
    ).toBe("/network/hubs");
  });

  it("ajouter un savoir global : titre exigé, puis l'envoi et l'annonce ; le focus revient au bouton", async () => {
    const appels = stub({ ecrire: { status: 201, json: { nova_skill: { id: 9 } } } });
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Ajouter un savoir global" }));
    await attendreFocus("heading", { name: "Nouveau savoir du réseau" });
    fireEvent.click(within(screen.getByRole("form", { name: "Nouveau savoir du réseau" })).getByRole("button", { name: "Ajouter" }));
    const titre = screen.getByLabelText("Titre");
    await waitFor(() => expect(titre).toHaveFocus());
    expect(titre.getAttribute("aria-invalid")).toBe("true");
    expect(screen.getByRole("alert").textContent).toBe("Donne un titre.");
    expect(appels).toHaveLength(0);

    fireEvent.change(titre, { target: { value: "Semisto en bref" } });
    fireEvent.change(screen.getByLabelText("Quand l'utiliser (facultatif)"), { target: { value: "Toujours" } });
    fireEvent.click(within(screen.getByRole("form", { name: "Nouveau savoir du réseau" })).getByRole("button", { name: "Ajouter" }));
    await waitFor(() => expect(annonce()).toHaveTextContent("Savoir « Semisto en bref » ajouté pour tout le réseau."));
    expect(appels).toEqual([
      { url: "/api/v1/network/nova_skills", method: "POST", body: { nova_skill: { title: "Semisto en bref", usage: "Toujours", enabled: true, body: "" } } },
    ]);
    await attendreFocus("button", { name: "Ajouter un savoir global" });
  });

  it("un fichier se joint au savoir du réseau (envoi direct dans le hub de la session) ; encore en route, rien ne part", async () => {
    const appels = stub({ ecrire: { status: 201, json: { nova_skill: { id: 9 } } } });
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Ajouter un savoir global" }));
    await attendreFocus("heading", { name: "Nouveau savoir du réseau" });
    fireEvent.change(screen.getByLabelText("Titre"), { target: { value: "Plan du réseau" } });
    fireEvent.change(screen.getByTestId("joindre-fichier"), { target: { files: [new File(["x"], "plan.png", { type: "image/png" })] } });
    await waitFor(() => expect(envoyerFichier).toHaveBeenCalledWith(expect.objectContaining({ name: "plan.png" }), { hubId: null }));

    fireEvent.change(screen.getByTestId("joindre-fichier"), { target: { files: [new File(["x"], "attente.png", { type: "image/png" })] } });
    fireEvent.click(within(screen.getByRole("form", { name: "Nouveau savoir du réseau" })).getByRole("button", { name: "Ajouter" }));
    expect(await screen.findByRole("alert")).toHaveTextContent("Un fichier est encore en cours d'envoi : attends qu'il soit joint avant d'enregistrer.");
    expect(appels).toHaveLength(0);
  });

  it("modifier puis retirer un savoir : la question se pose dans la page, le retrait vaut pour tous les hubs", async () => {
    const appels = stub({ ecrire: { status: 204, json: null } });
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Modifier « Comment fonctionne Terranova »" }));
    await attendreFocus("heading", { name: "Modifier « Comment fonctionne Terranova »" });
    expect((screen.getByLabelText("Titre") as HTMLInputElement).value).toBe("Comment fonctionne Terranova");
    fireEvent.click(screen.getByTestId("network-nova-skill-remove"));
    const question = await screen.findByText("Retirer « Comment fonctionne Terranova » de tous les hubs ? Nova ne le saura plus nulle part.");
    await waitFor(() => expect(question).toHaveFocus());
    fireEvent.click(screen.getByRole("button", { name: "Retirer de tous les hubs" }));
    await waitFor(() => expect(annonce()).toHaveTextContent("« Comment fonctionne Terranova » retiré de tous les hubs."));
    expect(appels).toEqual([{ url: "/api/v1/network/nova_skills/1", method: "DELETE", body: null }]);
  });

  it("ajouter un dépôt : une adresse https exigée, puis l'envoi avec son jeton", async () => {
    const appels = stub({ ecrire: { status: 201, json: { nova_skill_repo: { id: 6 } } } });
    renderPage();
    const url = await screen.findByLabelText("Adresse du dépôt");
    fireEvent.change(url, { target: { value: "github.com/x" } });
    fireEvent.click(within(screen.getByRole("form", { name: "Ajouter un dépôt global" })).getByRole("button", { name: "Ajouter" }));
    await waitFor(() => expect(url).toHaveFocus());
    expect(url.getAttribute("aria-invalid")).toBe("true");
    expect(appels).toHaveLength(0);

    fireEvent.change(url, { target: { value: "https://github.com/semisto/autres" } });
    fireEvent.change(screen.getByLabelText("Jeton (dépôt privé)"), { target: { value: "jeton-fictif" } });
    fireEvent.click(within(screen.getByRole("form", { name: "Ajouter un dépôt global" })).getByRole("button", { name: "Ajouter" }));
    await waitFor(() => expect(annonce()).toHaveTextContent("Dépôt ajouté pour tout le réseau."));
    expect(appels).toEqual([
      {
        url: "/api/v1/network/nova_skill_repos",
        method: "POST",
        body: { nova_skill_repo: { repo_url: "https://github.com/semisto/autres", access_token: "jeton-fictif" } },
      },
    ]);
  });

  it("un dépôt refusé par le serveur : la raison du refus est dite, pas le repli", async () => {
    for (const json of [
      { error: { code: "invalid", messages: ["Ce dépôt est déjà enregistré."] } },
      { error: { code: "repo_already_registered", message: "Ce dépôt est déjà enregistré." } },
    ]) {
      stub({ ecrire: { status: 422, json } });
      renderPage();
      const url = await screen.findByLabelText("Adresse du dépôt");
      fireEvent.change(url, { target: { value: "https://github.com/semisto/nova-skills" } });
      fireEvent.click(within(screen.getByRole("form", { name: "Ajouter un dépôt global" })).getByRole("button", { name: "Ajouter" }));
      await waitFor(() => expect(screen.getByRole("alert")).toHaveTextContent("Ce dépôt est déjà enregistré."));
      // Le refus du serveur est attaché au champ : décrit, invalide, focalisé.
      expect(url).toHaveAttribute("aria-invalid", "true");
      expect(url).toHaveAccessibleDescription("Ce dépôt est déjà enregistré.");
      expect(url).toHaveFocus();
      cleanup();
      vi.unstubAllGlobals();
    }
  });

  it("une adresse qui n'est pas celle d'un dépôt GitHub est refusée avant l'envoi", async () => {
    const appels = stub({ ecrire: { status: 201, json: { nova_skill_repo: { id: 6 } } } });
    renderPage();
    const url = await screen.findByLabelText("Adresse du dépôt");
    fireEvent.change(url, { target: { value: "https://exemple.org/semisto/nova" } });
    fireEvent.click(within(screen.getByRole("form", { name: "Ajouter un dépôt global" })).getByRole("button", { name: "Ajouter" }));
    await waitFor(() => expect(url.getAttribute("aria-invalid")).toBe("true"));
    expect(appels).toHaveLength(0);
  });

  it("à qui n'est pas superadmin, la page le dit, sans « Réessayer » ; un échec garde « Réessayer »", async () => {
    stub({ lire: { status: 403, json: { error: { code: "forbidden" } } } });
    renderPage();
    expect((await screen.findByTestId("network-nova-refus")).textContent).toBe("Cette page est réservée aux superadmins.");
    expect(screen.queryByRole("button", { name: "Réessayer" })).toBeNull();
    cleanup();
    vi.unstubAllGlobals();

    stub({ lire: { status: 500, json: { error: { code: "boom" } } } });
    renderPage();
    const reessayer = await screen.findByRole("button", { name: "Réessayer" });
    reessayer.focus();
    fireEvent.click(reessayer);
    expect(screen.getByTestId("network-nova-echec").contains(document.activeElement)).toBe(true);
  });
});
