import { cleanup, fireEvent, screen, waitFor, within } from "@testing-library/react";
import { afterEach, describe, expect, it, vi } from "vitest";
import { renderPage, stub } from "../../test/hubSimples";

const annonce = () => screen.getByTestId("reglages-annonce");
const ecritures = <T extends { method: string }>(appels: T[]) => appels.filter((a) => a.method !== "GET");

describe("Réglages du hub : réglages simples", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("un membre non admin voit l'accès réservé, sans lire les réglages", async () => {
    const { appels } = stub({ role: "member" });
    renderPage("/hub/reglages/langue");
    expect(await screen.findByRole("heading", { name: "Accès réservé" })).toBeInTheDocument();
    expect(appels.some((a) => a.url.includes("/my/hub/reglages/"))).toBe(false);
  });

  it("Langue : la langue par défaut s'enregistre par /hub_settings/locale et s'annonce", async () => {
    const { appels } = stub();
    renderPage("/hub/reglages/langue");
    const choix = await screen.findByLabelText("Langue par défaut du hub");
    expect(screen.getByRole("heading", { level: 1, name: "Langue" })).toBeInTheDocument();
    expect(screen.getByTestId("entree-langue")).toHaveAttribute("aria-current", "page");
    fireEvent.change(choix, { target: { value: "en" } });
    fireEvent.click(screen.getByTestId("langue-enregistrer"));
    await waitFor(() => expect(annonce()).toHaveTextContent("Langue par défaut enregistrée : English."));
    expect(ecritures(appels)).toEqual([{ url: "/api/v1/hub_settings/locale", method: "PATCH", body: { default_locale: "en" } }]);
  });

  it("Finances : un seuil hors bornes est refusé et focalisé sans appel ; sinon les deux champs partent", async () => {
    const { appels } = stub();
    renderPage("/hub/reglages/finances");
    const mois = await screen.findByLabelText("Seuil de sécurité (mois de charges courantes)");
    expect(mois).toHaveValue("3");
    expect(screen.getByLabelText("Taux horaire de référence du Design Lab (€ HT)")).toHaveAttribute("placeholder", "Non fixé");
    fireEvent.change(mois, { target: { value: "30" } });
    fireEvent.click(screen.getByTestId("finances-enregistrer"));
    const refus = await screen.findByTestId("reglages-refus");
    expect(refus).toHaveTextContent("Le seuil de sécurité va de 0,5 à 24 mois.");
    await waitFor(() => expect(refus).toHaveFocus());
    expect(ecritures(appels)).toHaveLength(0);

    fireEvent.change(mois, { target: { value: "4,5" } });
    fireEvent.change(screen.getByLabelText("Taux horaire de référence du Design Lab (€ HT)"), { target: { value: "85" } });
    fireEvent.click(screen.getByTestId("finances-enregistrer"));
    await waitFor(() => expect(annonce()).toHaveTextContent("Réglages des Finances enregistrés."));
    expect(ecritures(appels)[0]).toEqual({ url: "/api/v1/hub_settings/finances", method: "PATCH", body: { safety_months: "4.5", reference_hourly_rate_euros: "85" } });
  });

  it("Fiscalité : le plafond légal dépassé est dit ; un refus du modèle s'affiche et prend le focus", async () => {
    stub({ reponses: { "PATCH /api/v1/hub_settings/fiscality": [{ error: { code: "invalid", messages: ["Taux de TVA invalide"] } }, 422] } });
    renderPage("/hub/reglages/fiscalite");
    expect(await screen.findByTestId("fiscalite-plafond")).toHaveTextContent("Au-dessus du plafond légal de 0,4326 € par km");
    fireEvent.change(screen.getByLabelText("Taux de TVA (%)"), { target: { value: "abc" } });
    fireEvent.click(screen.getByTestId("fiscalite-enregistrer"));
    const refus = await screen.findByTestId("reglages-refus");
    expect(refus).toHaveTextContent("Taux de TVA invalide");
    await waitFor(() => expect(refus).toHaveFocus());
  });

  it("Écran d'accueil : l'état, qui attend encore, et l'interrupteur", async () => {
    const { appels } = stub();
    renderPage("/hub/reglages/accueil");
    expect(await screen.findByTestId("accueil-etat")).toHaveTextContent("Éteint");
    expect(screen.getByTestId("accueil-nombre")).toHaveTextContent("2 personnes ne sont pas encore entrées.");
    expect(screen.queryByTestId("accueil-adresse")).toBeNull();
    fireEvent.click(screen.getByRole("button", { name: "Allumer l'écran" }));
    await waitFor(() => expect(annonce()).toHaveTextContent("L'écran d'accueil est allumé."));
    expect(ecritures(appels)).toEqual([{ url: "/api/v1/hub_settings/welcome_screen", method: "PATCH", body: { enabled: true } }]);
  });

  it("Google Agenda : le compte, la configuration manquante, et l'interrupteur", async () => {
    const { appels } = stub();
    renderPage("/hub/reglages/google");
    expect(await screen.findByTestId("google-compte")).toHaveTextContent("agenda@exemple.org");
    expect(screen.getByTestId("google-config")).toHaveTextContent("rien ne partira");
    fireEvent.click(within(screen.getByRole("main")).getByRole("button", { name: "Allumer" }));
    await waitFor(() => expect(annonce()).toHaveTextContent("La synchronisation Google Agenda est allumée pour ce hub."));
    expect(ecritures(appels)).toEqual([{ url: "/api/v1/hub_settings/google_calendar", method: "PATCH", body: { enabled: true } }]);
    expect(document.body.textContent).not.toContain("—");
  });
});
