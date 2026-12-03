import { cleanup, fireEvent, screen, waitFor, within } from "@testing-library/react";
import { afterEach, describe, expect, it, vi } from "vitest";
import type { Comparaison } from "../../api/contactsFusion";
import { fiche, renderPage, stub } from "../../test/contactsFusion";

const choix = (p: URLSearchParams): Comparaison => ({
  groupes_doublons: 2,
  q: p.get("q") ?? "",
  perdant: null,
  suggestions: [],
  candidats: p.get("q") ? [fiche(7, "Chloé AUTRE")] : [fiche(5, "Alice EXEMPLE"), fiche(6, "Bruno EXEMPLE")],
  total: p.get("q") ? 1 : 140,
});

const comparaison = (p: URLSearchParams): Comparaison | number => {
  if (!p.get("contact_id")) return choix(p);
  if (p.get("contact_id") === "999") return 404;
  return {
    groupes_doublons: 2,
    q: p.get("q") ?? "",
    perdant: { ...fiche(5, "Alice EXEMPLE", { porte: ["1 inscription"], poids: 1 }), transfert: { inscriptions: 1, etiquettes: 2, liens: 0 } },
    suggestions: [fiche(6, "Alice EXEMPLE", { email: "alice@exemple.org" })],
    candidats: [fiche(8, "Denis EXEMPLE")],
    total: 1,
  };
};

describe("Contacts, fusionner deux fiches", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
    vi.restoreAllMocks();
  });

  it("d'abord la fiche en double : la liste, le compte, l'entrée vers les doublons", async () => {
    const router = (() => {
      stub({ comparaison });
      return renderPage("/contacts/fusion");
    })();
    const candidats = await screen.findAllByTestId("fusion-candidat");
    expect(screen.getByRole("heading", { level: 1 })).toHaveTextContent("Fusionner des contacts");
    expect(screen.getByTestId("fusion-compte")).toHaveTextContent("Les 2 premières fiches sur 140 : affine la recherche.");
    expect(screen.getByTestId("fusion-vers-doublons")).toHaveAttribute("href", "/contacts/doublons");
    expect(candidats[0]).toHaveAttribute("href", "/contacts/fusion?contact_id=5");
    fireEvent.click(candidats[0]!);
    await waitFor(() => expect(router.state.location.search).toBe("?contact_id=5"));
    expect(await screen.findByTestId("fusion-perdant")).toHaveTextContent("Alice EXEMPLE");
    // L'étape change : le focus va à son titre, jamais sur BODY.
    await waitFor(() => expect(screen.getByRole("heading", { name: "Fiche fusionnée puis supprimée : Alice EXEMPLE" })).toHaveFocus());

    fireEvent.click(screen.getByRole("link", { name: "Choisir une autre fiche à fusionner" }));
    await waitFor(() => expect(router.state.location.search).toBe(""));
    await screen.findAllByTestId("fusion-candidat");
    await waitFor(() => expect(screen.getByRole("heading", { level: 1 })).toHaveFocus());
  });

  it("au premier chargement d'une comparaison, le focus ne bouge pas", async () => {
    stub({ comparaison });
    renderPage("/contacts/fusion?contact_id=5");
    await screen.findByTestId("fusion-perdant");
    expect(document.activeElement).toBe(document.body);
  });

  it("Échap ferme la confirmation sans rien envoyer et rend le focus au bouton", async () => {
    const appels = stub({ comparaison });
    renderPage("/contacts/fusion?contact_id=5");
    fireEvent.click(await screen.findByTestId("fusion-lancer"));
    const question = await screen.findByRole("heading", { name: /^Fusionner « Alice EXEMPLE »/ });
    await waitFor(() => expect(question).toHaveFocus());
    fireEvent.keyDown(question, { key: "Escape" });
    await waitFor(() => expect(screen.getByTestId("fusion-lancer")).toHaveFocus());
    expect(screen.queryByTestId("confirmer-fusion")).toBeNull();
    expect(appels.some((a) => a.method === "POST")).toBe(false);
  });

  it("la comparaison : la fiche supprimée et ce qui passe, la suggestion choisie d'abord", async () => {
    stub({ comparaison });
    renderPage("/contacts/fusion?contact_id=5");
    const perdant = await screen.findByTestId("fusion-perdant");
    expect(perdant).toHaveTextContent("Fiche fusionnée puis supprimée");
    expect(screen.getByRole("heading", { level: 2, name: "Fiche fusionnée puis supprimée : Alice EXEMPLE" })).toHaveAttribute("id", "perdant-titre");
    expect(perdant).toHaveTextContent("1 inscription passe sur la fiche gardée");
    expect(perdant).toHaveTextContent("2 étiquettes passent sur la fiche gardée");
    expect(perdant).toHaveTextContent("Aucun lien à reprendre");
    const suggestions = screen.getByTestId("fusion-suggestions");
    expect(within(suggestions).getByRole("radio")).toBeChecked();
    expect(within(screen.getByTestId("fusion-candidats")).getByRole("radio")).not.toBeChecked();
  });

  it("confirmée : un seul appel, la fiche gardée et le message", async () => {
    const appels = stub({ comparaison });
    renderPage("/contacts/fusion?contact_id=5");
    fireEvent.click(within(await screen.findByTestId("fusion-candidats")).getByRole("radio"));
    fireEvent.click(screen.getByTestId("fusion-lancer"));
    const question = await screen.findByRole("heading", { name: "Fusionner « Alice EXEMPLE » dans « Denis EXEMPLE » ?" });
    await waitFor(() => expect(question).toHaveFocus());
    expect(appels.some((a) => a.method === "POST")).toBe(false);
    fireEvent.click(screen.getByTestId("confirmer-fusion-oui"));

    const fait = await screen.findByTestId("fusion-faite");
    expect(fait).toHaveTextContent("1 fiche fusionnée dans « Alice EXEMPLE ».");
    await waitFor(() => expect(fait).toHaveFocus());
    const post = appels.filter((a) => a.method === "POST");
    expect(post).toHaveLength(1);
    expect(post[0]!.corps).toEqual({ garder_id: 8, absorber_ids: [5] });
    expect(screen.getByRole("link", { name: "Ouvrir la fiche gardée" })).toHaveAttribute("href", "/contacto/contacts/8");
  });

  it("une fiche d'un autre hub, ou disparue : introuvable, avec un chemin pour repartir", async () => {
    stub({ comparaison });
    renderPage("/contacts/fusion?contact_id=999");
    expect(await screen.findByText("Fiche introuvable")).toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Choisir une autre fiche" })).toHaveAttribute("href", "/contacts/fusion");
  });

  it("un refus du serveur : dit, focalisé, rien n'est perdu à l'écran", async () => {
    stub({ comparaison, fusion: 422 });
    renderPage("/contacts/fusion?contact_id=5");
    fireEvent.click(await screen.findByTestId("fusion-lancer"));
    fireEvent.click(await screen.findByTestId("confirmer-fusion-oui"));
    const alerte = await screen.findByTestId("fusion-erreur");
    expect(alerte).toHaveTextContent("les deux contacts doivent être du même type");
    await waitFor(() => expect(alerte).toHaveFocus());
    expect(screen.getByTestId("fusion-perdant")).toBeInTheDocument();
  });
});
