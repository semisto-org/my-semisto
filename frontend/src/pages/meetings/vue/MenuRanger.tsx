import { useEffect, useLayoutEffect, useRef, useState, type CSSProperties, type FormEvent } from "react";
import { createPortal } from "react-dom";
import { useCreateCollectiveList, useFileTask, type MeetingAction, type MeetingPage } from "../../../api/meetings";
import { focus } from "../../academy/CadreAcademy";
import { refusal, type Feedback } from "../Common";

// The project targets read « Projet · Liste »: the list first, its project under it.
const coupe = (label: string) => {
  const i = label.lastIndexOf(" · ");
  return i < 0 ? { liste: label, projet: "" } : { liste: label.slice(i + 3), projet: label.slice(0, i) };
};
const COLLECTIF = "Tâches du collectif";
const compte = (n: number) => (n === 0 ? "vide" : n === 1 ? "1 tâche" : `${n} tâches`);
const sansAccents = (t: string) => t.normalize("NFD").replace(/[\u0300-\u036f]/g, "").toLowerCase();

export function IconeRanger({ size = 15 }: { size?: number }) {
  return (
    <svg width={size} height={size} viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
      <path d="M3 7h18v12a1 1 0 0 1-1 1H4a1 1 0 0 1-1-1zM3 7l2-3h14l2 3M9 12h6" />
    </svg>
  );
}

const titreSection = "m-0 px-2.5 pt-2 pb-1 text-[11px] font-black uppercase tracking-[0.08em] text-texte-discret";

// The searchable « Ranger » popover of a task row (drawer and closing screen).
// The collective's « Tâches » lists come first (Michael, 2026-12-17), then the
// lists of the projects, and « + Nouvelle liste… » creates one in the
// collective's section and files the task there at once. It moves the task
// born with the action, or, when none was born (a project without to-dos),
// creates it there. Escape or a click outside closes it.
export function MenuRanger({ m, a, feedback, onFin }: { m: MeetingPage; a: MeetingAction; feedback: Feedback; onFin: () => void }) {
  const ranger = useFileTask(m.id);
  const creer = useCreateCollectiveList();
  const [cherche, setCherche] = useState("");
  const [nouvelle, setNouvelle] = useState<string | null>(null);
  const boite = useRef<HTMLDivElement>(null);
  const q = sansAccents(cherche.trim());
  const collectif = (m.task_targets?.collective_lists ?? []).filter((l) => sansAccents(l.title).includes(q));
  const projets = (m.task_targets?.lists ?? []).filter((l) => sansAccents(l.label).includes(q));
  const todosetId = m.task_targets?.collective_todoset_id ?? null;
  const enCours = ranger.isPending || creer.isPending;
  const offreCollectif = (m.task_targets?.collective_lists?.length ?? 0) > 0 || todosetId !== null;

  // The popover floats above the page (the drawer and the closing screen
  // scroll and would cut it): under its row, or above it when the window has
  // no room below, right-aligned on the row, its list as tall as the room.
  const ancre = useRef<HTMLSpanElement>(null);
  const [place, setPlace] = useState<{ style: CSSProperties; liste: number } | null>(null);
  // Inside a modal <dialog> (the closing screen), the popover stays in its top layer.
  const [hote, setHote] = useState<HTMLElement | null>(null);
  useLayoutEffect(() => {
    setHote(ancre.current?.closest("dialog") ?? document.body);
  }, []);
  useLayoutEffect(() => {
    const poser = () => {
      const ligneRect = ancre.current?.parentElement?.getBoundingClientRect();
      if (!ligneRect) return;
      const marge = 8;
      const dessous = window.innerHeight - ligneRect.bottom - marge;
      const dessus = ligneRect.top - marge;
      const enBas = dessous >= 360 || dessous >= dessus;
      const right = Math.max(marge, window.innerWidth - ligneRect.right + 8);
      const style: CSSProperties = enBas ? { top: ligneRect.bottom + 4, right } : { bottom: window.innerHeight - ligneRect.top + 4, right };
      setPlace({ style, liste: Math.max(120, Math.min(256, (enBas ? dessous : dessus) - 140)) });
    };
    poser();
    window.addEventListener("resize", poser);
    window.addEventListener("scroll", poser, true);
    return () => {
      window.removeEventListener("resize", poser);
      window.removeEventListener("scroll", poser, true);
    };
  }, []);

  useEffect(() => {
    const dehors = (e: PointerEvent) => {
      if (boite.current && !boite.current.contains(e.target as Node)) onFin();
    };
    document.addEventListener("pointerdown", dehors);
    return () => document.removeEventListener("pointerdown", dehors);
  }, [onFin]);

  const choisir = (id: number, label: string) =>
    ranger.mutate(
      a.todo
        ? { kind: "move", actionId: a.id, todolist_recording_id: id }
        : { kind: "promote", actionId: a.id, todolist_recording_id: id, assignee_id: a.assignee_ids[0] ?? null, due_on: null },
      {
        onSuccess: () => {
          onFin();
          feedback.announce(`« ${a.body} » est rangée dans ${label}.`);
        },
        onError: (e) => feedback.announce(refusal(e)),
      },
    );

  const creerEtRanger = (e: FormEvent) => {
    e.preventDefault();
    const titre = (nouvelle ?? "").trim();
    if (!titre || todosetId === null || enCours) return;
    creer.mutate(
      { todosetId, title: titre },
      { onSuccess: (id) => choisir(id, `${COLLECTIF} · ${titre}`), onError: (err) => feedback.announce(refusal(err)) },
    );
  };

  const ligne = `flex w-full items-center rounded-lg px-2.5 text-left hover:bg-survol-liste disabled:opacity-60 ${focus}`;
  const rien = collectif.length === 0 && projets.length === 0;

  const menu = (
    <div ref={boite} role="dialog" aria-label={`Ranger « ${a.body} »`} style={place?.style} className={`fixed z-[70] w-80 max-w-[calc(100vw-1rem)] rounded-2xl border border-encre/10 bg-white p-2.5 text-left shadow-modal ${place ? "" : "invisible"}`} data-testid="focus-file-menu">
      <p className="m-0 px-1 pt-0.5 pb-2 text-xs font-black uppercase tracking-[0.08em] text-texte-discret">{offreCollectif ? "Ranger dans les tâches du collectif" : "Ranger dans une liste"}</p>
      <input
        autoFocus
        value={cherche}
        onChange={(e) => setCherche(e.target.value)}
        onKeyDown={(e) => e.key === "Escape" && (e.stopPropagation(), onFin())}
        aria-label="Chercher une liste"
        className={`mb-1.5 h-[38px] w-full rounded-[10px] border-[1.5px] border-encre/16 px-3 text-sm ${focus}`}
      />
      <div className="overflow-y-auto" style={{ maxHeight: place?.liste ?? 256 }}>
        {collectif.length > 0 && (
          <ul className="m-0 list-none p-0" aria-label={COLLECTIF} data-testid="file-collective">
            {collectif.map((l) => (
              <li key={l.id}>
                <button type="button" disabled={enCours} onClick={() => choisir(l.id, `${COLLECTIF} · ${l.title}`)} className={`${ligne} h-9 justify-between gap-3`}>
                  <span className="min-w-0 truncate text-sm font-bold text-encre">{l.title}</span>
                  <span className="shrink-0 text-xs text-texte-discret">{compte(l.open_count)}</span>
                </button>
              </li>
            ))}
          </ul>
        )}
        {projets.length > 0 && (
          <>
            {offreCollectif && <p className={titreSection}>Dans un projet</p>}
            <ul className="m-0 list-none p-0" aria-label="Dans un projet" data-testid="file-projects">
              {projets.map((l) => (
                <li key={l.id}>
                  <button type="button" disabled={enCours} onClick={() => choisir(l.id, l.label)} className={`${ligne} flex-col items-start py-1.5`}>
                    <span className="w-full truncate text-sm font-bold text-encre">{coupe(l.label).liste}</span>
                    {coupe(l.label).projet && <span className="w-full truncate text-xs text-texte-discret">{coupe(l.label).projet}</span>}
                  </button>
                </li>
              ))}
            </ul>
          </>
        )}
        {rien && <p className="m-0 px-2.5 py-2 text-sm text-texte-discret">Aucune liste ne correspond.</p>}
      </div>
      {todosetId !== null &&
        (nouvelle === null ? (
          <button
            type="button"
            onClick={() => setNouvelle(cherche.trim())}
            className={`mt-1 flex h-9 w-full items-center rounded-none border-0 border-t border-encre/8 bg-transparent px-2.5 text-left text-sm font-bold text-prune hover:bg-survol-liste ${focus}`}
          >
            + Nouvelle liste…
          </button>
        ) : (
          <form onSubmit={creerEtRanger} className="mt-1 flex gap-1.5 border-t border-encre/8 pt-2" aria-label="Nouvelle liste">
            <input
              autoFocus
              value={nouvelle}
              onChange={(e) => setNouvelle(e.target.value)}
              onKeyDown={(e) => e.key === "Escape" && (e.stopPropagation(), setNouvelle(null))}
              aria-label="Nom de la nouvelle liste"
              className={`h-9 min-w-0 flex-1 rounded-[10px] border-[1.5px] border-encre/16 px-2.5 text-sm ${focus}`}
            />
            <button type="submit" disabled={!nouvelle.trim() || enCours} className={`h-9 shrink-0 rounded-full bg-vert-action px-3.5 text-sm font-bold text-white disabled:opacity-50 ${focus}`}>
              Créer et ranger
            </button>
          </form>
        ))}
    </div>
  );

  return (
    <>
      <span ref={ancre} hidden />
      {hote && createPortal(menu, hote)}
    </>
  );
}
