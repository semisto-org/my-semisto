import { describe, expect, it } from "vitest";
import type { AgendaPoint } from "../../../api/meetings";
import { debutsVivants, deplacer, duree, finPrevue, libelleTermines, numeros } from "./calculs";

const T0 = new Date("2026-12-12T09:00:00Z").getTime();
const min = (n: number) => n * 60_000;
const point = (id: number, kind: "point" | "pause", duration: number | null, state: AgendaPoint["state"], since?: number): AgendaPoint =>
  ({ id, kind, title: `L${id}`, duration_minutes: duration, owner: null, owner_id: null, state, current_since: since ? new Date(since).toISOString() : null, description_html: null, note_html: null }) as AgendaPoint;

describe("les calculs de la vue réunion", () => {
  it("numérote les points sans compter les pauses", () => {
    const n = numeros([point(1, "pause", 10, "covered"), point(2, "point", 20, "current"), point(3, "point", 10, "pending")]);
    expect([...n.entries()]).toEqual([
      [2, 1],
      [3, 2],
    ]);
  });

  it("écrit les durées comme l'ordre du jour", () => {
    expect(duree(15)).toBe("15 min");
    expect(duree(60)).toBe("1 h");
    expect(duree(90)).toBe("1 h 30");
  });

  it("dit ce qui est terminé, au pluriel quand il le faut", () => {
    expect(libelleTermines(1, 1)).toBe("Terminés · 1 point, 1 pause");
    expect(libelleTermines(3, 0)).toBe("Terminés · 3 points");
  });

  it("recalcule la fin prévue quand le point en cours déborde", () => {
    const agenda = [point(1, "point", 30, "current", T0), point(2, "point", 30, "pending")];
    // 40 minutes sur un point de 30 : il reste 30 minutes, à partir de maintenant.
    const p = finPrevue({ agenda, starts_at: new Date(T0).toISOString(), planned_minutes: 60 }, T0 + min(40));
    expect(p?.fin.getTime()).toBe(T0 + min(70));
    expect(p?.decalage).toBe(10);
  });

  it("place les heures de la suite après le point en cours, ou maintenant s'il déborde", () => {
    const agenda = [point(1, "pause", 10, "covered"), point(2, "point", 30, "current", T0 + min(5)), point(3, "point", 20, "pending"), point(4, "pause", 5, "pending")];
    const a = debutsVivants(new Date(T0).toISOString(), agenda, T0 + min(10));
    expect(a.get(2)?.getTime()).toBe(T0 + min(5));
    expect(a.get(3)?.getTime()).toBe(T0 + min(35));
    expect(a.get(4)?.getTime()).toBe(T0 + min(55));
    const b = debutsVivants(new Date(T0).toISOString(), agenda, T0 + min(50));
    expect(b.get(3)?.getTime()).toBe(T0 + min(50));
  });

  it("déplace une ligne, le reste suit", () => {
    expect(deplacer([1, 2, 3, 4], 3, 1)).toEqual([1, 4, 2, 3]);
  });
});
