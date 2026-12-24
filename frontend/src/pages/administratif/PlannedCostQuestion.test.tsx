import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor } from "@testing-library/react";
import { useState } from "react";
import { afterEach, expect, it, vi } from "vitest";
import type { OpenBudgetLine, VentilationSaisie } from "../../api/administratif";
import { makeQueryClient } from "../../app/App";
import { PlannedCostQuestion } from "./PlannedCostQuestion";

const LINES: OpenBudgetLine[] = [
  { id: "bbbb2222", label: "Repas", planned_cents: 30000, real_cents: 12000, remaining_cents: 18000, supplier: null, supplier_contact_id: null },
  { id: "aaaa1111", label: "Plants pour l'atelier", planned_cents: 15000, real_cents: 0, remaining_cents: 15000, supplier: "Pépinière Exemple", supplier_contact_id: 7 },
];

let latest: VentilationSaisie;
function Form({ initial, isNew = true }: { initial?: Partial<VentilationSaisie>; isNew?: boolean }) {
  const [a, setA] = useState<VentilationSaisie>({ id: null, project_id: "11", amount_euros: "162", note: "", ...initial });
  latest = a;
  return <PlannedCostQuestion allocation={a} expenseId={null} supplier={{ id: "7", name: "Pépinière Exemple" }} isNew={isNew} onChange={(c) => setA((x) => ({ ...x, ...c }))} />;
}

function show(form: React.ReactNode, lines = LINES) {
  vi.stubGlobal("fetch", vi.fn().mockImplementation(() => Promise.resolve(new Response(JSON.stringify({ budget_lines: lines }), { status: 200 }))));
  render(<QueryClientProvider client={makeQueryClient()}>{form}</QueryClientProvider>);
}

afterEach(() => {
  cleanup();
  vi.unstubAllGlobals();
});

it("proposes the planned cost of the same supplier, and says the gap", async () => {
  show(<Form />);
  await waitFor(() => expect(screen.getByRole("radio", { name: /Plants pour l'atelier/ })).toBeChecked());
  expect(screen.getAllByRole("radio")[0]).toBeChecked();
  expect(screen.getByText("Proposée")).toBeInTheDocument();
  expect(latest).toMatchObject({ budget_line_id: "aaaa1111", budget_line_settled: true });
  expect(screen.getByTestId("planned-cost-effect")).toHaveTextContent(/12\s€ de plus que prévu/);
});

it("keeps something to come when the cost is not settled, and accepts « not planned »", async () => {
  show(<Form initial={{ amount_euros: "50" }} />);
  fireEvent.click(await screen.findByRole("radio", { name: /Repas/ }));
  expect(screen.getByTestId("planned-cost-effect")).toHaveTextContent(/130\s€ de moins que prévu/);
  fireEvent.click(screen.getByRole("checkbox"));
  expect(screen.getByTestId("planned-cost-effect")).toHaveTextContent(/Encore 130\s€ à venir/);
  fireEvent.click(screen.getByRole("radio", { name: /Non, elle n'était pas prévue/ }));
  expect(latest.budget_line_id).toBeNull();
  expect(screen.queryByRole("checkbox")).not.toBeInTheDocument();
});

it("never answers for a share already saved, and hides without planned costs", async () => {
  show(<Form initial={{ id: 5, budget_line_id: null }} isNew={false} />);
  await screen.findByTestId("planned-cost-question");
  expect(latest.budget_line_id).toBeNull();
  cleanup();
  show(<Form />, []);
  await waitFor(() => expect(fetch).toHaveBeenCalled());
  expect(screen.queryByTestId("planned-cost-question")).not.toBeInTheDocument();
});
