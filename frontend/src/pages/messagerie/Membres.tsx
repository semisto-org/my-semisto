import { useEffect, useId, useMemo, useRef, useState } from "react";
import { useMembresDuCanal } from "../../api/messagerie";
import { Avatar } from "../../ui/Avatar";

// The members of a channel, in its header: the first faces and the count
// (Slack-like); a click opens the list, people online first, with a search
// field from 9 people on. Escape or a click outside closes it.
const RECHERCHE_DES = 9;
const sansAccents = (t: string) => t.normalize("NFD").replace(/[̀-ͯ]/g, "").toLowerCase();

export function MembresDuCanal({ hubId, id }: { hubId: number | null; id: number }) {
  const membres = useMembresDuCanal(hubId, id);
  const [ouvert, setOuvert] = useState(false);
  const [q, setQ] = useState("");
  const boite = useRef<HTMLDivElement>(null);
  const bouton = useRef<HTMLButtonElement>(null);
  const titre = useId();

  useEffect(() => {
    if (!ouvert) return;
    const dehors = (e: PointerEvent) => {
      if (boite.current && !boite.current.contains(e.target as Node)) setOuvert(false);
    };
    document.addEventListener("pointerdown", dehors);
    return () => document.removeEventListener("pointerdown", dehors);
  }, [ouvert]);
  useEffect(() => setQ(""), [ouvert, id]);

  const liste = membres.data ?? [];
  const tries = useMemo(() => [...liste].sort((a, b) => Number(b.en_ligne) - Number(a.en_ligne)), [liste]);
  const visibles = q.trim() ? tries.filter((m) => sansAccents(m.name).includes(sansAccents(q.trim()))) : tries;
  if (liste.length === 0) return null;

  const enLigne = liste.filter((m) => m.en_ligne).length;
  const libelle = `${liste.length} ${liste.length > 1 ? "membres" : "membre"}`;
  const visages = tries.slice(0, 3);

  return (
    <div ref={boite} className="relative">
      <button
        ref={bouton}
        type="button"
        aria-expanded={ouvert}
        aria-haspopup="dialog"
        aria-label={`Membres du canal : ${libelle}${enLigne ? `, dont ${enLigne} en ligne` : ""}`}
        title="Membres du canal"
        onClick={() => setOuvert((o) => !o)}
        onKeyDown={(e) => {
          if (e.key === "Escape" && ouvert) {
            e.stopPropagation();
            setOuvert(false);
          }
        }}
        className="inline-flex h-11 items-center gap-1.5 rounded-lg px-2 text-pastille font-bold text-encre-douce hover:bg-survol-liste md:h-[29px] md:rounded-icone md:border md:border-encre/20 md:bg-white md:pl-1 md:pr-2.5 md:hover:bg-canevas focus-visible:outline-2 focus-visible:outline-prune"
      >
        <span aria-hidden="true" className="inline-flex">
          {visages.map((m, i) => (
            <span key={m.id} className={`rounded-full ring-2 ring-white ${i > 0 ? "-ml-1.5 hidden sm:inline-flex" : "inline-flex"}`}>
              <Avatar name={m.name} size={20} />
            </span>
          ))}
        </span>
        <span aria-hidden="true">{liste.length}</span>
      </button>
      {ouvert && (
        <div
          role="dialog"
          aria-labelledby={titre}
          onKeyDown={(e) => {
            if (e.key === "Escape") {
              e.stopPropagation();
              setOuvert(false);
              bouton.current?.focus();
            }
          }}
          className="absolute right-0 top-full z-30 mt-2 w-72 rounded-[14px] bg-white p-2 shadow-menu"
        >
          <p id={titre} className="m-0 flex items-baseline justify-between px-2 pb-1.5 pt-1 text-pastille font-bold text-encre">
            {libelle}
            {enLigne > 0 && <span className="font-normal text-texte-discret">{enLigne} en ligne</span>}
          </p>
          {liste.length >= RECHERCHE_DES && (
            <label className="mb-1 block px-1">
              <span className="sr-only">Chercher un membre</span>
              <input
                type="search"
                autoFocus
                value={q}
                onChange={(e) => setQ(e.target.value)}
                placeholder="Chercher un membre"
                className="h-[30px] w-full rounded-ligne border border-encre/12 bg-white px-2.5 text-pastille text-encre placeholder:text-texte-discret focus-visible:outline-2 focus-visible:outline-prune"
              />
            </label>
          )}
          <ul className="relative m-0 max-h-72 list-none overflow-y-auto p-0">
            {visibles.map((m) => (
              <li key={m.id} className="flex min-h-9 items-center gap-2.5 rounded-ligne px-2 text-courant text-encre">
                <Avatar name={m.name} size={24} present={m.en_ligne} />
                <span className="min-w-0 flex-1 truncate">
                  {m.name}
                  {m.moi && <span className="text-texte-discret"> (toi)</span>}
                </span>
                {m.en_ligne && <span className="sr-only">en ligne</span>}
              </li>
            ))}
            {visibles.length === 0 && <li className="px-2 py-2 text-pastille text-texte-discret">Personne de ce nom dans le canal.</li>}
          </ul>
        </div>
      )}
    </div>
  );
}
