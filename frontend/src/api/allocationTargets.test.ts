import { describe, expect, it } from "vitest";
import { allocatedCents, amountToSplit, incomplete, sentAllocations } from "./allocationTargets";

const piece = { vat_included: false, amount_euros: "1 250,00", vat_rate: "21.0", lines: [] };
const line = (amount_euros: string, project_id = "3") => ({ id: null, project_id, amount_euros, note: "" });

describe("what is left to split", () => {
  it("reads the amount excluding VAT: typed so, VAT included, or from the lines", () => {
    expect(amountToSplit(piece)).toBe(125000);
    expect(amountToSplit({ ...piece, vat_included: true, amount_euros: "121" })).toBe(10000);
    const rows = [{ id: null, label: "", amount_euros: "10", vat_rate: "6" }, { id: null, label: "", amount_euros: "5,50", vat_rate: "21" }, { id: 2, label: "", amount_euros: "99", vat_rate: "21", _destroy: true }];
    expect(amountToSplit({ ...piece, lines: rows })).toBe(1550);
    expect(amountToSplit({ ...piece, amount_euros: "" })).toBeNull();
  });

  it("counts every line typed, chosen yet or not, and never lets an amount without a choice go", () => {
    const gone = { ...line("7"), id: 4, _destroy: true };
    expect(allocatedCents([line("10"), line("5", ""), gone])).toBe(1500);
    expect(incomplete([line("5", "")])).toBe(true);
    expect(incomplete([line("", ""), gone])).toBe(false);
    expect(sentAllocations([line("10"), line("", ""), gone, { ...line("1"), _destroy: true }])).toEqual([line("10"), gone]);
  });
});
