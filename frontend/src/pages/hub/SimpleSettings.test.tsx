import { cleanup, fireEvent, screen, waitFor, within } from "@testing-library/react";
import { afterEach, describe, expect, it, vi } from "vitest";
import { renderPage, stub } from "../../test/hubSettings";

const announcement = () => screen.getByTestId("settings-announcement");
const writes = <T extends { method: string }>(calls: T[]) => calls.filter((a) => a.method !== "GET");

describe("Réglages du hub : réglages simples", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("un membre non admin voit l'accès réservé, sans lire les réglages", async () => {
    const { calls } = stub({ role: "member" });
    renderPage("/hub/settings/language");
    expect(await screen.findByRole("heading", { name: "Accès réservé" })).toBeInTheDocument();
    expect(calls.some((a) => a.url.includes("/my/hub/settings/"))).toBe(false);
  });

  it("Langue : la langue par défaut s'enregistre par /hub_settings/locale et s'annonce", async () => {
    const { calls } = stub();
    renderPage("/hub/settings/language");
    const choice = await screen.findByLabelText("Langue par défaut du hub");
    expect(screen.getByRole("heading", { level: 1, name: "Langue" })).toBeInTheDocument();
    expect(screen.getByTestId("entree-language")).toHaveAttribute("aria-current", "page");
    fireEvent.change(choice, { target: { value: "en" } });
    fireEvent.click(screen.getByTestId("language-save"));
    await waitFor(() => expect(announcement()).toHaveTextContent("Langue par défaut enregistrée : English."));
    // Le même succès, une seconde fois, change le texte du statut pour être relu.
    const first = announcement().textContent;
    fireEvent.click(screen.getByTestId("language-save"));
    await waitFor(() => expect(announcement().textContent).not.toBe(first));
    expect(announcement()).toHaveTextContent("Langue par défaut enregistrée : English.");
    expect(writes(calls)).toEqual([
      { url: "/api/v1/hub_settings/locale", method: "PATCH", body: { default_locale: "en" } },
      { url: "/api/v1/hub_settings/locale", method: "PATCH", body: { default_locale: "en" } },
    ]);
  });

  it("Finances : un seuil hors bornes est refusé et focalisé sans appel ; sinon les deux champs partent", async () => {
    const { calls } = stub();
    renderPage("/hub/settings/finances");
    const months = await screen.findByLabelText("Seuil de sécurité (mois de charges courantes)");
    expect(months).toHaveValue("3");
    expect(screen.getByLabelText("Taux horaire de référence du Design Lab (€ HT)")).toHaveAttribute("placeholder", "Non fixé");
    fireEvent.change(months, { target: { value: "30" } });
    fireEvent.click(screen.getByTestId("finances-save"));
    await waitFor(() => expect(months).toHaveFocus());
    expect(months).toHaveAttribute("aria-invalid", "true");
    expect(months).toHaveAccessibleDescription(expect.stringContaining("Le seuil de sécurité va de 0,5 à 24 mois, par demi-mois."));
    expect(screen.queryByTestId("settings-refusal")).toBeNull();
    expect(writes(calls)).toHaveLength(0);

    fireEvent.change(months, { target: { value: "4,5" } });
    fireEvent.change(screen.getByLabelText("Taux horaire de référence du Design Lab (€ HT)"), { target: { value: "85" } });
    fireEvent.click(screen.getByTestId("finances-save"));
    await waitFor(() => expect(announcement()).toHaveTextContent("Réglages des Finances enregistrés."));
    expect(writes(calls)[0]).toEqual({ url: "/api/v1/hub_settings/finances", method: "PATCH", body: { safety_months: "4.5", reference_hourly_rate_euros: "85,00" } });
  });

  it("Finances : un taux horaire illisible, nul, négatif ou hors bornes est refusé sans appel ; vide, il redevient non fixé", async () => {
    const { calls } = stub();
    renderPage("/hub/settings/finances");
    const rate = await screen.findByLabelText("Taux horaire de référence du Design Lab (€ HT)");
    for (const input of ["abc", "0", "-50", "1 250"]) {
      fireEvent.change(rate, { target: { value: input } });
      fireEvent.click(screen.getByTestId("finances-save"));
      await waitFor(() => expect(rate).toHaveAccessibleDescription(expect.stringContaining("doit être un montant en euros, de 1 € à 1 000 €")));
      await waitFor(() => expect(rate).toHaveFocus());
      expect(rate).toHaveAttribute("aria-invalid", "true");
    }
    fireEvent.change(screen.getByLabelText("Seuil de sécurité (mois de charges courantes)"), { target: { value: "4,3" } });
    fireEvent.change(rate, { target: { value: "62,5" } });
    fireEvent.click(screen.getByTestId("finances-save"));
    const months = screen.getByLabelText("Seuil de sécurité (mois de charges courantes)");
    await waitFor(() => expect(months).toHaveAccessibleDescription(expect.stringContaining("va de 0,5 à 24 mois")));
    await waitFor(() => expect(months).toHaveFocus());
    expect(rate).not.toHaveAttribute("aria-invalid");
    expect(writes(calls)).toHaveLength(0);

    fireEvent.change(screen.getByLabelText("Seuil de sécurité (mois de charges courantes)"), { target: { value: "3" } });
    fireEvent.change(rate, { target: { value: "  " } });
    fireEvent.click(screen.getByTestId("finances-save"));
    await waitFor(() => expect(announcement()).toHaveTextContent("Réglages des Finances enregistrés."));
    expect(writes(calls)).toEqual([{ url: "/api/v1/hub_settings/finances", method: "PATCH", body: { safety_months: "3", reference_hourly_rate_euros: "" } }]);
  });

  it("Fiscalité : retirer un taux qu'une pièce porte encore est refusé, l'alerte le nomme ; « 5,5 » est refusé sans appel", async () => {
    const message = "La liste des taux de TVA ne peut pas perdre le taux 6 % : 3 pièces ou produits du hub le portent encore";
    const { calls } = stub({ responses: { "PATCH /api/v1/hub_settings/fiscality": [{ error: { code: "invalid", messages: [message] } }, 422] } });
    renderPage("/hub/settings/taxes");
    const vat = await screen.findByLabelText("Taux de TVA (%)");
    fireEvent.change(vat, { target: { value: "0, 5,5, 21" } });
    fireEvent.click(screen.getByTestId("taxes-save"));
    await waitFor(() => expect(vat).toHaveAccessibleDescription(expect.stringContaining("« 5,5 »")));
    await waitFor(() => expect(vat).toHaveFocus());
    expect(vat).toHaveAttribute("aria-invalid", "true");
    expect(writes(calls)).toHaveLength(0);

    fireEvent.change(vat, { target: { value: "0, 12, 21" } });
    fireEvent.click(screen.getByTestId("taxes-save"));
    const refusal = await screen.findByText(message);
    await waitFor(() => expect(refusal).toHaveFocus());
    expect(vat).not.toHaveAttribute("aria-invalid");
    expect(writes(calls)).toHaveLength(1);
  });

  it("Fiscalité : un taux vide est refusé sur le champ", async () => {
    const { calls } = stub();
    renderPage("/hub/settings/taxes");
    const vat = await screen.findByLabelText("Taux de TVA (%)");
    fireEvent.change(vat, { target: { value: "  " } });
    fireEvent.click(screen.getByTestId("taxes-save"));
    await waitFor(() => expect(vat).toHaveFocus());
    expect(vat).toHaveAccessibleDescription(expect.stringContaining("Indique au moins un taux de TVA."));
    expect(writes(calls)).toHaveLength(0);
  });

  it("Fiscalité : le plafond légal dépassé est dit ; un refus du modèle s'affiche et prend le focus", async () => {
    stub({ responses: { "PATCH /api/v1/hub_settings/fiscality": [{ error: { code: "invalid", messages: ["Taux de TVA invalide"] } }, 422] } });
    renderPage("/hub/settings/taxes");
    expect(await screen.findByTestId("taxes-ceiling")).toHaveTextContent("Au-dessus du plafond légal de 0,4326 € par km");
    fireEvent.change(screen.getByLabelText("Taux de TVA (%)"), { target: { value: "abc" } });
    fireEvent.click(screen.getByTestId("taxes-save"));
    const refusal = await screen.findByTestId("settings-refusal");
    expect(refusal).toHaveTextContent("Taux de TVA invalide");
    await waitFor(() => expect(refusal).toHaveFocus());
  });

  it("Écran d'accueil : l'état, qui attend encore, et l'interrupteur", async () => {
    const { calls } = stub();
    renderPage("/hub/settings/welcome-screen");
    expect(await screen.findByTestId("welcome-screen-state")).toHaveTextContent("Éteint");
    expect(screen.getByTestId("welcome-screen-count")).toHaveTextContent("2 personnes ne sont pas encore entrées.");
    expect(screen.queryByTestId("welcome-screen-address")).toBeNull();
    fireEvent.click(screen.getByRole("button", { name: "Allumer l'écran" }));
    await waitFor(() => expect(announcement()).toHaveTextContent("L'écran d'accueil est allumé."));
    expect(writes(calls)).toEqual([{ url: "/api/v1/hub_settings/welcome_screen", method: "PATCH", body: { enabled: true } }]);
  });

  it("Google Agenda : le compte, la configuration manquante, et l'interrupteur", async () => {
    const { calls } = stub();
    renderPage("/hub/settings/google-calendar");
    expect(await screen.findByTestId("google-calendar-account")).toHaveTextContent("agenda@exemple.org");
    expect(screen.getByTestId("google-calendar-config")).toHaveTextContent("rien ne partira");
    fireEvent.click(within(screen.getByRole("main")).getByRole("button", { name: "Allumer" }));
    await waitFor(() => expect(announcement()).toHaveTextContent("La synchronisation Google Agenda est allumée pour ce hub."));
    expect(writes(calls)).toEqual([{ url: "/api/v1/hub_settings/google_calendar", method: "PATCH", body: { enabled: true } }]);
    expect(document.body.textContent).not.toContain("—");
  });
});
