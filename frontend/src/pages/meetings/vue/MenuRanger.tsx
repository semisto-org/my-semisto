import { useEffect, useRef, useState } from "react";
import { useFileTask, type MeetingAction, type MeetingPage } from "../../../api/meetings";
import { focus } from "../../academy/CadreAcademy";
import { refusal, type Feedback } from "../Common";

// The targets read « Projet · Liste »: the list first, its project under it.
const coupe = (label: string) => {
  const i = label.lastIndexOf(" · ");
  return i < 0 ? { liste: label, projet: "" } : { liste: label.slice(i + 3), projet: label.slice(0, i) };
};
const liste = (label: string) => coupe(label).liste;
const projet = (label: string) => coupe(label).projet;

export function IconeRanger({ size = 15 }: { size?: number }) {
  return (
    <svg width={size} height={size} viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
      <path d="M3 7h18v12a1 1 0 0 1-1 1H4a1 1 0 0 1-1-1zM3 7l2-3h14l2 3M9 12h6" />
    </svg>
  );
}

// The searchable « Ranger » popover of a task row (drawer and closing screen):
// moves the task born with the action into another list, or, when none was
// born (a project without to-dos), creates it there. Escape or a click outside
// closes it.
export function MenuRanger({ m, a, feedback, onFin, className = "top-11 right-2" }: { m: MeetingPage; a: MeetingAction; feedback: Feedback; onFin: () => void; className?: string }) {
  const ranger = useFileTask(m.id);
  const [cherche, setCherche] = useState("");
  const boite = useRef<HTMLDivElement>(null);
  const listes = m.task_targets?.lists ?? [];
  const trouvees = listes.filter((l) => l.label.toLowerCase().includes(cherche.trim().toLowerCase()));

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

  return (
    <div ref={boite} role="dialog" aria-label={`Ranger « ${a.body} »`} className={`absolute z-20 w-80 rounded-2xl bg-white p-2 shadow-modal ${className}`} data-testid="focus-file-menu">
      <p className="m-0 px-2 pt-1 pb-2 text-xs font-black uppercase tracking-[0.08em] text-texte-discret">Ranger dans une liste</p>
      <input
        autoFocus
        value={cherche}
        onChange={(e) => setCherche(e.target.value)}
        onKeyDown={(e) => e.key === "Escape" && (e.stopPropagation(), onFin())}
        aria-label="Chercher une liste"
        className={`mb-1 h-9 w-full rounded-lg border-[1.5px] border-encre/14 px-2.5 text-sm ${focus}`}
      />
      <ul className="m-0 max-h-56 list-none overflow-y-auto p-0">
        {trouvees.map((l) => (
          <li key={l.id}>
            <button
              type="button"
              disabled={ranger.isPending}
              onClick={() => choisir(l.id, l.label)}
              className={`flex w-full flex-col items-start rounded-lg px-2.5 py-1.5 text-left hover:bg-survol-liste disabled:opacity-60 ${focus}`}
            >
              <span className="w-full truncate text-sm font-bold text-encre">{liste(l.label)}</span>
              {projet(l.label) && <span className="w-full truncate text-xs text-texte-discret">{projet(l.label)}</span>}
            </button>
          </li>
        ))}
        {trouvees.length === 0 && <li className="px-2.5 py-2 text-sm text-texte-discret">Aucune liste ne correspond.</li>}
      </ul>
    </div>
  );
}
