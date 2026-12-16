import { renderHook } from "@testing-library/react";
import { beforeEach, describe, expect, it, vi } from "vitest";
import { basculerSon, sonActive, useSonDesNouveaux } from "./Son";

describe("le son des nouveaux messages", () => {
  beforeEach(() => window.localStorage.clear());

  it("sonne quand le nombre de non-lus monte, jamais au chargement ni quand il baisse", () => {
    const jouer = vi.fn();
    const { rerender } = renderHook(({ total }) => useSonDesNouveaux(total, jouer), { initialProps: { total: 3 as number | null } });
    expect(jouer).not.toHaveBeenCalled();
    rerender({ total: 2 });
    expect(jouer).not.toHaveBeenCalled();
    rerender({ total: 4 });
    expect(jouer).toHaveBeenCalledTimes(1);
    // Deux messages coup sur coup : un seul son (2 s d'écart au moins).
    rerender({ total: 5 });
    expect(jouer).toHaveBeenCalledTimes(1);
  });

  it("se coupe et se rallume pour ce navigateur", () => {
    const jouer = vi.fn();
    expect(sonActive()).toBe(true);
    basculerSon();
    expect(sonActive()).toBe(false);
    const { rerender } = renderHook(({ total }) => useSonDesNouveaux(total, jouer), { initialProps: { total: 0 as number | null } });
    rerender({ total: 1 });
    expect(jouer).not.toHaveBeenCalled();
    basculerSon();
    expect(sonActive()).toBe(true);
  });
});
