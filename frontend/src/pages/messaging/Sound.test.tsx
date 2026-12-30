import { renderHook } from "@testing-library/react";
import { beforeEach, describe, expect, it, vi } from "vitest";
import { toggleSon, sonActive, useNewSon } from "./Sound";

describe("le son des nouveaux messages", () => {
  beforeEach(() => window.localStorage.clear());

  it("sonne quand le nombre de non-lus monte, jamais au chargement ni quand il baisse", () => {
    const play = vi.fn();
    const { rerender } = renderHook(({ total }) => useNewSon(total, play), { initialProps: { total: 3 as number | null } });
    expect(play).not.toHaveBeenCalled();
    rerender({ total: 2 });
    expect(play).not.toHaveBeenCalled();
    rerender({ total: 4 });
    expect(play).toHaveBeenCalledTimes(1);
    // Deux messages coup sur coup : un seul son (2 s d'écart au moins).
    rerender({ total: 5 });
    expect(play).toHaveBeenCalledTimes(1);
  });

  it("se coupe et se rallume pour ce navigateur", () => {
    const play = vi.fn();
    expect(sonActive()).toBe(true);
    toggleSon();
    expect(sonActive()).toBe(false);
    const { rerender } = renderHook(({ total }) => useNewSon(total, play), { initialProps: { total: 0 as number | null } });
    rerender({ total: 1 });
    expect(play).not.toHaveBeenCalled();
    toggleSon();
    expect(sonActive()).toBe(true);
  });
});
