import { cleanup, fireEvent, screen, waitFor, within } from "@testing-library/react";
import { afterEach, describe, expect, it, vi } from "vitest";
import type { Comparison } from "../../api/contactsMerge";
import { record, renderPage, stub } from "../../test/contactsMerge";
import { waitFocus } from "../../test/waitFor";

const choice = (p: URLSearchParams): Comparison => ({
  groupes_doublons: 2,
  q: p.get("q") ?? "",
  perdant: null,
  suggestions: [],
  candidats: p.get("q") ? [record(7, "Chloé AUTRE")] : [record(5, "Alice EXEMPLE"), record(6, "Bruno EXEMPLE")],
  total: p.get("q") ? 1 : 140,
});

const comparison = (p: URLSearchParams): Comparison | number => {
  if (!p.get("contact_id")) return choice(p);
  if (p.get("contact_id") === "999") return 404;
  return {
    groupes_doublons: 2,
    q: p.get("q") ?? "",
    perdant: { ...record(5, "Alice EXEMPLE", { porte: ["1 inscription"], poids: 1 }), transfert: { inscriptions: 1, etiquettes: 2, liens: 0 } },
    suggestions: [record(6, "Alice EXEMPLE", { email: "alice@exemple.org" })],
    candidats: [record(8, "Denis EXEMPLE")],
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
      stub({ comparison });
      return renderPage("/contacts/merge");
    })();
    const candidates = await screen.findAllByTestId("fusion-candidat");
    expect(screen.getByRole("heading", { level: 1 })).toHaveTextContent("Fusionner des contacts");
    expect(screen.getByTestId("fusion-compte")).toHaveTextContent("Les 2 premières fiches sur 140 : affine la recherche.");
    expect(screen.getByTestId("fusion-vers-doublons")).toHaveAttribute("href", "/contacts/duplicates");
    expect(candidates[0]).toHaveAttribute("href", "/contacts/merge?contact_id=5");
    fireEvent.click(candidates[0]!);
    await waitFor(() => expect(router.state.location.search).toBe("?contact_id=5"));
    expect(await screen.findByTestId("fusion-perdant")).toHaveTextContent("Alice EXEMPLE");
    // L'étape change : le focus va à son titre, jamais sur BODY.
    await waitFocus("heading", { name: "Fiche fusionnée puis supprimée : Alice EXEMPLE" });

    fireEvent.click(screen.getByRole("link", { name: "Choisir une autre fiche à fusionner" }));
    await waitFor(() => expect(router.state.location.search).toBe(""));
    await screen.findAllByTestId("fusion-candidat");
    await waitFocus("heading", { level: 1 });
  });

  it("au premier chargement d'une comparaison, le focus ne bouge pas", async () => {
    stub({ comparison });
    renderPage("/contacts/merge?contact_id=5");
    await screen.findByTestId("fusion-perdant");
    expect(document.activeElement).toBe(document.body);
  });

  it("Échap ferme la confirmation sans rien envoyer et rend le focus au bouton", async () => {
    const calls = stub({ comparison });
    renderPage("/contacts/merge?contact_id=5");
    fireEvent.click(await screen.findByTestId("fusion-lancer"));
    const question = await screen.findByRole("heading", { name: /^Fusionner « Alice EXEMPLE »/ });
    await waitFor(() => expect(question).toHaveFocus());
    fireEvent.keyDown(question, { key: "Escape" });
    await waitFor(() => expect(screen.getByTestId("fusion-lancer")).toHaveFocus());
    expect(screen.queryByTestId("confirmer-fusion")).toBeNull();
    expect(calls.some((a) => a.method === "POST")).toBe(false);
  });

  it("la comparaison : la fiche supprimée et ce qui passe, la suggestion choisie d'abord", async () => {
    stub({ comparison });
    renderPage("/contacts/merge?contact_id=5");
    const loser = await screen.findByTestId("fusion-perdant");
    expect(loser).toHaveTextContent("Fiche fusionnée puis supprimée");
    expect(screen.getByRole("heading", { level: 2, name: "Fiche fusionnée puis supprimée : Alice EXEMPLE" })).toHaveAttribute("id", "perdant-titre");
    expect(loser).toHaveTextContent("1 inscription passe sur la fiche gardée");
    expect(loser).toHaveTextContent("2 étiquettes passent sur la fiche gardée");
    expect(loser).toHaveTextContent("Aucun lien à reprendre");
    const suggestions = screen.getByTestId("fusion-suggestions");
    expect(within(suggestions).getByRole("radio")).toBeChecked();
    expect(within(screen.getByTestId("fusion-candidats")).getByRole("radio")).not.toBeChecked();
  });

  it("confirmée : un seul appel, la fiche gardée et le message", async () => {
    const calls = stub({ comparison });
    renderPage("/contacts/merge?contact_id=5");
    fireEvent.click(within(await screen.findByTestId("fusion-candidats")).getByRole("radio"));
    fireEvent.click(screen.getByTestId("fusion-lancer"));
    const question = await screen.findByRole("heading", { name: "Fusionner « Alice EXEMPLE » dans « Denis EXEMPLE » ?" });
    await waitFor(() => expect(question).toHaveFocus());
    expect(calls.some((a) => a.method === "POST")).toBe(false);
    fireEvent.click(screen.getByTestId("confirmer-fusion-oui"));

    const done = await screen.findByTestId("fusion-faite");
    expect(done).toHaveTextContent("1 fiche fusionnée dans « Alice EXEMPLE ».");
    await waitFor(() => expect(done).toHaveFocus());
    const post = calls.filter((a) => a.method === "POST");
    expect(post).toHaveLength(1);
    expect(post[0]!.corps).toEqual({ garder_id: 8, absorber_ids: [5] });
    expect(screen.getByRole("link", { name: "Ouvrir la fiche gardée" })).toHaveAttribute("href", "/contacto/contacts/8");
  });

  it("une fiche d'un autre hub, ou disparue : introuvable, avec un chemin pour repartir", async () => {
    stub({ comparison });
    renderPage("/contacts/merge?contact_id=999");
    expect(await screen.findByText("Fiche introuvable")).toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Choisir une autre fiche" })).toHaveAttribute("href", "/contacts/merge");
  });

  it("un refus du serveur : dit, focalisé, rien n'est perdu à l'écran", async () => {
    stub({ comparison, fusion: 422 });
    renderPage("/contacts/merge?contact_id=5");
    fireEvent.click(await screen.findByTestId("fusion-lancer"));
    fireEvent.click(await screen.findByTestId("confirmer-fusion-oui"));
    const alert = await screen.findByTestId("fusion-erreur");
    expect(alert).toHaveTextContent("les deux contacts doivent être du même type");
    await waitFor(() => expect(alert).toHaveFocus());
    expect(screen.getByTestId("fusion-perdant")).toBeInTheDocument();
  });
});
