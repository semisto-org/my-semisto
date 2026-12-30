import { createContext, useCallback, useContext, useEffect, useMemo, useRef, useState, type ReactNode } from "react";
import { createPortal } from "react-dom";
import { useOrderTasks, type ProjectTask, type ProjectTasks } from "../../api/projectTodoset";

// Le glisser-déposer des tâches à faire : par la poignée d'une ligne, dans sa
// liste ou vers une autre liste (ou un groupe) de l'écran. Pendant le geste, la
// ligne quitte sa place, une empreinte marque où elle tombera et un fantôme suit
// le pointeur (souris, stylet ou doigt). Lâchée, la tâche prend sa place tout de
// suite (l'ordre est tenu à l'écran jusqu'au rechargement), puis le serveur reçoit
// l'ordre complet du conteneur d'arrivée.

type Dragged = { tache: ProjectTask; depuis: number; hauteur: number; largeur: number; xOffset: number; yOffset: number };
type Target = { conteneurId: number; index: number };

type Drag = {
  // Le geste est offert (écran React, en écriture, sans filtre).
  actif: boolean;
  dragged: Dragged | null;
  cible: Target | null;
  // L'ordre tenu à l'écran après un dépôt, par conteneur, jusqu'au rechargement.
  ordre: Record<number, number[]> | null;
  byId: Map<number, ProjectTask>;
  // Appelé au pointerdown sur la poignée ; rend vrai si le geste a vraiment glissé
  // (le clic qui suit n'ouvre alors pas le menu).
  start: (e: React.PointerEvent<HTMLElement>, t: ProjectTask, containerId: number, row: HTMLElement) => void;
  hasDragged: () => boolean;
};

const DragCtx = createContext<Drag>({
  actif: false,
  dragged: null,
  cible: null,
  ordre: null,
  byId: new Map(),
  start: () => {},
  hasDragged: () => false,
});
export const useDrag = () => useContext(DragCtx);

const THRESHOLD = 5;
const EDGE = 80;

// Les tâches à faire de chaque conteneur de l'écran (tâches libres, listes, groupes).
function containersOf(data: ProjectTasks): Map<number, ProjectTask[]> {
  const m = new Map<number, ProjectTask[]>();
  const t = data.todoset;
  if (!t) return m;
  if (t.libres.list_id) m.set(t.libres.list_id, t.libres.taches);
  for (const l of t.listes) {
    m.set(l.id, l.taches);
    for (const g of l.groupes) m.set(g.id, g.taches);
  }
  return m;
}

export function DragAndDrop({
  data,
  projetId: projectId,
  actif: active,
  announce,
  children,
}: {
  data: ProjectTasks;
  projetId: string;
  actif: boolean;
  announce: (m: string) => void;
  children: ReactNode;
}) {
  const order = useOrderTasks(projectId);
  const [dragged, setDragged] = useState<Dragged | null>(null);
  const [target, setTarget] = useState<Target | null>(null);
  const [ordering, setOrder] = useState<Record<number, number[]> | null>(null);
  const ghost = useRef<HTMLDivElement>(null);
  const pointer = useRef({ x: 0, y: 0 });
  const hasDraggedRef = useRef(false);
  const targetRef = useRef<Target | null>(null);
  const containers = useMemo(() => containersOf(data), [data]);
  const byId = useMemo(() => {
    const m = new Map<number, ProjectTask>();
    containers.forEach((l) => l.forEach((t) => m.set(t.id, t)));
    return m;
  }, [containers]);
  const orderRef = useRef(ordering);
  orderRef.current = ordering;

  // Les données relues portent le nouvel ordre : l'ordre tenu à l'écran s'efface.
  useEffect(() => setOrder(null), [data]);

  const idsOf = useCallback(
    (containerId: number) => orderRef.current?.[containerId] ?? (containers.get(containerId) ?? []).map((t) => t.id),
    [containers],
  );

  // Où tomberait la tâche sous le pointeur : le conteneur survolé, et le rang parmi ses lignes.
  const aim = useCallback((x: number, y: number) => {
    const under = document.elementFromPoint(x, y);
    const zone = under?.closest<HTMLElement>("[data-drop]");
    if (!zone) return;
    const containerId = Number(zone.dataset.drop);
    const rows = [...zone.querySelectorAll<HTMLElement>(":scope > [data-todo]")];
    let index = rows.length;
    for (let i = 0; i < rows.length; i++) {
      const r = rows[i]!.getBoundingClientRect();
      if (y < r.top + r.height / 2) {
        index = i;
        break;
      }
    }
    const before = targetRef.current;
    if (before && before.conteneurId === containerId && before.index === index) return;
    targetRef.current = { conteneurId: containerId, index };
    setTarget(targetRef.current);
  }, []);

  const drop = useCallback(
    (g: Dragged) => {
      const c = targetRef.current;
      setDragged(null);
      setTarget(null);
      targetRef.current = null;
      if (!c) return;
      const id = g.tache.id;
      const departure = idsOf(g.depuis);
      const arrival = idsOf(c.conteneurId).filter((x) => x !== id);
      arrival.splice(Math.min(c.index, arrival.length), 0, id);
      if (c.conteneurId === g.depuis && arrival.join() === departure.join()) return;
      const before = orderRef.current;
      setOrder({ ...(before ?? {}), [g.depuis]: departure.filter((x) => x !== id), [c.conteneurId]: arrival });
      order.mutate(
        { conteneurId: c.conteneurId, ids: arrival, hubId: data.projet.hub_id },
        {
          onSuccess: () => announce(`« ${g.tache.title} » déplacée : ${arrival.indexOf(id) + 1} sur ${arrival.length}.`),
          onError: () => {
            setOrder(before);
            announce(`« ${g.tache.title} » n'a pas pu être déplacée. Rien n'a été modifié.`);
          },
        },
      );
    },
    [idsOf, order, data.projet.hub_id, announce],
  );

  const start = useCallback(
    (e: React.PointerEvent<HTMLElement>, t: ProjectTask, containerId: number, row: HTMLElement) => {
      if (!active || e.button !== 0 || order.isPending) return;
      const departure = { x: e.clientX, y: e.clientY };
      hasDraggedRef.current = false;
      let inProgress: Dragged | null = null;
      let loop = 0;
      const placeEvent = () => {
        if (!inProgress || !ghost.current) return;
        ghost.current.style.transform = `translate(${pointer.current.x - inProgress.xOffset}px, ${pointer.current.y - inProgress.yOffset}px) rotate(1.2deg)`;
      };
      // Près du bord de la fenêtre, la page défile toute seule pour atteindre une liste lointaine.
      const scroll = () => {
        const { y } = pointer.current;
        const h = window.innerHeight;
        const not = y < EDGE ? -Math.ceil((EDGE - y) / 6) : y > h - EDGE ? Math.ceil((y - (h - EDGE)) / 6) : 0;
        if (not) {
          window.scrollBy(0, not);
          aim(pointer.current.x, pointer.current.y);
        }
        loop = requestAnimationFrame(scroll);
      };
      const move = (ev: PointerEvent) => {
        pointer.current = { x: ev.clientX, y: ev.clientY };
        if (!inProgress) {
          if (Math.hypot(ev.clientX - departure.x, ev.clientY - departure.y) < THRESHOLD) return;
          const r = row.getBoundingClientRect();
          inProgress = { tache: t, depuis: containerId, hauteur: r.height, largeur: r.width, xOffset: departure.x - r.left, yOffset: departure.y - r.top };
          hasDraggedRef.current = true;
          targetRef.current = { conteneurId: containerId, index: idsOf(containerId).indexOf(t.id) };
          setDragged(inProgress);
          setTarget(targetRef.current);
          document.body.style.userSelect = "none";
          document.body.style.cursor = "grabbing";
          loop = requestAnimationFrame(scroll);
        }
        ev.preventDefault();
        placeEvent();
        aim(ev.clientX, ev.clientY);
      };
      const finish = (cancelled: boolean) => {
        window.removeEventListener("pointermove", move);
        window.removeEventListener("pointerup", release);
        window.removeEventListener("pointercancel", abandon);
        window.removeEventListener("keydown", escape);
        cancelAnimationFrame(loop);
        document.body.style.userSelect = "";
        document.body.style.cursor = "";
        if (!inProgress) return;
        if (cancelled) {
          setDragged(null);
          setTarget(null);
          targetRef.current = null;
        } else drop(inProgress);
      };
      const release = () => finish(false);
      const abandon = () => finish(true);
      const escape = (ev: KeyboardEvent) => {
        if (ev.key === "Escape") finish(true);
      };
      window.addEventListener("pointermove", move, { passive: false });
      window.addEventListener("pointerup", release);
      window.addEventListener("pointercancel", abandon);
      window.addEventListener("keydown", escape);
    },
    [active, order.isPending, idsOf, aim, drop],
  );

  // Le fantôme se place dès son premier rendu, sous le pointeur.
  useEffect(() => {
    if (!dragged || !ghost.current) return;
    ghost.current.style.transform = `translate(${pointer.current.x - dragged.xOffset}px, ${pointer.current.y - dragged.yOffset}px) rotate(1.2deg)`;
  }, [dragged]);

  const value = useMemo<Drag>(
    () => ({ actif: active, dragged, cible: target, ordre: ordering, byId, start, hasDragged: () => hasDraggedRef.current }),
    [active, dragged, target, ordering, byId, start],
  );

  return (
    <DragCtx.Provider value={value}>
      {children}
      {dragged &&
        createPortal(
          <div
            ref={ghost}
            aria-hidden="true"
            data-ghost
            style={{ width: dragged.largeur, height: dragged.hauteur }}
            className="pointer-events-none fixed left-0 top-0 z-50 flex items-center gap-3 rounded-xl border border-prune/20 bg-white px-3 shadow-[0_18px_40px_-12px_rgba(40,30,60,0.35)] ring-1 ring-prune/10"
          >
            <span className="flex h-5 w-5 flex-none rounded-md border-2 border-filet-champ" />
            <span className="min-w-0 truncate text-encre">{dragged.tache.title}</span>
          </div>,
          document.body,
        )}
    </DragCtx.Provider>
  );
}

// L'empreinte de la tâche glissée, là où elle tombera.
export function Fingerprint({ hauteur: height }: { hauteur: number }) {
  return (
    <li
      aria-hidden="true"
      data-fingerprint
      style={{ height: height }}
      className="my-0.5 list-none rounded-xl border-2 border-dashed border-prune/35 bg-prune/[0.06] transition-all duration-150"
    />
  );
}
