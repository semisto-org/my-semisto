import { useEffect, useMemo, useState, type CSSProperties } from "react";
import { usePourToi, type LigneNotif } from "../api/myNotifications";
import { ouvrirRecording } from "../lib/v1";

// Weekly Academy 2026-12-16: every new Academy registration is a small party.
// When My Semisto opens (or comes back into focus, as « Pour toi » refetches)
// and a registration arrived since the last party on this device, fruit falls
// from the top of the screen and a toast names the person and the session.
// The notification itself lives in « Pour toi » (kind `registration`); this
// only celebrates it once. Under prefers-reduced-motion, the toast alone.

const CLE = (userId: number) => `semisto:inscriptions-fetees:${userId}`;
// First visit on a device: only what arrived in the last day is celebrated.
const PREMIERE_FOIS_MS = 24 * 60 * 60 * 1000;
const DUREE_PLUIE_MS = 5200;
const DUREE_ANNONCE_MS = 9000;
export const FRUITS = ["🍎", "🍐", "🍒", "🍓", "🫐", "🍑", "🍊", "🍋", "🍇", "🥝", "🍏", "🌰"];

type Fete = { lignes: LigneNotif[] };

function nouvelles(lignes: LigneNotif[], deja: number | null, maintenant: number) {
  return lignes.filter((l) => {
    const id = Math.max(...l.ids);
    if (deja === null) return maintenant - new Date(l.created_at).getTime() < PREMIERE_FOIS_MS;
    return id > deja;
  });
}

function lire(userId: number): number | null {
  try {
    const v = window.localStorage.getItem(CLE(userId));
    return v === null ? null : Number(v);
  } catch {
    return null;
  }
}

function ecrire(userId: number, id: number) {
  try {
    window.localStorage.setItem(CLE(userId), String(id));
  } catch {
    // Private mode: the party may happen again, nothing breaks.
  }
}

const mouvementReduit = () =>
  typeof window.matchMedia === "function" && window.matchMedia("(prefers-reduced-motion: reduce)").matches;

export function FeteInscriptions({ userId, actif }: { userId: number | undefined; actif: boolean }) {
  const pourToi = usePourToi(actif);
  const [fete, setFete] = useState<Fete | null>(null);
  const [pluie, setPluie] = useState(false);

  const inscriptions = useMemo(
    () => [...(pourToi.data?.a_toi ?? []), ...(pourToi.data?.du_nouveau ?? [])].filter((l) => l.kind === "registration"),
    [pourToi.data],
  );

  useEffect(() => {
    if (!actif || userId === undefined || inscriptions.length === 0) return;
    const deja = lire(userId);
    const a_feter = nouvelles(inscriptions, deja, Date.now());
    const max = Math.max(deja ?? 0, ...inscriptions.flatMap((l) => l.ids));
    ecrire(userId, max);
    if (a_feter.length === 0) return;
    setFete({ lignes: a_feter });
    if (!mouvementReduit()) setPluie(true);
  }, [actif, userId, inscriptions]);

  useEffect(() => {
    if (!pluie) return;
    const t = window.setTimeout(() => setPluie(false), DUREE_PLUIE_MS);
    return () => window.clearTimeout(t);
  }, [pluie]);

  if (!fete) return null;
  return (
    <>
      {pluie && <PluieDeFruits />}
      <Annonce lignes={fete.lignes} onFin={() => setFete(null)} />
    </>
  );
}

// ~40 fruits, each with its own column, size, delay, speed, sway and spin.
// Seeded once per party, so a re-render never reshuffles them mid-fall.
export function PluieDeFruits({ nombre = 40 }: { nombre?: number }) {
  const fruits = useMemo(
    () =>
      Array.from({ length: nombre }, (_, i) => ({
        fruit: FRUITS[i % FRUITS.length]!,
        gauche: Math.random() * 100,
        taille: 22 + Math.random() * 18,
        retard: Math.random() * 1400,
        duree: 2600 + Math.random() * 1800,
        derive: (Math.random() - 0.5) * 120,
        tour: (Math.random() - 0.5) * 720,
      })),
    [nombre],
  );
  return (
    <div aria-hidden="true" data-pluie-de-fruits="" className="pointer-events-none fixed inset-0 z-[70] overflow-hidden">
      {fruits.map((f, i) => (
        <span
          key={i}
          className="fruit-qui-tombe absolute top-0 select-none leading-none"
          style={
            {
              left: `${f.gauche}%`,
              fontSize: `${f.taille}px`,
              animationDelay: `${f.retard}ms`,
              animationDuration: `${f.duree}ms`,
              "--derive": `${f.derive}px`,
              "--tour": `${f.tour}deg`,
            } as CSSProperties
          }
        >
          {f.fruit}
        </span>
      ))}
    </div>
  );
}

export function Annonce({ lignes, onFin }: { lignes: LigneNotif[]; onFin: () => void }) {
  const [pause, setPause] = useState(false);
  useEffect(() => {
    if (pause) return;
    const t = window.setTimeout(onFin, DUREE_ANNONCE_MS);
    return () => window.clearTimeout(t);
  }, [pause, onFin]);

  const une = lignes.length === 1 ? lignes[0]! : null;
  const titre = une ? "Nouvelle inscription" : `${lignes.length} nouvelles inscriptions`;
  const detail = une ? [une.title, une.project].filter(Boolean).join(" · ") : [...new Set(lignes.map((l) => l.project).filter(Boolean))].join(", ");

  return (
    <div role="status" aria-live="polite" className="pointer-events-none fixed inset-x-0 bottom-24 z-[71] flex justify-center px-4 lg:bottom-8">
      <div
        onMouseEnter={() => setPause(true)}
        onMouseLeave={() => setPause(false)}
        onFocus={() => setPause(true)}
        onBlur={() => setPause(false)}
        data-annonce-inscription=""
        className="sur-encre annonce-inscription pointer-events-auto flex w-full min-w-0 max-w-md items-center gap-3 rounded-menu bg-encre py-3 pl-3 pr-2 text-white shadow-toast"
      >
        <span aria-hidden="true" className="flex h-10 w-10 shrink-0 items-center justify-center rounded-full bg-white/10 text-xl">
          🍓
        </span>
        <span className="min-w-0 flex-1">
          <span className="block text-bouton font-black">{titre}</span>
          {detail && <span className="line-clamp-2 block text-sm text-texte-sur-encre">{detail}</span>}
        </span>
        {une?.recording_id && (
          <a
            href={ouvrirRecording(une.recording_id)}
            className="shrink-0 rounded-full px-2 py-1 text-bouton font-black text-bourgeon no-underline hover:underline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-bourgeon"
          >
            Voir
          </a>
        )}
        <button
          type="button"
          onClick={onFin}
          aria-label="Fermer"
          className="inline-flex h-8 w-8 shrink-0 items-center justify-center rounded-full text-texte-sur-encre hover:text-white focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-bourgeon"
        >
          <span aria-hidden="true">×</span>
        </button>
      </div>
    </div>
  );
}
