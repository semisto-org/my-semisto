import { useEffect, useRef, useState, type PointerEvent as ReactPointerEvent } from "react";
import type { Evenement } from "../../api/agenda";
import { useDeplacerEvenement } from "../../api/events";
import { ecartEnJours, jourDe } from "../../lib/dates";
import { useAnnouncer } from "../../lib/announce";
import { decalerJours, deplacementHoraire, dureeMinutes, joursCibles, phraseDeplacement, viser, type Boite, type Mouvement } from "./deplacement";
import { enTete, minutesDe } from "./placement";

// Pointer drag on the week grid (mouse and touch). A short press stays a click. Escape, a
// cancelled pointer, or a release outside a day drops nothing. The write is optimistic.

const SEUIL_PX = 8;
export const TITRE_GLISSER = "Glisser pour déplacer vers un autre jour ou une autre heure";

type Session = {
  evenement: Evenement;
  pointerId: number;
  x0: number;
  y0: number;
  actif: boolean;
  decalageMin: number;
  jourSaisi: string;
};

type Etat = {
  sourceId: number | null;
  apercu: Mouvement | null;
  invalide: boolean;
  cibles: string[];
};

const REPOS: Etat = { sourceId: null, apercu: null, invalide: false, cibles: [] };

export function useGlisserSemaine(jours: string[], debutH: number, finH: number) {
  const deplacer = useDeplacerEvenement();
  const [annonce, annoncer] = useAnnouncer();
  const [etat, setEtat] = useState<Etat>(REPOS);
  const session = useRef<Session | null>(null);
  const retirer = useRef<(() => void) | null>(null);
  const bloquerClic = useRef(false);
  const noeuds = useRef(new Map<string, HTMLElement>());
  const inscrits = useRef(new Map<string, (el: HTMLDivElement | null) => void>());
  const grille = useRef({ jours, debutH, finH });
  const enVol = useRef(false);
  grille.current = { jours, debutH, finH };
  enVol.current = deplacer.isPending;

  useEffect(
    () => () => {
      retirer.current?.();
      document.documentElement.classList.remove("grille-glisse", "grille-glisse-hors");
    },
    [],
  );

  useEffect(() => {
    const root = document.documentElement;
    const actif = etat.sourceId != null;
    root.classList.toggle("grille-glisse", actif && !etat.invalide);
    root.classList.toggle("grille-glisse-hors", actif && etat.invalide);
    return () => root.classList.remove("grille-glisse", "grille-glisse-hors");
  }, [etat.sourceId, etat.invalide]);

  const inscrire = (zone: "heures" | "entete", jour: string) => {
    const cle = `${zone}|${jour}`;
    let fn = inscrits.current.get(cle);
    if (!fn) {
      fn = (el) => {
        if (el) noeuds.current.set(cle, el);
        else noeuds.current.delete(cle);
      };
      inscrits.current.set(cle, fn);
    }
    return fn;
  };

  const boites = (): Boite[] => {
    const liste: Boite[] = [];
    for (const [cle, el] of noeuds.current) {
      const [zone, jour] = cle.split("|") as ["heures" | "entete", string];
      if (!jour) continue;
      const r = el.getBoundingClientRect();
      if (r.width <= 0 || r.height <= 0) continue;
      liste.push({ zone, jour, left: r.left, right: r.right, top: r.top, bottom: r.bottom });
    }
    return liste;
  };

  const poser = (s: Session, x: number, y: number): { mouvement: Mouvement | null; invalide: boolean } => {
    const { debutH: debut, finH: fin } = grille.current;
    const visee = viser(x, y, boites(), debut, fin);
    if (!visee.jour) return { mouvement: null, invalide: true };
    if (enTete(s.evenement)) {
      const delta = ecartEnJours(visee.jour, s.jourSaisi);
      return { mouvement: decalerJours(s.evenement, delta), invalide: false };
    }
    if (visee.zone === "heures" && visee.minutes != null) {
      return { mouvement: deplacementHoraire(s.evenement, visee.jour, visee.minutes - s.decalageMin, true), invalide: false };
    }
    if (visee.zone === "bande") {
      return { mouvement: deplacementHoraire(s.evenement, visee.jour, minutesDe(s.evenement.starts_at), false), invalide: false };
    }
    return { mouvement: null, invalide: true };
  };

  // The click is dispatched synchronously after pointerup, before a timeout. Escape happens
  // while the pointer is still down, so the flag has to survive until that later pointerup.
  const bloquerLeClicQuiSuit = () => {
    bloquerClic.current = true;
    window.setTimeout(() => {
      bloquerClic.current = false;
    }, 0);
  };
  const bloquerJusquAuProchainLacher = () => {
    bloquerClic.current = true;
    const fin = () => {
      window.removeEventListener("pointerup", fin, true);
      window.removeEventListener("pointercancel", fin, true);
      bloquerLeClicQuiSuit();
    };
    window.addEventListener("pointerup", fin, true);
    window.addEventListener("pointercancel", fin, true);
  };

  const terminer = (issue: "depose" | "annule" | "silence") => {
    const s = session.current;
    session.current = null;
    retirer.current?.();
    retirer.current = null;
    setEtat(REPOS);
    if (!s?.actif) return;
    if (issue === "annule") {
      bloquerJusquAuProchainLacher();
      annoncer("Déplacement annulé.");
      return;
    }
    bloquerLeClicQuiSuit();
  };

  const commencer = (ev: ReactPointerEvent<HTMLElement>, e: Evenement) => {
    if (e.can_write !== true || enVol.current || ev.button !== 0 || session.current) return;
    const { debutH: debut, finH: fin } = grille.current;
    const visee = viser(ev.clientX, ev.clientY, boites(), debut, fin);
    const brut = visee.minutes != null ? visee.minutes - minutesDe(e.starts_at) : 0;
    const s: Session = {
      evenement: e,
      pointerId: ev.pointerId,
      x0: ev.clientX,
      y0: ev.clientY,
      actif: false,
      decalageMin: Math.min(dureeMinutes(e), Math.max(0, brut)),
      jourSaisi: visee.jour ?? jourDe(e.starts_at),
    };
    session.current = s;

    const bouger = (pe: PointerEvent) => {
      const courante = session.current;
      if (!courante || pe.pointerId !== courante.pointerId) return;
      if (!courante.actif) {
        if (Math.hypot(pe.clientX - courante.x0, pe.clientY - courante.y0) < SEUIL_PX) return;
        courante.actif = true;
      }
      const { mouvement, invalide } = poser(courante, pe.clientX, pe.clientY);
      const semaine = grille.current.jours;
      setEtat({
        sourceId: courante.evenement.id,
        apercu: invalide ? null : mouvement,
        invalide,
        cibles: mouvement && !invalide ? joursCibles(mouvement, semaine, enTete(courante.evenement)) : [],
      });
    };

    const lacher = (pe: PointerEvent) => {
      const courante = session.current;
      if (!courante || pe.pointerId !== courante.pointerId) return;
      // pointercancel is the last event for that pointer: no click, no later pointerup.
      if (pe.type === "pointercancel") {
        const actif = courante.actif;
        terminer(actif ? "depose" : "silence");
        if (actif) annoncer("Déplacement annulé.");
        return;
      }
      if (!courante.actif) {
        terminer("silence");
        return;
      }
      const { mouvement, invalide } = poser(courante, pe.clientX, pe.clientY);
      const titre = courante.evenement.title;
      terminer("depose");
      if (invalide || !mouvement) {
        annoncer("Déplacement annulé.");
        return;
      }
      if (mouvement.inchange) return;
      annoncer(phraseDeplacement(titre, mouvement));
      deplacer.mutate(mouvement, {
        onError: () => annoncer(`Le déplacement de « ${titre} » n'a pas abouti. Il est resté à sa place.`),
      });
    };

    const clavier = (ke: KeyboardEvent) => {
      const courante = session.current;
      if (ke.key !== "Escape" || !courante) return;
      ke.preventDefault();
      terminer(courante.actif ? "annule" : "silence");
    };

    window.addEventListener("pointermove", bouger);
    window.addEventListener("pointerup", lacher);
    window.addEventListener("pointercancel", lacher);
    window.addEventListener("keydown", clavier);
    retirer.current = () => {
      window.removeEventListener("pointermove", bouger);
      window.removeEventListener("pointerup", lacher);
      window.removeEventListener("pointercancel", lacher);
      window.removeEventListener("keydown", clavier);
    };
  };

  const interdireClic = (ev: { preventDefault(): void }) => {
    if (!bloquerClic.current) return false;
    bloquerClic.current = false;
    ev.preventDefault();
    return true;
  };

  return { inscrire, commencer, interdireClic, annonce, ...etat };
}
