import { cleanup, fireEvent, screen, waitFor, within } from "@testing-library/react";
import { afterEach, describe, expect, it, vi } from "vitest";
import { renderPage, stub } from "../../test/hubSimples";

const ecritures = <T extends { method: string }>(appels: T[]) => appels.filter((a) => a.method !== "GET");

describe("Réglages du hub : Jetons API", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("les jetons du hub, leur personne, leurs interfaces et leur état ; le lien pour émettre le sien", async () => {
    stub();
    renderPage("/hub/reglages/jetons");
    const lignes = await screen.findAllByTestId("jeton");
    expect(lignes).toHaveLength(2);
    expect(lignes[0]).toHaveTextContent("Agenda partagé · Tom Dupont");
    expect(within(lignes[0]!).getByTestId("jeton-etat")).toHaveTextContent("Actif");
    expect(within(lignes[1]!).getByTestId("jeton-etat")).toHaveTextContent("Révoqué");
    expect(within(lignes[1]!).queryByRole("button", { name: /Révoquer/ })).toBeNull();
    expect(screen.getByRole("link", { name: "Émettre ton propre jeton, dans ton compte" })).toHaveAttribute("href", "/account/api_tokens");
  });

  it("révoquer se confirme dans la page : Échap n'envoie rien, puis un seul appel annoncé", async () => {
    const { appels } = stub({ reponses: { "DELETE /api/v1/my/hub/reglages/jetons/21": [{ jeton: { id: 21 } }, 200] } });
    renderPage("/hub/reglages/jetons");
    fireEvent.click(await screen.findByRole("button", { name: "Révoquer le jeton « Agenda partagé »" }));
    const question = await screen.findByText(/^Révoquer « Agenda partagé » \?/);
    await waitFor(() => expect(question).toHaveFocus());
    fireEvent.keyDown(question, { key: "Escape" });
    await waitFor(() => expect(screen.getByRole("button", { name: "Révoquer le jeton « Agenda partagé »" })).toHaveFocus());
    expect(ecritures(appels)).toHaveLength(0);

    fireEvent.click(screen.getByRole("button", { name: "Révoquer le jeton « Agenda partagé »" }));
    fireEvent.click(await screen.findByTestId("jeton-confirmer"));
    await waitFor(() => expect(screen.getByTestId("reglages-annonce")).toHaveTextContent("Jeton « Agenda partagé » révoqué."));
    expect(ecritures(appels)).toEqual([{ url: "/api/v1/my/hub/reglages/jetons/21", method: "DELETE", body: undefined }]);
    await waitFor(() => expect(screen.getAllByTestId("jeton-etat")[0]).toHaveFocus());
  });
});
