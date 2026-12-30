import { fireEvent, render, screen, waitFor } from "@testing-library/react";
import { afterEach, describe, expect, it, vi } from "vitest";
import { SearchedChoice } from "./SearchSelect";

const search = () => Promise.resolve([{ libelle: null, options: [{ cle: "1", libelle: "Ferme Exemple" }] }]);

function place(top: number, height: number) {
  vi.spyOn(HTMLElement.prototype, "getBoundingClientRect").mockReturnValue({ top, bottom: top + 44, left: 0, right: 200, width: 200, height: 44, x: 0, y: top, toJSON: () => ({}) } as DOMRect);
  Object.defineProperty(window, "innerHeight", { configurable: true, value: height });
}

describe("ChoixCherche, la liste tient dans la fenêtre", () => {
  afterEach(() => vi.restoreAllMocks());

  it("assez de place dessous : la liste s'ouvre dessous, bornée à la fenêtre", async () => {
    place(100, 700);
    render(<SearchedChoice valeur="" libelle={null} search={search} onChoose={() => {}} etiquette="Client" />);
    fireEvent.click(screen.getByRole("combobox", { name: "Client" }));
    const list = await screen.findByRole("listbox", { name: "Client" });
    await waitFor(() => expect(list.dataset.heading).toBe("bas"));
    expect(list.style.maxHeight).toBe("288px");
  });

  it("au bas de la fenêtre (dernière rangée) : elle s'ouvre au-dessus du champ", async () => {
    place(600, 700);
    render(<SearchedChoice valeur="" libelle={null} search={search} onChoose={() => {}} etiquette="Client" />);
    fireEvent.click(screen.getByRole("combobox", { name: "Client" }));
    const list = await screen.findByRole("listbox", { name: "Client" });
    await waitFor(() => expect(list.dataset.heading).toBe("haut"));
    expect(list.className).toContain("bottom-full");
    expect(list.style.maxHeight).toBe("288px");
  });
});

describe("ChoixCherche, créer à la volée (v1 : créer un fournisseur)", () => {
  afterEach(() => vi.restoreAllMocks());

  it("propose « Créer le contact » quand rien ne porte ce nom, puis choisit le contact créé", async () => {
    const create = vi.fn().mockResolvedValue({ cle: "9", libelle: "Pépinière Neuve" });
    const onChoose = vi.fn();
    render(<SearchedChoice valeur="" libelle={null} search={search} creer={create} onChoose={onChoose} etiquette="Fournisseur" />);
    const field = screen.getByRole("combobox", { name: "Fournisseur" });
    fireEvent.change(field, { target: { value: "Pépinière Neuve" } });
    const proposal = await screen.findByRole("option", { name: "Créer le contact « Pépinière Neuve »" });
    fireEvent.click(proposal);
    await waitFor(() => expect(onChoose).toHaveBeenCalledWith("9", "Pépinière Neuve"));
    expect(create).toHaveBeenCalledWith("Pépinière Neuve");
  });

  it("ne le propose pas pour un nom déjà dans la liste, ni sans le prop creer", async () => {
    const create = vi.fn();
    render(<SearchedChoice valeur="" libelle={null} search={search} creer={create} onChoose={() => {}} etiquette="Fournisseur" />);
    fireEvent.change(screen.getByRole("combobox", { name: "Fournisseur" }), { target: { value: "Ferme Exemple" } });
    await screen.findByRole("option", { name: "Ferme Exemple" });
    expect(screen.queryByRole("option", { name: /Créer le contact/ })).toBeNull();
  });

  it("un double Entrée ou un double clic sur « Créer le contact » n'envoie qu'une création", async () => {
    let end: (c: { cle: string; libelle: string }) => void = () => {};
    const create = vi.fn().mockReturnValue(new Promise((ok) => (end = ok)));
    const onChoose = vi.fn();
    const no = () => Promise.resolve([{ libelle: null, options: [] }]);
    render(<SearchedChoice valeur="" libelle={null} search={no} creer={create} onChoose={onChoose} etiquette="Fournisseur" />);
    const field = screen.getByRole("combobox", { name: "Fournisseur" });
    fireEvent.change(field, { target: { value: "Pépinière Neuve" } });
    const proposal = await screen.findByRole("option", { name: "Créer le contact « Pépinière Neuve »" });
    fireEvent.keyDown(field, { key: "Enter" });
    fireEvent.keyDown(field, { key: "Enter" });
    fireEvent.click(proposal);
    fireEvent.click(proposal);
    expect(create).toHaveBeenCalledTimes(1);
    end({ cle: "9", libelle: "Pépinière Neuve" });
    await waitFor(() => expect(onChoose).toHaveBeenCalledTimes(1));
    expect(onChoose).toHaveBeenCalledWith("9", "Pépinière Neuve");
    expect(create).toHaveBeenCalledTimes(1);
  });

  it("après un refus, la création peut être retentée", async () => {
    const create = vi.fn().mockRejectedValueOnce(new Error("refus")).mockResolvedValue({ cle: "9", libelle: "Pépinière Neuve" });
    const onChoose = vi.fn();
    const no = () => Promise.resolve([{ libelle: null, options: [] }]);
    render(<SearchedChoice valeur="" libelle={null} search={no} creer={create} onChoose={onChoose} etiquette="Fournisseur" />);
    const field = screen.getByRole("combobox", { name: "Fournisseur" });
    fireEvent.change(field, { target: { value: "Pépinière Neuve" } });
    const proposal = await screen.findByRole("option", { name: "Créer le contact « Pépinière Neuve »" });
    fireEvent.click(proposal);
    await waitFor(() => expect(create).toHaveBeenCalledTimes(1));
    await waitFor(() => fireEvent.click(screen.getByRole("option", { name: "Créer le contact « Pépinière Neuve »" })));
    await waitFor(() => expect(onChoose).toHaveBeenCalledWith("9", "Pépinière Neuve"));
  });

  it("le compte annoncé ne compte pas l'option « Créer »", async () => {
    const two = () => Promise.resolve([{ libelle: null, options: [{ cle: "1", libelle: "Ferme Exemple" }, { cle: "2", libelle: "Ferme Autre" }] }]);
    const no = () => Promise.resolve([{ libelle: null, options: [] }]);
    const { unmount } = render(<SearchedChoice valeur="" libelle={null} search={two} creer={vi.fn()} onChoose={() => {}} etiquette="Fournisseur" />);
    fireEvent.change(screen.getByRole("combobox", { name: "Fournisseur" }), { target: { value: "Ferme X" } });
    await screen.findByRole("option", { name: "Créer le contact « Ferme X »" });
    expect(screen.getByRole("status")).toHaveTextContent(/^2 résultats$/);
    unmount();

    render(<SearchedChoice valeur="" libelle={null} search={no} creer={vi.fn()} onChoose={() => {}} etiquette="Fournisseur" />);
    fireEvent.change(screen.getByRole("combobox", { name: "Fournisseur" }), { target: { value: "Ferme X" } });
    await screen.findByRole("option", { name: "Créer le contact « Ferme X »" });
    expect(screen.getByRole("status")).toHaveTextContent(/^Aucun résultat$/);
  });
});
