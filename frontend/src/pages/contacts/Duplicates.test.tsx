import { cleanup, fireEvent, screen, waitFor, within } from "@testing-library/react";
import { afterEach, describe, expect, it, vi } from "vitest";
import { renderPage, stub } from "../../test/contactsMerge";

describe("Contacts, les doublons", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
    vi.restoreAllMocks();
  });

  it("un groupe : ses raisons, ses fiches, la fiche proposée gardée et les autres cochées", async () => {
    stub();
    renderPage("/contacts/duplicates");
    const group = await screen.findByTestId("groupe-doublons");
    expect(screen.getByRole("heading", { level: 1 })).toHaveTextContent("Doublons");
    expect(screen.getByText("1 groupe de fiches qui se ressemblent")).toBeInTheDocument();
    expect(within(group).getByText("même adresse")).toBeInTheDocument();
    expect(within(group).getByText("même nom")).toBeInTheDocument();
    const rows = within(group).getAllByTestId("fiche-doublon");
    expect(rows).toHaveLength(3);
    expect(within(rows[1]!).getByRole("radio", { name: /Garder Alice EXEMPLE/ })).toBeChecked();
    expect(within(rows[1]!).getByText("(proposée)")).toBeInTheDocument();
    expect(within(rows[1]!).getByTestId("fiche-porte")).toHaveTextContent("2 inscriptions");
    expect(within(rows[1]!).getByText(/\+32 470 00 00 01/)).toBeInTheDocument();
    expect(within(rows[1]!).queryByRole("checkbox")).toBeNull();
    expect(within(rows[0]!).getByRole("checkbox", { name: /Fusionner Alice EXEMPLE/ })).toBeChecked();
    expect(within(rows[2]!).getByRole("checkbox", { name: /Fusionner EXEMPLE Alice/ })).toBeChecked();
    expect(within(rows[0]!).getByRole("link", { name: "Alice EXEMPLE" })).toHaveAttribute("href", "/contacto/contacts/5");
  });

  it("la fusion se confirme dans la page ; Annuler n'envoie rien et rend le focus au bouton", async () => {
    const calls = stub();
    renderPage("/contacts/duplicates");
    fireEvent.click(await screen.findByTestId("groupe-fusionner"));
    const question = await screen.findByRole("heading", { name: "Fusionner 2 fiches dans « Alice EXEMPLE » ?" });
    await waitFor(() => expect(question).toHaveFocus());
    expect(screen.getByTestId("confirmer-groupe-5")).toHaveTextContent("C'est définitif.");
    fireEvent.click(screen.getByTestId("confirmer-groupe-5-non"));
    await waitFor(() => expect(screen.getByTestId("groupe-fusionner")).toHaveFocus());
    expect(calls.some((a) => a.method === "POST")).toBe(false);
  });

  it("confirmée : la fiche gardée absorbe les fiches cochées, en un appel, et le message prend le focus", async () => {
    const calls = stub();
    renderPage("/contacts/duplicates");
    const group = await screen.findByTestId("groupe-doublons");
    // Une fiche rapprochée par erreur se décoche ; on garde une autre fiche.
    const rows = within(group).getAllByTestId("fiche-doublon");
    fireEvent.click(within(rows[2]!).getByRole("checkbox"));
    fireEvent.click(within(rows[0]!).getByRole("radio"));
    expect(within(rows[1]!).getByRole("checkbox")).not.toBeChecked();
    fireEvent.click(within(rows[1]!).getByRole("checkbox"));
    fireEvent.click(screen.getByTestId("groupe-fusionner"));
    fireEvent.click(await screen.findByTestId("confirmer-groupe-5-oui"));

    const announcement = screen.getByTestId("doublons-annonce");
    await waitFor(() => expect(announcement).toHaveTextContent("1 fiche fusionnée dans « Alice EXEMPLE »."));
    await waitFor(() => expect(announcement).toHaveFocus());
    const post = calls.filter((a) => a.method === "POST");
    expect(post).toHaveLength(1);
    expect(post[0]!.url).toBe("/api/v1/my/contacts/merge");
    expect(post[0]!.corps).toEqual({ garder_id: 5, absorber_ids: [6] });
    expect(await screen.findByText("Aucune fiche ne ressemble à une autre dans ce hub.")).toBeInTheDocument();
  });

  it("rien de coché : un refus annoncé, aucune confirmation, aucun appel", async () => {
    const calls = stub();
    renderPage("/contacts/duplicates");
    const group = await screen.findByTestId("groupe-doublons");
    within(group)
      .getAllByRole("checkbox")
      .forEach((c) => fireEvent.click(c));
    fireEvent.click(screen.getByTestId("groupe-fusionner"));
    const alert = await screen.findByRole("alert");
    expect(alert).toHaveTextContent("Coche au moins une fiche à fusionner.");
    await waitFor(() => expect(alert).toHaveFocus());
    expect(screen.queryByTestId("confirmer-groupe-5")).toBeNull();
    expect(calls.some((a) => a.method === "POST")).toBe(false);
  });

  it("une fusion refusée par le serveur : le message dit pourquoi, le groupe reste", async () => {
    stub({ fusion: 422 });
    renderPage("/contacts/duplicates");
    fireEvent.click(await screen.findByTestId("groupe-fusionner"));
    fireEvent.click(await screen.findByTestId("confirmer-groupe-5-oui"));
    const alert = await screen.findByTestId("groupe-erreur");
    expect(alert).toHaveTextContent("les deux contacts doivent être du même type");
    await waitFor(() => expect(alert).toHaveFocus());
    expect(screen.getByTestId("groupe-doublons")).toBeInTheDocument();
  });

  it("sans la lentille contacto : l'accès est refusé, aucune requête des doublons", async () => {
    const calls = stub({ grants: ["academio"] });
    renderPage("/contacts/duplicates");
    expect(await screen.findByText("Accès réservé")).toBeInTheDocument();
    expect(calls.some((a) => a.url.includes("/my/contacts/duplicates"))).toBe(false);
  });
});
