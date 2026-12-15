import { describe, expect, it } from "vitest";
import type { EventFields } from "../../api/events";
import { champsPourLaSerie, DEPLACER_LES_SUIVANTS } from "./serie";

// The series of the API test: weekly from Wednesday 4 November 2026, 09:00 to 10:30.
const SERIE = { starts: { date: "2026-11-04", time: "09:00" } };
const OCCURRENCE = { starts: { date: "2026-11-18", time: "09:00" } };
const champs = (starts_at: string, ends_at: string): EventFields => ({
  title: "Point du verger",
  starts_at,
  ends_at,
  all_day: false,
  location: "",
  meeting_mode: true,
  participant_ids: [],
  public_registrations: false,
});

describe("champsPourLaSerie", () => {
  it("« cet événement » garde les dates de l'occurrence", () => {
    const f = champs("2026-11-18T09:00", "2026-11-18T10:30");
    expect(champsPourLaSerie(f, "this", OCCURRENCE, SERIE)).toEqual({ fields: f });
  });

  it("dates inchangées : la règle reçoit ses propres dates", () => {
    for (const scope of ["following", "all"] as const) {
      const r = champsPourLaSerie(champs("2026-11-18T09:00", "2026-11-18T10:30"), scope, OCCURRENCE, SERIE);
      expect(r).toMatchObject({ fields: { starts_at: "2026-11-04T09:00", ends_at: "2026-11-04T10:30", title: "Point du verger" } });
    }
  });

  it("nouvelle heure et nouvelle durée : reportées sur la règle", () => {
    const r = champsPourLaSerie(champs("2026-11-18T10:00", "2026-11-18T12:00"), "following", OCCURRENCE, SERIE);
    expect(r).toMatchObject({ fields: { starts_at: "2026-11-04T10:00", ends_at: "2026-11-04T12:00" } });
  });

  it("une fin le lendemain reste le lendemain de la règle", () => {
    const r = champsPourLaSerie(champs("2026-11-18T23:00", "2026-11-19T01:00"), "all", OCCURRENCE, SERIE);
    expect(r).toMatchObject({ fields: { starts_at: "2026-11-04T23:00", ends_at: "2026-11-05T01:00" } });
  });

  it("« toute la série » décalée d'un jour : la règle aussi", () => {
    const r = champsPourLaSerie(champs("2026-11-19T09:00", "2026-11-19T10:30"), "all", OCCURRENCE, SERIE);
    expect(r).toMatchObject({ fields: { starts_at: "2026-11-05T09:00", ends_at: "2026-11-05T10:30" } });
  });

  it("« et les suivants » ne change pas de jour : refusé, avec l'issue", () => {
    expect(champsPourLaSerie(champs("2026-11-19T09:00", "2026-11-19T10:30"), "following", OCCURRENCE, SERIE)).toEqual({
      erreur: DEPLACER_LES_SUIVANTS,
    });
  });

  it("une fin vide reste vide", () => {
    const r = champsPourLaSerie(champs("2026-11-18T09:00", ""), "all", OCCURRENCE, SERIE);
    expect(r).toMatchObject({ fields: { starts_at: "2026-11-04T09:00", ends_at: "" } });
  });
});
