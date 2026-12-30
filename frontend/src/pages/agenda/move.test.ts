import { describe, expect, it } from "vitest";
import { agendaAfterMove, type Agenda, type Event } from "../../api/agenda";
import { hour, dayOf } from "../../lib/dates";
import { minutesOf } from "./placement";
import { attach, shiftDays, scheduleMove, minutesDuration, targetDays, moveSentence, aim, type Box } from "./move";

const ev = (extra: Partial<Event> = {}): Event => ({
  id: 7,
  title: "Réunion des bénévoles",
  starts_at: "2026-12-02T09:00:00Z",
  ends_at: "2026-12-02T11:00:00Z",
  all_day: false,
  location: "Les 4 Sources",
  cancelled: false,
  project: "Verger",
  project_id: 5,
  archived: false,
  hub_id: 1,
  pole: "transversal",
  organizers: [],
  participants: 0,
  people_count: 0,
  mine: false,
  organizes: false,
  openable: true,
  website_url: null,
  en_cours: false,
  can_write: true,
  ...extra,
});

const box = (zone: Box["zone"], day: string, left: number, top: number, width: number, height: number): Box => ({
  zone,
  jour: day,
  left,
  right: left + width,
  top,
  bottom: top + height,
});

describe("déplacement d'un événement sur la grille", () => {
  it("accroche au quart d'heure et garde l'événement dans la journée", () => {
    expect(attach(10 * 60 + 7, 120)).toBe(10 * 60);
    expect(attach(10 * 60 + 8, 120)).toBe(10 * 60 + 15);
    // 23:50 with two hours would cross midnight: the start clamps to 22:00.
    expect(attach(23 * 60 + 50, 120)).toBe(22 * 60);
  });

  it("lit un horaire de Bruxelles, hiver comme été", () => {
    const hiver = scheduleMove(ev(), "2026-12-02", 10 * 60, true);
    expect(hiver.unchanged).toBe(true);
    expect(hiver.starts_at).toBe("2026-12-02T10:00");
    expect(hiver.ends_at).toBe("2026-12-02T12:00");
    expect(dayOf(hiver.cacheStarts)).toBe("2026-12-02");
    expect(minutesOf(hiver.cacheStarts)).toBe(10 * 60);
    expect(hiver.cacheStarts).toContain("+01:00");

    const summer = scheduleMove(ev({ starts_at: "2026-07-15T08:00:00Z", ends_at: "2026-07-15T10:00:00Z" }), "2026-07-15", 14 * 60, true);
    expect(summer.starts_at).toBe("2026-07-15T14:00");
    expect(summer.ends_at).toBe("2026-07-15T16:00");
    expect(summer.cacheStarts).toContain("+02:00");
    expect(minutesOf(summer.cacheStarts)).toBe(14 * 60);
  });

  it("un autre jour et une autre heure gardent la durée", () => {
    const m = scheduleMove(ev(), "2026-12-03", 14 * 60 + 4, true);
    expect(m.unchanged).toBe(false);
    expect(m.all_day).toBe(false);
    expect(m.starts_at).toBe("2026-12-03T14:00");
    expect(m.ends_at).toBe("2026-12-03T16:00");
    expect(m.hubId).toBe(1);
    expect(moveSentence(ev().title, m)).toBe("« Réunion des bénévoles » déplacé : jeudi 3 décembre, 14:00 à 16:00.");
    expect(hour(m.cacheStarts)).toBe("14:00");
  });

  it("sans heure de fin, la durée affichée est une heure et la fin reste vide", () => {
    const m = scheduleMove(ev({ ends_at: null }), "2026-12-02", 15 * 60, true);
    expect(minutesDuration(ev({ ends_at: null }))).toBe(60);
    expect(m.starts_at).toBe("2026-12-02T15:00");
    expect(m.ends_at).toBe("");
    expect(m.cacheEnds).toBeNull();
  });

  it("une journée entière se décale de jours entiers, la durée en jours comprise", () => {
    const stage = ev({
      all_day: true,
      title: "Stage",
      starts_at: "2026-12-04T00:00:00+01:00",
      ends_at: "2026-12-06T00:00:00+01:00",
    });
    const m = shiftDays(stage, -2);
    expect(m.all_day).toBe(true);
    expect(m.starts_at).toBe("2026-12-02T00:00");
    expect(m.ends_at).toBe("2026-12-04T00:00");
    expect(dayOf(m.cacheStarts)).toBe("2026-12-02");
    expect(dayOf(m.cacheEnds!)).toBe("2026-12-04");
    expect(shiftDays(stage, 0).unchanged).toBe(true);
    expect(moveSentence("Stage", m)).toBe("« Stage » déplacé : mercredi 2 décembre au vendredi 4 décembre, toute la journée.");
  });

  it("un bloc sur plusieurs jours garde ses heures", () => {
    const block = ev({ starts_at: "2026-12-04T17:00:00Z", ends_at: "2026-12-06T11:00:00Z" });
    const m = shiftDays(block, 1);
    expect(m.all_day).toBe(false);
    expect(m.starts_at).toBe("2026-12-05T18:00");
    expect(m.ends_at).toBe("2026-12-07T12:00");
  });

  it("la colonne sous le pointeur, et rien hors de la semaine", () => {
    const days = ["2026-12-02", "2026-12-03"];
    const boxes = [
      box("entete", "2026-12-02", 80, 20, 100, 40),
      box("entete", "2026-12-03", 180, 20, 100, 40),
      box("heures", "2026-12-02", 80, 400, 100, 1100),
      box("heures", "2026-12-03", 180, 400, 100, 1100),
    ];
    expect(aim(420, 1000, boxes, 8, 19)).toMatchObject({ zone: "dehors" });
    expect(aim(200, 1000, boxes, 8, 19)).toMatchObject({ zone: "heures", jour: "2026-12-03", minutes: 14 * 60 });
    expect(aim(200, 30, boxes, 8, 19)).toMatchObject({ zone: "bande", jour: "2026-12-03", minutes: null });
    const m = scheduleMove(ev(), "2026-12-03", 14 * 60, true);
    expect(targetDays(m, days, false)).toEqual(["2026-12-03"]);
    const stage = shiftDays(ev({ all_day: true, starts_at: "2026-12-02T00:00:00+01:00", ends_at: "2026-12-03T00:00:00+01:00" }), 0);
    expect(targetDays({ ...stage, unchanged: false }, [...days, "2026-12-04"], true)).toEqual(["2026-12-02", "2026-12-03"]);
  });

  it("le cache de l'agenda prend les nouveaux horaires, y compris « à venir »", () => {
    const base = ev();
    const agenda: Agenda = {
      debut: "2026-11-30",
      fin: "2026-12-06",
      scope: "tout",
      show: "events",
      date: "2026-12-02",
      personne_id: null,
      q: null,
      favoris: false,
      hubs: [],
      poles: [],
      evenements: [base, ev({ id: 8, title: "Autre" })],
      taches: [],
      conges: [],
      anniversaires: [],
      total: 2,
      a_venir: { cette_semaine: [{ ...base, jour: "2026-12-02" }], semaine_prochaine: [], plus_tard: [] },
      abonnements: [],
    };
    const m = scheduleMove(base, "2026-12-03", 14 * 60, true);
    const next = agendaAfterMove(agenda, m);
    expect(next.evenements[0]!.starts_at).toBe(m.cacheStarts);
    expect(next.evenements[0]!.ends_at).toBe(m.cacheEnds);
    expect(next.evenements[1]!.title).toBe("Autre");
    expect(next.a_venir.cette_semaine[0]!.starts_at).toBe(m.cacheStarts);
    expect(next.a_venir.cette_semaine[0]!.jour).toBe("2026-12-02");
  });
});
