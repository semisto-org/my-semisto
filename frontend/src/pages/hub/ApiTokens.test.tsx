import { cleanup, fireEvent, screen, waitFor, within } from "@testing-library/react";
import { afterEach, describe, expect, it, vi } from "vitest";
import { renderPage, stub } from "../../test/hubSettings";
import { attendreFocus } from "../../test/attentes";

const writes = <T extends { method: string }>(calls: T[]) => calls.filter((a) => a.method !== "GET");

describe("Réglages du hub : Jetons API", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("les jetons du hub, leur personne, leurs interfaces et leur état ; le lien pour émettre le sien", async () => {
    stub();
    renderPage("/hub/settings/api-tokens");
    const rows = await screen.findAllByTestId("api-token");
    expect(rows).toHaveLength(2);
    expect(rows[0]).toHaveTextContent("Agenda partagé · Tom Dupont");
    expect(within(rows[0]!).getByTestId("api-token-state")).toHaveTextContent("Actif");
    expect(within(rows[1]!).getByTestId("api-token-state")).toHaveTextContent("Révoqué");
    expect(within(rows[1]!).queryByRole("button", { name: /Révoquer/ })).toBeNull();
    expect(screen.getByRole("link", { name: "Émettre ton propre jeton, dans ton compte" })).toHaveAttribute("href", "/account/api_tokens");
  });

  it("révoquer se confirme dans la page : Échap n'envoie rien, puis un seul appel annoncé", async () => {
    const { calls } = stub({ responses: { "DELETE /api/v1/my/hub/settings/api_tokens/21": [{ token: { id: 21 } }, 200] } });
    renderPage("/hub/settings/api-tokens");
    fireEvent.click(await screen.findByRole("button", { name: "Révoquer le jeton « Agenda partagé »" }));
    const question = await screen.findByText(/^Révoquer « Agenda partagé » \?/);
    await waitFor(() => expect(question).toHaveFocus());
    fireEvent.keyDown(question, { key: "Escape" });
    await attendreFocus("button", { name: "Révoquer le jeton « Agenda partagé »" });
    expect(writes(calls)).toHaveLength(0);

    fireEvent.click(screen.getByRole("button", { name: "Révoquer le jeton « Agenda partagé »" }));
    fireEvent.click(await screen.findByTestId("api-token-confirm"));
    await waitFor(() => expect(screen.getByTestId("settings-announcement")).toHaveTextContent("Jeton « Agenda partagé » révoqué."));
    expect(writes(calls)).toEqual([{ url: "/api/v1/my/hub/settings/api_tokens/21", method: "DELETE", body: undefined }]);
    await waitFor(() => expect(screen.getAllByTestId("api-token-state")[0]).toHaveFocus());
  });
});
