import { cleanup, fireEvent, screen, waitFor, within } from "@testing-library/react";
import { afterEach, describe, expect, it, vi } from "vitest";
import { renderPage, stub } from "../../test/hubSimples";

const annonce = () => screen.getByTestId("reglages-annonce");
const ecritures = <T extends { method: string }>(appels: T[]) => appels.filter((a) => a.method !== "GET");

describe("Réglages du hub : Nova", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("les propositions, les savoirs, ceux du réseau et les dépôts ; jamais le jeton d'un dépôt", async () => {
    stub();
    renderPage("/hub/reglages/nova");
    const propositions = await screen.findByTestId("nova-propositions");
    expect(within(propositions).getByText("Proposé le 2 novembre 2026, en parlant avec Tom Dupont")).toBeInTheDocument();
    expect(within(propositions).getByText("Tarif des stages : le détail")).toBeInTheDocument();
    const savoirs = screen.getByTestId("nova-savoirs");
    expect(within(savoirs).getByText("(coupé)")).toBeInTheDocument();
    expect(within(savoirs).getByRole("link", { name: "Modifier « Ancien tarif » dans l'ancienne interface" })).toHaveAttribute("href", "/hub_settings/nova_skills/3/edit");
    expect(screen.getByTestId("nova-globaux")).toHaveTextContent("Semisto en bref");
    expect(screen.getByText("Aucun gabarit : Nova rédige alors au plan par défaut (L'essentiel, Décisions, Par sujet).")).toBeInTheDocument();
    expect(screen.getByTestId("nova-depots")).toHaveTextContent("(avec jeton)");
    expect(document.body.textContent).not.toContain("—");
  });

  it("valider une proposition : un appel, annoncé", async () => {
    const { appels } = stub();
    renderPage("/hub/reglages/nova");
    fireEvent.click(await screen.findByRole("button", { name: "Valider « Tarif des stages »" }));
    await waitFor(() => expect(annonce()).toHaveTextContent("Savoir « Tarif des stages » validé"));
    expect(ecritures(appels)).toEqual([{ url: "/api/v1/hub_settings/nova_skills/1/approve", method: "PATCH", body: undefined }]);
  });

  it("refuser une proposition se confirme dans la page ; Échap annule et rend le focus", async () => {
    const { appels } = stub();
    renderPage("/hub/reglages/nova");
    const refuser = await screen.findByRole("button", { name: "Refuser « Tarif des stages »" });
    fireEvent.click(refuser);
    const question = await screen.findByText("Refuser « Tarif des stages » ? Il sera supprimé.");
    await waitFor(() => expect(question).toHaveFocus());
    fireEvent.keyDown(question, { key: "Escape" });
    await waitFor(() => expect(screen.getByRole("button", { name: "Refuser « Tarif des stages »" })).toHaveFocus());
    expect(ecritures(appels)).toHaveLength(0);

    fireEvent.click(screen.getByRole("button", { name: "Refuser « Tarif des stages »" }));
    fireEvent.click(await screen.findByTestId("nova-refuser-oui"));
    await waitFor(() => expect(annonce()).toHaveTextContent("Savoir « Tarif des stages » refusé."));
    expect(ecritures(appels)).toEqual([{ url: "/api/v1/hub_settings/nova_skills/1", method: "DELETE", body: undefined }]);
  });

  it("ajouter un savoir : le formulaire prend le focus, un titre manquant est refusé, puis un seul appel ; Annuler rend le focus", async () => {
    const { appels } = stub();
    renderPage("/hub/reglages/nova");
    fireEvent.click(await screen.findByTestId("nova-ajouter-savoir"));
    const titre = await screen.findByRole("heading", { name: "Nouveau savoir" });
    await waitFor(() => expect(titre).toHaveFocus());
    expect(screen.queryByLabelText("Type de réunion")).toBeNull();
    fireEvent.click(screen.getByTestId("nova-enregistrer"));
    const erreur = await screen.findByTestId("nova-erreur");
    expect(erreur).toHaveTextContent("Donne un titre.");
    await waitFor(() => expect(erreur).toHaveFocus());
    expect(ecritures(appels)).toHaveLength(0);

    fireEvent.change(screen.getByLabelText("Titre"), { target: { value: "Accès au site" } });
    fireEvent.change(screen.getByLabelText("Quand l'utiliser (facultatif)"), { target: { value: "Pour venir" } });
    fireEvent.click(screen.getByTestId("nova-enregistrer"));
    await waitFor(() => expect(annonce()).toHaveTextContent("Savoir « Accès au site » ajouté."));
    expect(ecritures(appels)).toEqual([
      {
        url: "/api/v1/hub_settings/nova_skills",
        method: "POST",
        body: { nova_skill: { title: "Accès au site", usage: "Pour venir", kind: "savoir", meeting_type_id: null, body: "", enabled: true } },
      },
    ]);
    await waitFor(() => expect(screen.getByTestId("nova-ajouter-savoir")).toHaveFocus());
  });

  it("un gabarit vise un type de réunion ; modifier une proposition ne l'active pas", async () => {
    const { appels } = stub();
    renderPage("/hub/reglages/nova");
    fireEvent.click(await screen.findByTestId("nova-ajouter-gabarit"));
    await screen.findByRole("heading", { name: "Nouveau gabarit de compte rendu" });
    fireEvent.change(screen.getByLabelText("Titre"), { target: { value: "Compte rendu Semisto Day" } });
    fireEvent.change(screen.getByLabelText("Type de réunion"), { target: { value: "11" } });
    fireEvent.click(screen.getByTestId("nova-enregistrer"));
    await waitFor(() => expect(annonce()).toHaveTextContent("Gabarit « Compte rendu Semisto Day » ajouté."));
    await waitFor(() => expect(screen.getByTestId("nova-ajouter-gabarit")).toHaveFocus());
    expect((ecritures(appels)[0]!.body as { nova_skill: { kind: string; meeting_type_id: number } }).nova_skill).toMatchObject({ kind: "minutes_template", meeting_type_id: 11 });

    fireEvent.click(within(screen.getByTestId("nova-propositions")).getByRole("button", { name: "Modifier « Tarif des stages »" }));
    await screen.findByRole("heading", { name: "Modifier « Tarif des stages »" });
    expect(screen.queryByLabelText("Actif")).toBeNull();
    fireEvent.click(screen.getByTestId("nova-enregistrer"));
    await waitFor(() => expect(ecritures(appels)).toHaveLength(2));
    const corps = (ecritures(appels)[1]!.body as { nova_skill: Record<string, unknown> }).nova_skill;
    expect(ecritures(appels)[1]!.url).toBe("/api/v1/hub_settings/nova_skills/1");
    expect(corps).not.toHaveProperty("enabled");
    expect(corps.body).toBe("<p>Tarif des stages : le détail</p>");
  });

  it("un dépôt sans adresse https est refusé sans appel ; sinon il part avec son jeton", async () => {
    const { appels } = stub();
    renderPage("/hub/reglages/nova");
    fireEvent.change(await screen.findByLabelText("Adresse du dépôt"), { target: { value: "github.com/x" } });
    fireEvent.click(screen.getByTestId("depot-ajouter"));
    const refus = await screen.findByTestId("reglages-refus");
    await waitFor(() => expect(refus).toHaveFocus());
    expect(ecritures(appels)).toHaveLength(0);
    fireEvent.change(screen.getByLabelText("Adresse du dépôt"), { target: { value: "https://github.com/exemple/savoirs" } });
    fireEvent.change(screen.getByLabelText("Jeton (dépôt privé)"), { target: { value: "jeton-essai" } });
    fireEvent.click(screen.getByTestId("depot-ajouter"));
    await waitFor(() => expect(annonce()).toHaveTextContent("Dépôt ajouté."));
    expect(ecritures(appels)).toEqual([
      { url: "/api/v1/hub_settings/nova_skill_repos", method: "POST", body: { nova_skill_repo: { repo_url: "https://github.com/exemple/savoirs", access_token: "jeton-essai" } } },
    ]);
  });
});
