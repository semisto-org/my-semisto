import { describe, expect, it } from "vitest";
import { agendaApresDeplacement, type Agenda, type Evenement } from "../../api/agenda";
import { heure, jourDe } from "../../lib/dates";
import { minutesDe } from "./placement";
import { accrocher, decalerJours, deplacementHoraire, dureeMinutes, joursCibles, phraseDeplacement, viser, type Boite } from "./deplacement";

const ev = (extra: Partial<Evenement> = {}): Evenement => ({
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

const boite = (zone: Boite["zone"], jour: string, left: number, top: number, width: number, height: number): Boite => ({
  zone,
  jour,
  left,
  right: left + width,
  top,
  bottom: top + height,
});

describe("déplacement d'un événement sur la grille", () => {
  it("accroche au quart d'heure et garde l'événement dans la journée", () => {
    expect(accrocher(10 * 60 + 7, 120)).toBe(10 * 60);
    expect(accrocher(10 * 60 + 8, 120)).toBe(10 * 60 + 15);
    // 23:50 with two hours would cross midnight: the start clamps to 22:00.
    expect(accrocher(23 * 60 + 50, 120)).toBe(22 * 60);
  });

  it("lit un horaire de Bruxelles, hiver comme été", () => {
    const hiver = deplacementHoraire(ev(), "2026-12-02", 10 * 60, true);
    expect(hiver.inchange).toBe(true);
    expect(hiver.starts_at).toBe("2026-12-02T10:00");
    expect(hiver.ends_at).toBe("2026-12-02T12:00");
    expect(jourDe(hiver.cacheStarts)).toBe("2026-12-02");
    expect(minutesDe(hiver.cacheStarts)).toBe(10 * 60);
    expect(hiver.cacheStarts).toContain("+01:00");

    const ete = deplacementHoraire(ev({ starts_at: "2026-07-15T08:00:00Z", ends_at: "2026-07-15T10:00:00Z" }), "2026-07-15", 14 * 60, true);
    expect(ete.starts_at).toBe("2026-07-15T14:00");
    expect(ete.ends_at).toBe("2026-07-15T16:00");
    expect(ete.cacheStarts).toContain("+02:00");
    expect(minutesDe(ete.cacheStarts)).toBe(14 * 60);
  });

  it("un autre jour et une autre heure gardent la durée", () => {
    const m = deplacementHoraire(ev(), "2026-12-03", 14 * 60 + 4, true);
    expect(m.inchange).toBe(false);
    expect(m.all_day).toBe(false);
    expect(m.starts_at).toBe("2026-12-03T14:00");
    expect(m.ends_at).toBe("2026-12-03T16:00");
    expect(m.hubId).toBe(1);
    expect(phraseDeplacement(ev().title, m)).toBe("« Réunion des bénévoles » déplacé : jeudi 3 décembre, 14:00 à 16:00.");
    expect(heure(m.cacheStarts)).toBe("14:00");
  });

  it("sans heure de fin, la durée affichée est une heure et la fin reste vide", () => {
    const m = deplacementHoraire(ev({ ends_at: null }), "2026-12-02", 15 * 60, true);
    expect(dureeMinutes(ev({ ends_at: null }))).toBe(60);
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
    const m = decalerJours(stage, -2);
    expect(m.all_day).toBe(true);
    expect(m.starts_at).toBe("2026-12-02T00:00");
    expect(m.ends_at).toBe("2026-12-04T00:00");
    expect(jourDe(m.cacheStarts)).toBe("2026-12-02");
    expect(jourDe(m.cacheEnds!)).toBe("2026-12-04");
    expect(decalerJours(stage, 0).inchange).toBe(true);
    expect(phraseDeplacement("Stage", m)).toBe("« Stage » déplacé : mercredi 2 décembre au vendredi 4 décembre, toute la journée.");
  });

  it("un bloc sur plusieurs jours garde ses heures", () => {
    const bloc = ev({ starts_at: "2026-12-04T17:00:00Z", ends_at: "2026-12-06T11:00:00Z" });
    const m = decalerJours(bloc, 1);
    expect(m.all_day).toBe(false);
    expect(m.starts_at).toBe("2026-12-05T18:00");
    expect(m.ends_at).toBe("2026-12-07T12:00");
  });

  it("la colonne sous le pointeur, et rien hors de la semaine", () => {
    const jours = ["2026-12-02", "2026-12-03"];
    const boites = [
      boite("entete", "2026-12-02", 80, 20, 100, 40),
      boite("entete", "2026-12-03", 180, 20, 100, 40),
      boite("heures", "2026-12-02", 80, 400, 100, 1100),
      boite("heures", "2026-12-03", 180, 400, 100, 1100),
    ];
    expect(viser(420, 1000, boites, 8, 19)).toMatchObject({ zone: "dehors" });
    expect(viser(200, 1000, boites, 8, 19)).toMatchObject({ zone: "heures", jour: "2026-12-03", minutes: 14 * 60 });
    expect(viser(200, 30, boites, 8, 19)).toMatchObject({ zone: "bande", jour: "2026-12-03", minutes: null });
    const m = deplacementHoraire(ev(), "2026-12-03", 14 * 60, true);
    expect(joursCibles(m, jours, false)).toEqual(["2026-12-03"]);
    const stage = decalerJours(ev({ all_day: true, starts_at: "2026-12-02T00:00:00+01:00", ends_at: "2026-12-03T00:00:00+01:00" }), 0);
    expect(joursCibles({ ...stage, inchange: false }, [...jours, "2026-12-04"], true)).toEqual(["2026-12-02", "2026-12-03"]);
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
    const m = deplacementHoraire(base, "2026-12-03", 14 * 60, true);
    const suivant = agendaApresDeplacement(agenda, m);
    expect(suivant.evenements[0]!.starts_at).toBe(m.cacheStarts);
    expect(suivant.evenements[0]!.ends_at).toBe(m.cacheEnds);
    expect(suivant.evenements[1]!.title).toBe("Autre");
    expect(suivant.a_venir.cette_semaine[0]!.starts_at).toBe(m.cacheStarts);
    expect(suivant.a_venir.cette_semaine[0]!.jour).toBe("2026-12-02");
  });
});
