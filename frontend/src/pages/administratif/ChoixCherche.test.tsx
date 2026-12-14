import { fireEvent, render, screen, waitFor } from "@testing-library/react";
import { afterEach, describe, expect, it, vi } from "vitest";
import { ChoixCherche } from "./ChoixCherche";

const chercher = () => Promise.resolve([{ libelle: null, options: [{ cle: "1", libelle: "Ferme Exemple" }] }]);

function place(top: number, hauteur: number) {
  vi.spyOn(HTMLElement.prototype, "getBoundingClientRect").mockReturnValue({ top, bottom: top + 44, left: 0, right: 200, width: 200, height: 44, x: 0, y: top, toJSON: () => ({}) } as DOMRect);
  Object.defineProperty(window, "innerHeight", { configurable: true, value: hauteur });
}

describe("ChoixCherche, la liste tient dans la fenêtre", () => {
  afterEach(() => vi.restoreAllMocks());

  it("assez de place dessous : la liste s'ouvre dessous, bornée à la fenêtre", async () => {
    place(100, 700);
    render(<ChoixCherche valeur="" libelle={null} chercher={chercher} onChoisir={() => {}} etiquette="Client" />);
    fireEvent.click(screen.getByRole("combobox", { name: "Client" }));
    const liste = await screen.findByRole("listbox", { name: "Client" });
    await waitFor(() => expect(liste.dataset.sens).toBe("bas"));
    expect(liste.style.maxHeight).toBe("288px");
  });

  it("au bas de la fenêtre (dernière rangée) : elle s'ouvre au-dessus du champ", async () => {
    place(600, 700);
    render(<ChoixCherche valeur="" libelle={null} chercher={chercher} onChoisir={() => {}} etiquette="Client" />);
    fireEvent.click(screen.getByRole("combobox", { name: "Client" }));
    const liste = await screen.findByRole("listbox", { name: "Client" });
    await waitFor(() => expect(liste.dataset.sens).toBe("haut"));
    expect(liste.className).toContain("bottom-full");
    expect(liste.style.maxHeight).toBe("288px");
  });
});

describe("ChoixCherche, créer à la volée (v1 : créer un fournisseur)", () => {
  afterEach(() => vi.restoreAllMocks());

  it("propose « Créer le contact » quand rien ne porte ce nom, puis choisit le contact créé", async () => {
    const creer = vi.fn().mockResolvedValue({ cle: "9", libelle: "Pépinière Neuve" });
    const onChoisir = vi.fn();
    render(<ChoixCherche valeur="" libelle={null} chercher={chercher} creer={creer} onChoisir={onChoisir} etiquette="Fournisseur" />);
    const champ = screen.getByRole("combobox", { name: "Fournisseur" });
    fireEvent.change(champ, { target: { value: "Pépinière Neuve" } });
    const proposition = await screen.findByRole("option", { name: "Créer le contact « Pépinière Neuve »" });
    fireEvent.click(proposition);
    await waitFor(() => expect(onChoisir).toHaveBeenCalledWith("9", "Pépinière Neuve"));
    expect(creer).toHaveBeenCalledWith("Pépinière Neuve");
  });

  it("ne le propose pas pour un nom déjà dans la liste, ni sans le prop creer", async () => {
    const creer = vi.fn();
    render(<ChoixCherche valeur="" libelle={null} chercher={chercher} creer={creer} onChoisir={() => {}} etiquette="Fournisseur" />);
    fireEvent.change(screen.getByRole("combobox", { name: "Fournisseur" }), { target: { value: "Ferme Exemple" } });
    await screen.findByRole("option", { name: "Ferme Exemple" });
    expect(screen.queryByRole("option", { name: /Créer le contact/ })).toBeNull();
  });

  it("un double Entrée ou un double clic sur « Créer le contact » n'envoie qu'une création", async () => {
    let fin: (c: { cle: string; libelle: string }) => void = () => {};
    const creer = vi.fn().mockReturnValue(new Promise((ok) => (fin = ok)));
    const onChoisir = vi.fn();
    const aucun = () => Promise.resolve([{ libelle: null, options: [] }]);
    render(<ChoixCherche valeur="" libelle={null} chercher={aucun} creer={creer} onChoisir={onChoisir} etiquette="Fournisseur" />);
    const champ = screen.getByRole("combobox", { name: "Fournisseur" });
    fireEvent.change(champ, { target: { value: "Pépinière Neuve" } });
    const proposition = await screen.findByRole("option", { name: "Créer le contact « Pépinière Neuve »" });
    fireEvent.keyDown(champ, { key: "Enter" });
    fireEvent.keyDown(champ, { key: "Enter" });
    fireEvent.click(proposition);
    fireEvent.click(proposition);
    expect(creer).toHaveBeenCalledTimes(1);
    fin({ cle: "9", libelle: "Pépinière Neuve" });
    await waitFor(() => expect(onChoisir).toHaveBeenCalledTimes(1));
    expect(onChoisir).toHaveBeenCalledWith("9", "Pépinière Neuve");
    expect(creer).toHaveBeenCalledTimes(1);
  });

  it("après un refus, la création peut être retentée", async () => {
    const creer = vi.fn().mockRejectedValueOnce(new Error("refus")).mockResolvedValue({ cle: "9", libelle: "Pépinière Neuve" });
    const onChoisir = vi.fn();
    const aucun = () => Promise.resolve([{ libelle: null, options: [] }]);
    render(<ChoixCherche valeur="" libelle={null} chercher={aucun} creer={creer} onChoisir={onChoisir} etiquette="Fournisseur" />);
    const champ = screen.getByRole("combobox", { name: "Fournisseur" });
    fireEvent.change(champ, { target: { value: "Pépinière Neuve" } });
    const proposition = await screen.findByRole("option", { name: "Créer le contact « Pépinière Neuve »" });
    fireEvent.click(proposition);
    await waitFor(() => expect(creer).toHaveBeenCalledTimes(1));
    await waitFor(() => fireEvent.click(screen.getByRole("option", { name: "Créer le contact « Pépinière Neuve »" })));
    await waitFor(() => expect(onChoisir).toHaveBeenCalledWith("9", "Pépinière Neuve"));
  });

  it("le compte annoncé ne compte pas l'option « Créer »", async () => {
    const deux = () => Promise.resolve([{ libelle: null, options: [{ cle: "1", libelle: "Ferme Exemple" }, { cle: "2", libelle: "Ferme Autre" }] }]);
    const aucun = () => Promise.resolve([{ libelle: null, options: [] }]);
    const { unmount } = render(<ChoixCherche valeur="" libelle={null} chercher={deux} creer={vi.fn()} onChoisir={() => {}} etiquette="Fournisseur" />);
    fireEvent.change(screen.getByRole("combobox", { name: "Fournisseur" }), { target: { value: "Ferme X" } });
    await screen.findByRole("option", { name: "Créer le contact « Ferme X »" });
    expect(screen.getByRole("status")).toHaveTextContent(/^2 résultats$/);
    unmount();

    render(<ChoixCherche valeur="" libelle={null} chercher={aucun} creer={vi.fn()} onChoisir={() => {}} etiquette="Fournisseur" />);
    fireEvent.change(screen.getByRole("combobox", { name: "Fournisseur" }), { target: { value: "Ferme X" } });
    await screen.findByRole("option", { name: "Créer le contact « Ferme X »" });
    expect(screen.getByRole("status")).toHaveTextContent(/^Aucun résultat$/);
  });
});
