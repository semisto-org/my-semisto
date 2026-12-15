import { createContext, useCallback, useContext, useEffect, useMemo, useRef, useState, type ReactNode } from "react";
import { createPortal } from "react-dom";
import { useOrdonnerTaches, type TacheProjet, type TachesDuProjet } from "../../api/projectTodoset";

// Le glisser-déposer des tâches à faire : par la poignée d'une ligne, dans sa
// liste ou vers une autre liste (ou un groupe) de l'écran. Pendant le geste, la
// ligne quitte sa place, une empreinte marque où elle tombera et un fantôme suit
// le pointeur (souris, stylet ou doigt). Lâchée, la tâche prend sa place tout de
// suite (l'ordre est tenu à l'écran jusqu'au rechargement), puis le serveur reçoit
// l'ordre complet du conteneur d'arrivée.

type Glisse = { tache: TacheProjet; depuis: number; hauteur: number; largeur: number; decalageX: number; decalageY: number };
type Cible = { conteneurId: number; index: number };

type Glisser = {
  // Le geste est offert (écran React, en écriture, sans filtre).
  actif: boolean;
  glisse: Glisse | null;
  cible: Cible | null;
  // L'ordre tenu à l'écran après un dépôt, par conteneur, jusqu'au rechargement.
  ordre: Record<number, number[]> | null;
  parId: Map<number, TacheProjet>;
  // Appelé au pointerdown sur la poignée ; rend vrai si le geste a vraiment glissé
  // (le clic qui suit n'ouvre alors pas le menu).
  commencer: (e: React.PointerEvent<HTMLElement>, t: TacheProjet, conteneurId: number, ligne: HTMLElement) => void;
  aGlisse: () => boolean;
};

const GlisserCtx = createContext<Glisser>({
  actif: false,
  glisse: null,
  cible: null,
  ordre: null,
  parId: new Map(),
  commencer: () => {},
  aGlisse: () => false,
});
export const useGlisser = () => useContext(GlisserCtx);

const SEUIL = 5;
const BORD = 80;

// Les tâches à faire de chaque conteneur de l'écran (tâches libres, listes, groupes).
function conteneursDe(donnees: TachesDuProjet): Map<number, TacheProjet[]> {
  const m = new Map<number, TacheProjet[]>();
  const t = donnees.todoset;
  if (!t) return m;
  if (t.libres.list_id) m.set(t.libres.list_id, t.libres.taches);
  for (const l of t.listes) {
    m.set(l.id, l.taches);
    for (const g of l.groupes) m.set(g.id, g.taches);
  }
  return m;
}

export function GlisserDeposer({
  donnees,
  projetId,
  actif,
  annoncer,
  children,
}: {
  donnees: TachesDuProjet;
  projetId: string;
  actif: boolean;
  annoncer: (m: string) => void;
  children: ReactNode;
}) {
  const ordonner = useOrdonnerTaches(projetId);
  const [glisse, setGlisse] = useState<Glisse | null>(null);
  const [cible, setCible] = useState<Cible | null>(null);
  const [ordre, setOrdre] = useState<Record<number, number[]> | null>(null);
  const fantome = useRef<HTMLDivElement>(null);
  const pointeur = useRef({ x: 0, y: 0 });
  const aGlisseRef = useRef(false);
  const cibleRef = useRef<Cible | null>(null);
  const conteneurs = useMemo(() => conteneursDe(donnees), [donnees]);
  const parId = useMemo(() => {
    const m = new Map<number, TacheProjet>();
    conteneurs.forEach((l) => l.forEach((t) => m.set(t.id, t)));
    return m;
  }, [conteneurs]);
  const ordreRef = useRef(ordre);
  ordreRef.current = ordre;

  // Les données relues portent le nouvel ordre : l'ordre tenu à l'écran s'efface.
  useEffect(() => setOrdre(null), [donnees]);

  const idsDe = useCallback(
    (conteneurId: number) => ordreRef.current?.[conteneurId] ?? (conteneurs.get(conteneurId) ?? []).map((t) => t.id),
    [conteneurs],
  );

  // Où tomberait la tâche sous le pointeur : le conteneur survolé, et le rang parmi ses lignes.
  const viser = useCallback((x: number, y: number) => {
    const sous = document.elementFromPoint(x, y);
    const zone = sous?.closest<HTMLElement>("[data-depot]");
    if (!zone) return;
    const conteneurId = Number(zone.dataset.depot);
    const lignes = [...zone.querySelectorAll<HTMLElement>(":scope > [data-tache]")];
    let index = lignes.length;
    for (let i = 0; i < lignes.length; i++) {
      const r = lignes[i]!.getBoundingClientRect();
      if (y < r.top + r.height / 2) {
        index = i;
        break;
      }
    }
    const avant = cibleRef.current;
    if (avant && avant.conteneurId === conteneurId && avant.index === index) return;
    cibleRef.current = { conteneurId, index };
    setCible(cibleRef.current);
  }, []);

  const deposer = useCallback(
    (g: Glisse) => {
      const c = cibleRef.current;
      setGlisse(null);
      setCible(null);
      cibleRef.current = null;
      if (!c) return;
      const id = g.tache.id;
      const depart = idsDe(g.depuis);
      const arrivee = idsDe(c.conteneurId).filter((x) => x !== id);
      arrivee.splice(Math.min(c.index, arrivee.length), 0, id);
      if (c.conteneurId === g.depuis && arrivee.join() === depart.join()) return;
      const avant = ordreRef.current;
      setOrdre({ ...(avant ?? {}), [g.depuis]: depart.filter((x) => x !== id), [c.conteneurId]: arrivee });
      ordonner.mutate(
        { conteneurId: c.conteneurId, ids: arrivee, hubId: donnees.projet.hub_id },
        {
          onSuccess: () => annoncer(`« ${g.tache.title} » déplacée : ${arrivee.indexOf(id) + 1} sur ${arrivee.length}.`),
          onError: () => {
            setOrdre(avant);
            annoncer(`« ${g.tache.title} » n'a pas pu être déplacée. Rien n'a été modifié.`);
          },
        },
      );
    },
    [idsDe, ordonner, donnees.projet.hub_id, annoncer],
  );

  const commencer = useCallback(
    (e: React.PointerEvent<HTMLElement>, t: TacheProjet, conteneurId: number, ligne: HTMLElement) => {
      if (!actif || e.button !== 0 || ordonner.isPending) return;
      const depart = { x: e.clientX, y: e.clientY };
      aGlisseRef.current = false;
      let enCours: Glisse | null = null;
      let boucle = 0;
      const placer = () => {
        if (!enCours || !fantome.current) return;
        fantome.current.style.transform = `translate(${pointeur.current.x - enCours.decalageX}px, ${pointeur.current.y - enCours.decalageY}px) rotate(1.2deg)`;
      };
      // Près du bord de la fenêtre, la page défile toute seule pour atteindre une liste lointaine.
      const defiler = () => {
        const { y } = pointeur.current;
        const h = window.innerHeight;
        const pas = y < BORD ? -Math.ceil((BORD - y) / 6) : y > h - BORD ? Math.ceil((y - (h - BORD)) / 6) : 0;
        if (pas) {
          window.scrollBy(0, pas);
          viser(pointeur.current.x, pointeur.current.y);
        }
        boucle = requestAnimationFrame(defiler);
      };
      const bouger = (ev: PointerEvent) => {
        pointeur.current = { x: ev.clientX, y: ev.clientY };
        if (!enCours) {
          if (Math.hypot(ev.clientX - depart.x, ev.clientY - depart.y) < SEUIL) return;
          const r = ligne.getBoundingClientRect();
          enCours = { tache: t, depuis: conteneurId, hauteur: r.height, largeur: r.width, decalageX: depart.x - r.left, decalageY: depart.y - r.top };
          aGlisseRef.current = true;
          cibleRef.current = { conteneurId, index: idsDe(conteneurId).indexOf(t.id) };
          setGlisse(enCours);
          setCible(cibleRef.current);
          document.body.style.userSelect = "none";
          document.body.style.cursor = "grabbing";
          boucle = requestAnimationFrame(defiler);
        }
        ev.preventDefault();
        placer();
        viser(ev.clientX, ev.clientY);
      };
      const finir = (annule: boolean) => {
        window.removeEventListener("pointermove", bouger);
        window.removeEventListener("pointerup", lacher);
        window.removeEventListener("pointercancel", abandonner);
        window.removeEventListener("keydown", echap);
        cancelAnimationFrame(boucle);
        document.body.style.userSelect = "";
        document.body.style.cursor = "";
        if (!enCours) return;
        if (annule) {
          setGlisse(null);
          setCible(null);
          cibleRef.current = null;
        } else deposer(enCours);
      };
      const lacher = () => finir(false);
      const abandonner = () => finir(true);
      const echap = (ev: KeyboardEvent) => {
        if (ev.key === "Escape") finir(true);
      };
      window.addEventListener("pointermove", bouger, { passive: false });
      window.addEventListener("pointerup", lacher);
      window.addEventListener("pointercancel", abandonner);
      window.addEventListener("keydown", echap);
    },
    [actif, ordonner.isPending, idsDe, viser, deposer],
  );

  // Le fantôme se place dès son premier rendu, sous le pointeur.
  useEffect(() => {
    if (!glisse || !fantome.current) return;
    fantome.current.style.transform = `translate(${pointeur.current.x - glisse.decalageX}px, ${pointeur.current.y - glisse.decalageY}px) rotate(1.2deg)`;
  }, [glisse]);

  const valeur = useMemo<Glisser>(
    () => ({ actif, glisse, cible, ordre, parId, commencer, aGlisse: () => aGlisseRef.current }),
    [actif, glisse, cible, ordre, parId, commencer],
  );

  return (
    <GlisserCtx.Provider value={valeur}>
      {children}
      {glisse &&
        createPortal(
          <div
            ref={fantome}
            aria-hidden="true"
            data-fantome
            style={{ width: glisse.largeur, height: glisse.hauteur }}
            className="pointer-events-none fixed left-0 top-0 z-50 flex items-center gap-3 rounded-xl border border-prune/20 bg-white px-3 shadow-[0_18px_40px_-12px_rgba(40,30,60,0.35)] ring-1 ring-prune/10"
          >
            <span className="flex h-5 w-5 flex-none rounded-md border-2 border-filet-champ" />
            <span className="min-w-0 truncate text-encre">{glisse.tache.title}</span>
          </div>,
          document.body,
        )}
    </GlisserCtx.Provider>
  );
}

// L'empreinte de la tâche glissée, là où elle tombera.
export function Empreinte({ hauteur }: { hauteur: number }) {
  return (
    <li
      aria-hidden="true"
      data-empreinte
      style={{ height: hauteur }}
      className="my-0.5 list-none rounded-xl border-2 border-dashed border-prune/35 bg-prune/[0.06] transition-all duration-150"
    />
  );
}
