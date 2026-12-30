import { cleanup, fireEvent, screen, waitFor, within } from "@testing-library/react";
import { afterEach, describe, expect, it, vi } from "vitest";
import { renderPage, stub } from "../../test/hubSettings";
import type { NovaUsage } from "../../api/hubSettings";

const row = (o: Partial<NovaUsage["total"]> = {}) => ({ count: 2, input: 2000, output: 1000, cache_creation: 0, cache_read: 0, total_tokens: 3000, web_search: 7, cost_eur: 0.12, ...o });

const usage = (o: Partial<NovaUsage> = {}): NovaUsage => ({
  hub: { id: 1, nom: "Semisto Wallonie" },
  navigation: [{ cle: "connexions", libelle: "Connexions", entrees: [{ cle: "nova", libelle: "Nova", url: "/app/hub/settings/nova" }] }],
  start_date: "2026-11-10",
  end_date: "2026-12-09",
  eur_per_usd: 0.92,
  total: row(),
  by_day: [
    { date: "2026-12-08", ...row({ count: 1, total_tokens: 1500 }) },
    { date: "2026-12-09", ...row({ count: 1, total_tokens: 1500 }) },
  ],
  peak_tokens: 1500,
  by_project: [{ key: 4, label: "Forêt comestible d'Yvoir", ...row() }],
  by_ping: [],
  by_model: [{ key: "claude-sonnet-5-5", label: "claude-sonnet-5-5", ...row() }],
  by_task: [{ key: "drafting", label: "Rédaction d'issue", ...row({ cost_eur: 0.05 }) }],
  by_user: [{ key: 9, label: null, ...row() }],
  ...o,
});

function stubUsage(role = "admin") {
  const { calls } = stub({ role });
  const base = globalThis.fetch as unknown as (url: string, init?: RequestInit) => Promise<Response>;
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      if (url.startsWith("/api/v1/my/hub/settings/nova_usage")) {
        calls.push({ url, method: "GET" });
        const q = new URLSearchParams(url.split("?")[1] ?? "");
        const filter = q.get("start_date");
        return Promise.resolve(new Response(JSON.stringify({ hub_nova_usage: usage(filter ? { start_date: filter, end_date: q.get("end_date") ?? "2026-12-09", by_project: [] } : {}) }), { status: 200 }));
      }
      return base(url, init);
    }),
  );
  return calls;
}

describe("Réglages du hub : consommation de Nova", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("le total, la tendance et la ventilation, avec un nom inconnu et un état vide", async () => {
    stubUsage();
    renderPage("/hub/settings/nova-usage");
    const totals = await screen.findByTestId("nova-usage-totals");
    expect(totals).toHaveTextContent("Coût total");
    expect(totals).toHaveTextContent("Recherches web");
    expect(screen.getByRole("heading", { level: 1, name: "Consommation de Nova" })).toBeInTheDocument();
    const project = document.getElementById("nova-usage-by-project")!;
    expect(within(project).getByText("Forêt comestible d'Yvoir")).toBeInTheDocument();
    expect(within(project).getByRole("columnheader", { name: "Recherches web" })).toBeInTheDocument();
    expect(within(document.getElementById("nova-usage-by-task")!).getByText("Rédaction d'issue")).toBeInTheDocument();
    expect(within(document.getElementById("nova-usage-by-user")!).getByText("(inconnu)")).toBeInTheDocument();
    expect(within(document.getElementById("nova-usage-by-ping")!).getByText("Aucune consommation sur cette plage.")).toBeInTheDocument();
    expect(screen.getByRole("img", { name: /Pic le 8 décembre 2026 : 1\s?500 tokens/ })).toBeInTheDocument();
  });

  it("filtrer par dates relit la plage, l'annonce, et le focus reste sur « Filtrer »", async () => {
    const calls = stubUsage();
    renderPage("/hub/settings/nova-usage");
    await screen.findByTestId("nova-usage-totals");
    fireEvent.change(screen.getByLabelText("Début"), { target: { value: "2026-11-01" } });
    fireEvent.change(screen.getByLabelText("Fin"), { target: { value: "2026-11-30" } });
    const filter = screen.getByRole("button", { name: "Filtrer" });
    filter.focus();
    fireEvent.click(filter);
    await waitFor(() => expect(calls.some((c) => c.url.endsWith("nova_usage?start_date=2026-11-01&end_date=2026-11-30"))).toBe(true));
    await waitFor(() => expect(screen.getByRole("status", { name: "" }).textContent).toMatch(/Consommation du 1 novembre 2026 au 30 novembre 2026/));
    expect(within(document.getElementById("nova-usage-by-project")!).getByText("Aucune consommation sur cette plage.")).toBeInTheDocument();
    expect(filter).toHaveFocus();
  });

  it("un membre non admin : accès réservé, aucune requête de consommation", async () => {
    const calls = stubUsage("member");
    renderPage("/hub/settings/nova-usage");
    expect(await screen.findByText("Accès réservé")).toBeInTheDocument();
    expect(calls.some((c) => c.url.includes("nova_usage"))).toBe(false);
  });
});
