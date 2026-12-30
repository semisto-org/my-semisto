import { cleanup, screen, within } from "@testing-library/react";
import { afterEach, describe, expect, it, vi } from "vitest";
import type { Assembly } from "../../api/memberAssembly";
import { waitFocus } from "../../test/waitFor";
import { renderPage } from "../../test/hubSettings";
import { answerEmptyTableOfContents } from "../../test/emptyTableOfContents";

const AG: Assembly = {
  id: 3,
  date: "12 septembre 2026",
  held_on: "2026-09-12",
  upcoming: false,
  title: "AG d'automne",
  notes: "Comptes 2025\nBudget 2027",
  documents: [{ id: 9, filename: "pv-2026.pdf", content_type: "application/pdf", byte_size: 2048, download_url: "/rails/active_storage/blobs/redirect/abc/pv-2026.pdf?disposition=attachment" }],
};

function stub(status = 200, ag: Assembly = AG, code = "not_found") {
  const calls: { url: string; method: string }[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      calls.push({ url, method: init?.method ?? "GET" });
      const ok = (b: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(b), { status: s }));
      if (url.endsWith("/me")) {
        return ok({ me: { id: 1, name: "Camille Essai", first_name: "Camille", last_name: "Essai", email: "camille@exemple.org", kind: "member", current_hub: { id: 1, name: "Semisto Wallonie" }, hubs: [], grants: [] } });
      }
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      if (url === "/api/v1/my/assemblies/3") return status === 200 ? ok({ member_assembly: ag }) : ok({ error: { code } }, status);
      return ok({});
    }),
  );
  return { calls };
}

describe("Fiche d'une Assemblée Générale (Espace Membre v2)", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("la date, le titre, l'ordre du jour et les documents à télécharger, sans aucun geste", async () => {
    const { calls } = stub();
    renderPage("/member/assemblies/3");
    await waitFocus("heading", { level: 1, name: "12 septembre 2026" });
    expect(screen.getByTestId("assembly-title")).toHaveTextContent("AG d'automne");
    expect(screen.getByTestId("assembly-notes")).toHaveTextContent("Comptes 2025");
    const doc = screen.getByRole("link", { name: /pv-2026\.pdf/ });
    expect(doc).toHaveAttribute("href", AG.documents[0]!.download_url);
    expect(doc).toHaveTextContent("2 Ko");
    expect(within(screen.getByTestId("assembly-back")).getByRole("link", { name: "Mon adhésion" })).toHaveAttribute("href", "/member/membership");
    expect(calls.filter((c) => c.method !== "GET")).toHaveLength(0);
  });

  it("sans notes ni document : l'état vide le dit ; une AG à venir est annoncée", async () => {
    stub(200, { ...AG, notes: null, documents: [], title: null, upcoming: true });
    renderPage("/member/assemblies/3");
    await waitFocus("heading", { level: 1, name: "12 septembre 2026" });
    expect(screen.queryByTestId("assembly-notes")).toBeNull();
    expect(screen.queryByTestId("assembly-title")).toBeNull();
    expect(screen.getByTestId("assembly-no-documents")).toHaveTextContent("Aucun document publié pour cette AG.");
    expect(screen.getByText("Assemblée Générale à venir")).toBeInTheDocument();
  });

  it("une AG hors de ses périodes (404) : page introuvable", async () => {
    stub(404);
    renderPage("/member/assemblies/3");
    expect(await screen.findByRole("heading", { level: 1, name: /introuvable/i })).toBeInTheDocument();
  });

  it("hors de l'association : la page le dit", async () => {
    stub(403, AG, "not_a_member");
    renderPage("/member/assemblies/3");
    expect(await screen.findByTestId("profile-reserve")).toBeInTheDocument();
  });
});
