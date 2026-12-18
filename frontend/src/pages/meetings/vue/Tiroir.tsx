import { useEffect, useId, useRef, useState, type ReactNode } from "react";
import { useEditAction, useRemoveAction, useSettleAction, type MeetingAction, type MeetingPage } from "../../../api/meetings";
import { Visages } from "./Visage";
import { MenuRanger, IconeRanger } from "./MenuRanger";
import { focus } from "../../academy/CadreAcademy";
import { refusal, type Feedback } from "../Common";

// Le tiroir du bas : « Tâches et décisions de la réunion ». Replié, une barre
// avec les compteurs ; ouvert, la liste à gérer. Une tâche : sa case, son
// libellé, ses porteurs (des visages) ; au survol, « Ranger », « Modifier »,
// « Supprimer ». Quand une tâche s'ajoute, le tiroir sautille, son compteur
// pétille et la nouvelle ligne glisse sur un éclat miel.

const fait = (a: MeetingAction) => a.state === "todo_done" || a.state === "done_inline";
const icone = `grid h-8 w-8 place-items-center rounded-lg ${focus}`;

export function Tiroir({
  m,
  feedback,
  ouvert,
  onOuvrir,
  rebond,
  onNouvelle,
  decisions,
  nbDecisions = 0,
  barreMobile = true,
}: {
  m: MeetingPage;
  feedback: Feedback;
  ouvert: boolean;
  onOuvrir: (o: boolean) => void;
  rebond: number;
  onNouvelle: () => void;
  decisions?: ReactNode;
  nbDecisions?: number;
  // Phone, « Notes » tab: closed, the bar steps aside for the footer's « Tâches ».
  barreMobile?: boolean;
}) {
  const [aide, setAide] = useState(false);
  // Le saut se rejoue à chaque ajout : la classe d'animation se pose, puis s'en va.
  const [saute, setSaute] = useState(false);
  useEffect(() => {
    if (!rebond) return;
    setSaute(true);
    const t = window.setTimeout(() => setSaute(false), 800);
    return () => window.clearTimeout(t);
  }, [rebond]);
  const [nouvelles, setNouvelles] = useState<Set<number>>(new Set());
  const connues = useRef(new Set(m.actions.map((a) => a.id)));
  const idCorps = useId();
  const n = m.actions.length;
  const aFaire = m.actions.filter((a) => !fait(a)).length;

  // Les tâches arrivées depuis l'ouverture de la vue s'allument une fois.
  useEffect(() => {
    const neuves = m.actions.filter((a) => !connues.current.has(a.id)).map((a) => a.id);
    if (neuves.length === 0) return;
    neuves.forEach((id) => connues.current.add(id));
    setNouvelles(new Set(neuves));
  }, [m.actions]);

  return (
    <section
      aria-label="Tâches et décisions de la réunion"
      className={`absolute inset-x-0 bottom-0 z-[5] flex flex-col rounded-t-[18px] bg-white shadow-[0_-10px_30px_rgba(43,40,64,0.12)] ${saute ? "motion-safe:animate-[tiroir-saute_.7s_ease-out]" : ""} ${ouvert ? "h-[min(62vh,460px)]" : barreMobile ? "" : "max-lg:hidden"}`}
      data-testid="focus-drawer"
      data-open={ouvert ? "true" : "false"}
    >
      <div className="flex h-14 flex-none items-center gap-3 px-3 sm:px-6">
        <button
          type="button"
          onClick={() => onOuvrir(!ouvert)}
          aria-expanded={ouvert}
          aria-controls={idCorps}
          className={`flex min-w-0 flex-1 items-center gap-2.5 rounded-lg py-2 text-left ${focus}`}
        >
          <svg className={`flex-none text-encre transition-transform ${ouvert ? "" : "rotate-180"}`} width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2.4" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
            <path d="m6 9 6 6 6-6" />
          </svg>
          <span className="truncate text-[15px] font-black text-encre">
            <span className="hidden sm:inline">Tâches et décisions de la réunion</span>
            <span className={nbDecisions > 0 ? "sr-only" : "sm:hidden"}>Tâches et décisions</span>
          </span>
          <Compteur pop={saute} testId="focus-drawer-tasks">
            {n} {n > 1 ? "tâches" : "tâche"}
          </Compteur>
          {nbDecisions > 0 && (
            <Compteur pop={false} testId="focus-drawer-decisions">
              {nbDecisions} {nbDecisions > 1 ? "décisions" : "décision"}
            </Compteur>
          )}
        </button>
        <div className="relative flex-none">
          <button
            type="button"
            onClick={() => setAide((a) => !a)}
            aria-expanded={aide}
            aria-label="À quoi sert ce tiroir ?"
            className={`grid h-8 w-8 place-items-center rounded-full border-[1.5px] border-encre/18 text-sm font-black text-encre-douce hover:border-prune ${focus}`}
          >
            ?
          </button>
          {aide && (
            <div role="note" className="absolute right-0 bottom-11 w-72 rounded-2xl bg-encre p-4 text-sm leading-relaxed text-white shadow-modal">
              Tout ce que la réunion produit atterrit ici : les tâches et les décisions. Elles rejoignent le compte rendu ; à la fin, on range les tâches dans les listes.
            </div>
          )}
        </div>
        <button type="button" onClick={() => onOuvrir(!ouvert)} className={`hidden h-9 flex-none rounded-full px-3 text-sm font-bold text-encre-douce hover:bg-encre/[0.06] sm:inline-flex sm:items-center ${focus}`}>
          {ouvert ? "Replier" : "Voir et gérer"}
        </button>
      </div>
      <div id={idCorps} hidden={!ouvert} className="min-h-0 flex-1 overflow-y-auto border-t border-encre/8 px-3 pt-4 pb-6 sm:px-6">
        <div className={`grid gap-8 ${decisions ? "lg:grid-cols-[minmax(0,1fr)_minmax(0,0.62fr)]" : ""}`}>
          <div>
            <div className="mb-2 flex items-center justify-between gap-3">
              <h3 className="m-0 text-xs font-black uppercase tracking-[0.08em] text-texte-discret">
                Tâches · {aFaire} à faire
              </h3>
              <button type="button" onClick={onNouvelle} className={`h-8 rounded-full bg-vert-action px-3 text-[13px] font-bold text-white hover:bg-vert-action-fort ${focus}`}>
                + Nouvelle tâche
              </button>
            </div>
            {n === 0 ? (
              <p className="m-0 rounded-xl bg-fond-vide px-3 py-4 text-sm text-texte-discret">Pas encore de tâche. Elles s'ajoutent à droite, pendant le point.</p>
            ) : (
              <ul className="m-0 flex list-none flex-col p-0" data-testid="focus-drawer-list">
                {m.actions.map((a) => (
                  <LigneTache key={a.id} m={m} a={a} feedback={feedback} nouvelle={nouvelles.has(a.id)} />
                ))}
              </ul>
            )}
          </div>
          {decisions}
        </div>
      </div>
    </section>
  );
}

function Compteur({ children, pop, testId }: { children: ReactNode; pop: boolean; testId: string }) {
  return (
    <span className="relative flex-none" data-testid={testId}>
      <span className={`inline-flex h-6 items-center rounded-full border-[1.5px] border-encre-douce/70 bg-white px-2.5 text-xs font-bold whitespace-nowrap text-encre-douce ${pop ? "motion-safe:animate-[compteur-pop_.6s_ease-out]" : ""}`}>{children}</span>
      {pop && (
        <span aria-hidden="true" className="pointer-events-none absolute inset-0 motion-reduce:hidden">
          {[
            [-18, -16, "#e8b93a"],
            [16, -18, "#5b5781"],
            [26, 4, "#3d7d42"],
            [-24, 6, "#e8b93a"],
            [4, -24, "#3d7d42"],
          ].map(([dx, dy, c], i) => (
            <span
              key={i}
              className="absolute top-1/2 left-1/2 h-1.5 w-1.5 rounded-[2px] opacity-0 motion-safe:animate-[etincelle_.7s_ease-out]"
              style={{ background: c as string, ["--dx" as string]: `${dx}px`, ["--dy" as string]: `${dy}px` }}
            />
          ))}
        </span>
      )}
    </span>
  );
}

function LigneTache({ m, a, feedback, nouvelle }: { m: MeetingPage; a: MeetingAction; feedback: Feedback; nouvelle: boolean }) {
  const regler = useSettleAction(m.id);
  const modifier = useEditAction(m.id);
  const supprimer = useRemoveAction(m.id);
  const [mode, setMode] = useState<"lire" | "modifier" | "supprimer" | "ranger">("lire");
  const [texte, setTexte] = useState(a.body);
  const listes = [...(m.task_targets?.collective_lists ?? []), ...(m.task_targets?.lists ?? [])];
  const rangeable = listes.length > 0 || (m.task_targets?.collective_todoset_id ?? null) !== null;
  const coche = fait(a);
  const rangee = a.todo && a.todo.in_meeting_list === false ? a.todo.location : null;

  const enregistrer = () => {
    const t = texte.trim();
    if (!t || modifier.isPending) return;
    modifier.mutate(
      { actionId: a.id, body: t, assignee_ids: a.assignee_ids },
      { onSuccess: () => setMode("lire"), onError: (e) => feedback.announce(refusal(e)) },
    );
  };

  if (mode === "modifier") {
    return (
      <li className="flex items-center gap-2 border-b border-encre/7 py-2">
        <input
          autoFocus
          value={texte}
          onChange={(e) => setTexte(e.target.value)}
          onKeyDown={(e) => {
            if (e.key === "Enter") enregistrer();
            if (e.key === "Escape") setMode("lire");
          }}
          aria-label="Libellé de la tâche"
          className={`h-10 min-w-0 flex-1 rounded-lg border-[1.5px] border-prune bg-white px-3 text-[15px] ${focus}`}
        />
        <button type="button" onClick={enregistrer} className={`h-9 rounded-full bg-encre px-3.5 text-sm font-bold text-white ${focus}`}>
          Enregistrer
        </button>
        <button type="button" onClick={() => setMode("lire")} className={`h-9 rounded-full px-3 text-sm font-bold text-encre-douce hover:bg-encre/[0.06] ${focus}`}>
          Annuler
        </button>
      </li>
    );
  }
  if (mode === "supprimer") {
    return (
      <li className="flex flex-wrap items-center gap-2 border-b border-encre/7 bg-tuile-rose/40 px-2 py-2">
        <span className="min-w-0 flex-1 text-sm text-encre">Supprimer « {a.body} » ?</span>
        <button
          type="button"
          autoFocus
          onClick={() =>
            supprimer.mutate(a.id, {
              onSuccess: () => feedback.announce(`« ${a.body} » est supprimée.`),
              onError: (e) => {
                setMode("lire");
                feedback.announce(refusal(e));
              },
            })
          }
          className={`h-9 rounded-full bg-alerte px-3.5 text-sm font-bold text-white ${focus}`}
        >
          Supprimer
        </button>
        <button type="button" onClick={() => setMode("lire")} className={`h-9 rounded-full px-3 text-sm font-bold text-encre-douce hover:bg-encre/[0.06] ${focus}`}>
          Garder
        </button>
      </li>
    );
  }

  return (
    <li
      className={`group relative flex min-h-12 items-center gap-3 border-b border-encre/7 px-1 py-1.5 hover:bg-[#faf8f3] ${nouvelle ? "motion-safe:animate-[arrivee-ligne_1.2s_ease-out]" : ""}`}
      data-testid="focus-drawer-task"
    >
      <button
        type="button"
        role="checkbox"
        aria-checked={coche}
        aria-label={`${coche ? "Rouvrir" : "Marquer faite"} : ${a.body}`}
        onClick={() => regler.mutate({ actionId: a.id, settled: !coche }, { onError: (e) => feedback.announce(refusal(e)) })}
        className={`grid h-[18px] w-[18px] flex-none place-items-center rounded-[5px] border-[1.5px] ${coche ? "border-vert-action bg-vert-action text-white" : "border-encre/30 bg-white"} ${focus}`}
      >
        {coche && (
          <svg width="12" height="12" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="3.5" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
            <path d="m5 12 5 5 9-10" />
          </svg>
        )}
      </button>
      <span className={`min-w-0 flex-1 text-sm ${coche ? "text-texte-discret line-through decoration-encre/30" : "text-encre"}`}>
        {a.body}
        {rangee && <span className="mt-0.5 block text-xs font-bold text-ton-succes sm:hidden">Rangée dans {rangee}</span>}
      </span>
      {rangee && <span className="hidden max-w-[40%] flex-none truncate rounded-full bg-tuile-pousse px-2 py-0.5 text-xs font-bold text-ton-succes sm:inline" title={`Rangée dans ${rangee}`}>Rangée dans {rangee}</span>}
      {!a.no_access && (
        <span className="flex flex-none items-center gap-1 opacity-100 [@media(pointer:fine)]:opacity-0 [@media(pointer:fine)]:group-focus-within:opacity-100 [@media(pointer:fine)]:group-hover:opacity-100">
          {rangeable && (
            <button type="button" onClick={() => setMode(mode === "ranger" ? "lire" : "ranger")} aria-expanded={mode === "ranger"} aria-label={`Ranger « ${a.body} »`} title="Ranger dans une liste" className={`${icone} bg-tuile-pousse text-ton-succes hover:bg-bourgeon`}>
              <IconeRanger />
            </button>
          )}
          <button type="button" onClick={() => setMode("modifier")} aria-label={`Modifier « ${a.body} »`} title="Modifier" className={`${icone} text-texte-discret hover:bg-tuile-lavande hover:text-prune`}>
            <svg width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
              <path d="M4 20h4L19 9l-4-4L4 16zM13.5 6.5l4 4" />
            </svg>
          </button>
          <button type="button" onClick={() => setMode("supprimer")} aria-label={`Supprimer « ${a.body} »`} title="Supprimer" className={`${icone} text-texte-discret hover:bg-tuile-rose hover:text-ton-erreur`}>
            <svg width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
              <path d="M4 7h16M9 7V4h6v3M6 7l1 13h10l1-13" />
            </svg>
          </button>
        </span>
      )}
      {a.assignees.length > 0 && (
        <span className="flex-none" title={a.assignees.join(", ")}>
          <Visages names={a.assignees} max={3} size={26} />
        </span>
      )}
      {mode === "ranger" && <MenuRanger m={m} a={a} feedback={feedback} onFin={() => setMode("lire")} />}
    </li>
  );
}
