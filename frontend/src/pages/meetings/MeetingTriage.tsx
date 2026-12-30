import { useRef, useState } from "react";
import { Link } from "react-router";
import { ApiError } from "../../api/client";
import { useCarry, useCarryAll, useSortTask, type MeetingPage, type OpenTask } from "../../api/meetings";
import { Button } from "../../ui/Button";
import { SearchSelect } from "../../ui/SearchSelect";
import { card as cardClass, focus } from "../academy/AcademyLayout";
import { sectionTitle as sectionTitleClass, refusal, useRefocus, type Feedback } from "./Common";

// The tasks still open from EVERY earlier edition of this meeting (Michael,
// 2026-12-24), to sort when it opens: done, kept, handed over, dropped. Person
// by person, the oldest first, each with the day it was noted. What has just
// been sorted stays in place with its answer, so that a slip is undone on the
// spot; at the next visit only what is left to sort is listed.

const VISIBLE = 6;

type Sorted = { what: "done" | "kept" | "dropped"; to?: string };

const ANSWER: Record<Sorted["what"], string> = { done: "Faite", kept: "Gardée", dropped: "Abandonnée" };

const gesture = `inline-flex min-h-11 flex-auto items-center justify-center whitespace-nowrap rounded-full border border-encre/15 bg-white px-2 text-secondaire font-bold hover:bg-canevas aria-disabled:cursor-wait aria-disabled:opacity-60 sm:px-3 md:min-h-8 md:flex-none ${focus}`;

function sortRefusal(error: unknown): string {
  const code = error instanceof ApiError ? error.code : null;
  if (code === "not_previous_edition") return "Cette tâche ne vient pas d'une édition précédente : la page vient d'être relue.";
  if (code === "already_settled") return "Cette tâche a été soldée entre-temps : la page vient d'être relue.";
  return refusal(error);
}

export const tasksToSort = (m: MeetingPage) => (m.last_time?.open_tasks ?? []).filter((t) => !t.kept).length;

// `whole`: every task at once (the window opened from the running view).
export function MeetingTriage({ m, feedback, whole = false }: { m: MeetingPage; feedback: Feedback; whole?: boolean }) {
  const recap = m.last_time;
  const [sorted, setSorted] = useState<Map<number, Sorted>>(new Map());
  const [all, setAll] = useState(whole);
  const carryAll = useCarryAll(m.id);
  const refocus = useRefocus();
  // Every task seen since the page opened, in the order it came: a sorted one
  // leaves the server's list, not the reader's place.
  const seen = useRef(new Map<number, OpenTask>());
  for (const t of recap?.open_tasks ?? []) seen.current.set(t.id, t);
  if (!recap) return null;

  const open = new Map(recap.open_tasks.map((t) => [t.id, t]));
  const rows = [...seen.current.values()].filter((t) => sorted.has(t.id) || (open.has(t.id) && !open.get(t.id)!.kept));
  if (rows.length === 0) return null;

  const mark = (id: number, s: Sorted | null) =>
    setSorted((before) => {
      const next = new Map(before);
      if (s) next.set(id, s);
      else next.delete(id);
      return next;
    });

  const left = rows.filter((t) => !sorted.has(t.id));
  const shown = all ? rows : rows.slice(0, VISIBLE);
  const groups: { key: string; name: string | null; tasks: OpenTask[] }[] = [];
  for (const t of shown) {
    const name = t.assignees.join(", ") || null;
    const group = groups.find((g) => g.key === (name ?? ""));
    if (group) group.tasks.push(t);
    else groups.push({ key: name ?? "", name, tasks: [t] });
  }

  const keepAll = () => {
    if (carryAll.isPending) return;
    carryAll.mutate(undefined, {
      onSuccess: (r) => {
        left.forEach((t) => mark(t.id, { what: "kept" }));
        const n = r.meeting_actions.length;
        feedback.announce(n > 1 ? `${n} tâches rejoignent celles de cette réunion.` : n === 1 ? "Une tâche rejoint celles de cette réunion." : "Tout était déjà gardé.");
        refocus("triage-title");
      },
      onError: (e) => feedback.refuse(sortRefusal(e)),
    });
  };

  return (
    <section aria-labelledby="meeting-triage" className={`${cardClass} carte-page flex flex-col gap-4 p-5`} data-testid="meeting-triage">
      <div className="flex flex-wrap items-start justify-between gap-x-4 gap-y-3">
        <div className="min-w-0 flex-1 basis-64">
          <h2 id="meeting-triage" data-focus="triage-title" tabIndex={-1} className={`${sectionTitleClass} outline-none`}>
            Tâches encore ouvertes
            {left.length > 0 && <span className="font-bold text-texte-discret"> · {left.length} à trier</span>}
          </h2>
          <p className="m-0 mt-1 text-secondaire text-texte-discret">
            {left.length > 0
              ? `Tout ce qui reste des réunions précédentes${recap.can_carry ? ". Ce que tu gardes rejoint les tâches de cette réunion" : ""}.`
              : "Tout est trié, vous pouvez commencer."}
          </p>
        </div>
        {recap.can_carry && left.length > 1 && (
          <Button onClick={keepAll} aria-disabled={carryAll.isPending || undefined}>
            {carryAll.isPending ? "Un instant…" : "Tout garder"}
          </Button>
        )}
      </div>

      <div className="flex flex-col gap-4">
        {groups.map((g) => (
          <div key={g.key}>
            <h3 className={`m-0 text-secondaire font-black ${g.name ? "text-encre" : "text-texte-discret"} [overflow-wrap:anywhere]`}>{g.name ?? "Sans porteur"}</h3>
            <ul className="m-0 mt-1 list-none divide-y divide-encre/7 p-0">
              {g.tasks.map((t) => (
                <Row key={t.id} m={m} t={t} answer={sorted.get(t.id) ?? null} mark={mark} feedback={feedback} />
              ))}
            </ul>
          </div>
        ))}
      </div>

      {!all && rows.length > VISIBLE && (
        <button
          type="button"
          onClick={() => {
            setAll(true);
            refocus(`triage-${rows[VISIBLE]?.id}`);
          }}
          className={`inline-flex min-h-11 items-center self-start font-bold text-prune underline ${focus}`}
        >
          {rows.length - VISIBLE > 1 ? `Voir les ${rows.length - VISIBLE} autres tâches` : "Voir l'autre tâche"}
        </button>
      )}
    </section>
  );
}

function Row({ m, t, answer, mark, feedback }: { m: MeetingPage; t: OpenTask; answer: Sorted | null; mark: (id: number, s: Sorted | null) => void; feedback: Feedback }) {
  const carry = useCarry(m.id);
  const sort = useSortTask(m.id);
  const refocus = useRefocus();
  const [handing, setHanding] = useState(false);
  const busy = carry.isPending || sort.isPending;
  const onError = (e: unknown) => feedback.refuse(sortRefusal(e));
  const settled = (s: Sorted, text: string) => () => {
    mark(t.id, s);
    setHanding(false);
    feedback.announce(text);
    refocus(`triage-${t.id}`);
  };

  const keep = () => !busy && carry.mutate({ actionId: t.id }, { onSuccess: settled({ what: "kept" }, `« ${t.body} » rejoint les tâches de cette réunion.`), onError });
  const hand = (value: string) => {
    const person = m.people.find((p) => String(p.id) === value);
    if (!person || busy) return;
    carry.mutate(
      { actionId: t.id, assigneeId: person.id },
      { onSuccess: settled({ what: "kept", to: person.name }, `« ${t.body} » est confiée à ${person.name} et rejoint les tâches de cette réunion.`), onError },
    );
  };
  const finish = () => !busy && sort.mutate({ actionId: t.id, gesture: "settle" }, { onSuccess: settled({ what: "done" }, `« ${t.body} » est faite.`), onError });
  const drop = () =>
    !busy && sort.mutate({ actionId: t.id, gesture: "abandon" }, { onSuccess: settled({ what: "dropped" }, `« ${t.body} » est abandonnée : la tâche part à la corbeille.`), onError });
  const undo = () => {
    if (busy || !answer || answer.what === "kept") return;
    sort.mutate(
      { actionId: t.id, gesture: answer.what === "done" ? "settle" : "abandon", undo: true },
      {
        onSuccess: () => {
          mark(t.id, null);
          feedback.announce(`« ${t.body} » est de nouveau à trier.`);
          refocus(`triage-${t.id}`);
        },
        onError,
      },
    );
  };

  const named = <span className="sr-only">« {t.body} »</span>;
  return (
    <li className="flex flex-col gap-2 py-2.5 md:flex-row md:items-center md:justify-between md:gap-4" data-testid="triage-row">
      <div data-focus={`triage-${t.id}`} tabIndex={-1} className="min-w-0 flex-1 outline-none">
        <p className={`m-0 break-words ${answer && answer.what !== "kept" ? "text-texte-discret line-through" : "text-encre"}`}>{t.body}</p>
        <p className="m-0 text-secondaire text-texte-discret">
          <Link to={t.since.url.replace(/^\/app/, "")} className={`underline decoration-encre/25 underline-offset-2 hover:text-encre ${focus}`}>
            {t.since.label}
          </Link>
          {t.age_label && ` · ${t.age_label}`}
        </p>
      </div>
      {answer ? (
        <p className="m-0 flex min-h-11 flex-none items-center gap-3 text-secondaire md:min-h-8">
          <span className={`font-bold ${answer.what === "dropped" ? "text-texte-discret" : "text-ton-succes"}`}>
            {answer.what !== "dropped" && <span aria-hidden="true">✓ </span>}
            {answer.to ? `Confiée à ${answer.to}` : ANSWER[answer.what]}
          </span>
          {answer.what !== "kept" && (
            <button type="button" onClick={undo} aria-disabled={busy || undefined} className={`inline-flex min-h-11 items-center font-bold text-prune underline md:min-h-8 ${focus}`}>
              Annuler {named}
            </button>
          )}
        </p>
      ) : handing ? (
        <div className="flex flex-none items-center gap-3 md:w-80">
          <SearchSelect
            className="flex-1"
            inputId={`triage-person-${t.id}`}
            etiquette={`Confier « ${t.body} » à`}
            options={[{ valeur: "", libelle: "Choisir une personne" }, ...m.people.map((p) => ({ valeur: String(p.id), libelle: p.name }))]}
            valeur=""
            onChoose={hand}
          />
          <button
            type="button"
            onClick={() => {
              setHanding(false);
              refocus(`triage-${t.id}`);
            }}
            className={`inline-flex min-h-11 items-center text-secondaire font-bold text-texte-discret underline md:min-h-8 ${focus}`}
          >
            Annuler
          </button>
        </div>
      ) : (
        m.last_time?.can_carry && (
          <div className="flex flex-none gap-1.5" role="group" aria-label={`Trier « ${t.body} »`}>
            <button type="button" onClick={finish} aria-disabled={busy || undefined} className={`${gesture} text-encre`}>
              Faite {named}
            </button>
            <button type="button" onClick={keep} aria-disabled={busy || undefined} className={`${gesture} text-encre`}>
              Garder {named}
            </button>
            <button
              type="button"
              onClick={() => {
                setHanding(true);
                window.setTimeout(() => document.getElementById(`triage-person-${t.id}`)?.focus(), 0);
              }}
              className={`${gesture} text-encre`}
            >
              Confier {named}
            </button>
            <button type="button" onClick={drop} aria-disabled={busy || undefined} className={`${gesture} text-texte-discret`}>
              Abandonner {named}
            </button>
          </div>
        )
      )}
    </li>
  );
}
