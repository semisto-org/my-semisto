import { useEffect, useId, useRef, useState } from "react";
import {
  useAddSubtask,
  useCheckSubtask,
  useCorrectSubtask,
  useOrderSubtasks,
  useRemoveSubtask,
  type CardPage,
  type Subtask,
} from "../../api/projectCardTable";
import { useAlertText } from "../../lib/announce";
import { completingClasses, useTaskCheckOff } from "../../lib/taskCompletion";
import { PeopleChoice } from "../academy/Settings";
import { field as fieldClass, subtle as subtleClass, longDueDate, label as labelClass, main as mainClass, refusal, secondary as secondaryClass, useFocusAfter } from "./cards";

// Les sous-tâches d'une carte (v1 cards/show + subtasks) : cocher, ajouter avec
// échéance et personnes, corriger en place (titre, échéance, personnes avec
// recherche), réordonner au clavier (Monter / Descendre, l'ordre est écrit
// d'un coup) et retirer. Tout passe par les portes existantes : POST
// /recordings/:id/subtasks, PATCH /todos/:id, PATCH .../subtasks/reorder.

export type CtxSubtasks = {
  page: CardPage;
  projetId: string;
  writable: boolean;
  hubId: number;
  announce: (t: string) => void;
};

// Les personnes du projet ; une personne déjà assignée mais sortie du projet
// reste proposée : enregistrer ne la retire pas en silence.
function proposable(page: CardPage) {
  const offertes = page.personnes.flatMap((p) => (p.id ? [{ id: p.id, nom: p.name }] : []));
  const outputs = page.sous_taches
    .flatMap((s) => s.assignees)
    .filter((p) => p.id && !offertes.some((q) => q.id === p.id))
    .map((p) => ({ id: p.id!, nom: p.name }));
  return [...offertes, ...outputs.filter((p, i) => outputs.findIndex((q) => q.id === p.id) === i)];
}

const idsOf = (s: Subtask) => s.assignees.flatMap((p) => (p.id ? [p.id] : []));

export function Subtasks({ ctx }: { ctx: CtxSubtasks }) {
  const { sous_taches: under, carte: card } = ctx.page;
  const add = useAddSubtask(ctx.projetId);
  const check = useCheckSubtask(ctx.projetId);
  const remove = useRemoveSubtask(ctx.projetId);
  const order = useOrderSubtasks(ctx.projetId);
  const [title, setTitle] = useState("");
  const [dueDate, setDueDate] = useState("");
  const [chosen, setChosen] = useState<number[]>([]);
  const [openChoice, setOpenChoice] = useState(false);
  const [editing, setEditing] = useState<number | null>(null);
  const [error, setError, key] = useAlertText();
  const fieldRef = useRef<HTMLInputElement>(null);
  const after = useFocusAfter();
  const id = useId();
  const done = under.filter((s) => s.completed).length;
  const offertes = proposable(ctx.page);

  const move = (i: number, delta: -1 | 1) => {
    const j = i + delta;
    const s = under[i]!;
    if (j < 0 || j >= under.length || order.isPending) return;
    setError(null);
    const ids = under.map((x) => x.id);
    [ids[i], ids[j]] = [ids[j]!, ids[i]!];
    order.mutate(
      { hubId: ctx.hubId, carteId: card.id, ids },
      {
        onSuccess: () => {
          ctx.announce(`Sous-tâche « ${s.title} » déplacée : position ${j + 1} sur ${under.length}.`);
          after(() => document.getElementById(`${id}-${delta < 0 ? "monter" : "descendre"}-${s.id}`));
        },
        onError: (e) => {
          setError(refusal(e, "La sous-tâche n'a pas pu être déplacée."));
          after(() => document.getElementById(`${id}-${delta < 0 ? "monter" : "descendre"}-${s.id}`));
        },
      },
    );
  };

  return (
    <section aria-labelledby={`${id}-t`} className="mt-6">
      <h2 id={`${id}-t`} className="m-0 text-base font-bold text-encre">
        Sous-tâches{" "}
        {under.length > 0 && (
          <span className="text-sm font-normal text-encre-douce">
            ({done}/{under.length})
          </span>
        )}
      </h2>
      {under.length === 0 && <p className="m-0 mt-2 text-sm text-encre-douce">Aucune sous-tâche.</p>}
      <ul className="m-0 mt-2 flex list-none flex-col p-0">
        {under.map((s, i) => (
          <li key={s.id} className="flex flex-wrap items-center gap-x-2">
            {editing === s.id ? (
              <SubtaskEditing
                s={s}
                ctx={ctx}
                offertes={offertes}
                onClose={() => {
                  setEditing(null);
                  after(() => document.getElementById(`${id}-modifier-${s.id}`));
                }}
              />
            ) : (
              <SubtaskRow
                s={s}
                i={i}
                total={under.length}
                ctx={ctx}
                id={id}
                checkPending={check.isPending}
                orderPending={order.isPending}
                onCheck={(completed, onDone, onError) => {
                  if (check.isPending) return;
                  check.mutate(
                    { hubId: ctx.hubId, id: s.id, completed },
                    {
                      onSuccess: () => {
                        onDone();
                        ctx.announce(completed ? `Sous-tâche « ${s.title} » faite.` : `Sous-tâche « ${s.title} » rouverte.`);
                      },
                      onError: (e) => {
                        setError(refusal(e, "La sous-tâche n'a pas pu être cochée."));
                        onError();
                      },
                    },
                  );
                }}
                onEdit={() => (setError(null), setEditing(s.id))}
                onMoveUp={() => move(i, -1)}
                onMoveDown={() => move(i, 1)}
                onRemove={() =>
                  remove.mutate(
                    { hubId: ctx.hubId, carteId: card.id, id: s.id },
                    {
                      onSuccess: () => {
                        ctx.announce(`Sous-tâche « ${s.title} » retirée.`);
                        after(() => fieldRef.current);
                      },
                      onError: (e) => setError(refusal(e, "La sous-tâche n'a pas pu être retirée.")),
                    },
                  )
                }
              />
            )}
          </li>
        ))}
      </ul>
      {ctx.writable && (
        <form
          noValidate
          onSubmit={(e) => {
            e.preventDefault();
            if (add.isPending) return;
            if (!title.trim()) {
              setError("Donne un titre à la sous-tâche.");
              fieldRef.current?.focus();
              return;
            }
            setError(null);
            const added = title.trim();
            add.mutate(
              { hubId: ctx.hubId, carteId: card.id, title: added, due_on: dueDate, assignee_ids: chosen },
              {
                onSuccess: () => {
                  ctx.announce(`Sous-tâche « ${added} » ajoutée.`);
                  setTitle("");
                  setDueDate("");
                  setChosen([]);
                  setOpenChoice(false);
                  fieldRef.current?.focus();
                },
                onError: (er) => setError(refusal(er, "La sous-tâche n'a pas pu être ajoutée.")),
              },
            );
          }}
          className="mt-2 flex flex-col gap-2"
        >
          <div className="flex flex-wrap items-end gap-2">
            <div className="flex min-w-48 flex-1 flex-col gap-1">
              <label htmlFor={`${id}-nouvelle`} className={labelClass}>
                Ajouter une sous-tâche
              </label>
              <input
                id={`${id}-nouvelle`}
                ref={fieldRef}
                value={title}
                onChange={(e) => setTitle(e.target.value)}
                aria-invalid={error ? true : undefined}
                aria-describedby={error ? `${id}-erreur` : undefined}
                className={fieldClass}
              />
            </div>
            <label className="flex flex-col gap-1">
              <span className={labelClass}>Échéance de la nouvelle sous-tâche</span>
              <input type="date" value={dueDate} onChange={(e) => setDueDate(e.target.value)} className={`${fieldClass} w-auto`} />
            </label>
            <button type="submit" aria-disabled={add.isPending || undefined} className={secondaryClass}>
              Ajouter
            </button>
          </div>
          <div className="flex flex-wrap items-center gap-2">
            <button type="button" aria-expanded={openChoice} onClick={() => setOpenChoice((o) => !o)} className={subtleClass}>
              {chosen.length > 0 ? `Personnes de la nouvelle sous-tâche (${chosen.length})` : "Assigner la nouvelle sous-tâche"}
            </button>
          </div>
          {openChoice && (
            <PeopleChoice
              titre="Personnes de la nouvelle sous-tâche"
              textHelp="Facultatif. Les personnes du projet : chacune retrouve la sous-tâche dans « Mes tâches »."
              proposable={offertes}
              chosen={chosen}
              onChange={setChosen}
            />
          )}
        </form>
      )}
      {error && (
        <p id={`${id}-erreur`} key={key} role="alert" className="m-0 mt-2 text-sm font-bold text-alerte">
          {error}
        </p>
      )}
    </section>
  );
}

function SubtaskRow({
  s,
  i,
  total,
  ctx,
  id,
  checkPending,
  orderPending,
  onCheck,
  onEdit,
  onMoveUp,
  onMoveDown,
  onRemove,
}: {
  s: Subtask;
  i: number;
  total: number;
  ctx: CtxSubtasks;
  id: string;
  checkPending: boolean;
  orderPending: boolean;
  onCheck: (completed: boolean, onDone: () => void, onError: () => void) => void;
  onEdit: () => void;
  onMoveUp: () => void;
  onMoveDown: () => void;
  onRemove: () => void;
}) {
  const { completing, begin, cancel } = useTaskCheckOff();
  const flourish = completingClasses(completing, false);
  const done = s.completed || completing;
  const tick = () => {
    if (checkPending || completing) return;
    if (s.completed) {
      onCheck(false, cancel, cancel);
      return;
    }
    begin(() => onCheck(true, cancel, cancel));
  };
  return (
    <>
      {ctx.writable ? (
        <label className={`inline-flex min-h-11 items-center gap-2 text-[15px] ${done ? "text-texte-discret line-through" : "text-encre"} ${flourish.row}`}>
          <input type="checkbox" checked={done} disabled={checkPending || completing} onChange={tick} className={`h-5 w-5 ${flourish.box}`} />
          <span className={flourish.title}>{s.title}</span>
        </label>
      ) : (
        <span className={`inline-flex min-h-11 items-center text-[15px] ${s.completed ? "text-texte-discret line-through" : "text-encre"}`}>
          <span aria-hidden="true">{s.completed ? "☑ " : "☐ "}</span>
          {s.title}
          <span className="sr-only">{s.completed ? " (faite)" : " (à faire)"}</span>
        </span>
      )}
      {s.due_on && <span className="text-sm text-encre-douce">{longDueDate(s.due_on)}</span>}
      {s.assignees.length > 0 && <span className="text-sm text-encre-douce">{s.assignees.map((p) => p.name).join(", ")}</span>}
      {ctx.writable && (
        <>
          <button type="button" id={`${id}-modifier-${s.id}`} onClick={onEdit} className={subtleClass}>
            Modifier <span className="sr-only">la sous-tâche {s.title}</span>
          </button>
          <button type="button" id={`${id}-monter-${s.id}`} aria-disabled={i === 0 || orderPending || undefined} onClick={onMoveUp} className={subtleClass}>
            Monter <span className="sr-only">la sous-tâche {s.title}</span>
          </button>
          <button
            type="button"
            id={`${id}-descendre-${s.id}`}
            aria-disabled={i === total - 1 || orderPending || undefined}
            onClick={onMoveDown}
            className={subtleClass}
          >
            Descendre <span className="sr-only">la sous-tâche {s.title}</span>
          </button>
          <button type="button" onClick={onRemove} className={subtleClass}>
            Retirer <span className="sr-only">la sous-tâche {s.title}</span>
          </button>
        </>
      )}
    </>
  );
}

// Corriger une sous-tâche sans quitter la carte : titre, échéance, personnes.
function SubtaskEditing({
  s,
  ctx,
  offertes,
  onClose,
}: {
  s: Subtask;
  ctx: CtxSubtasks;
  offertes: { id: number; nom: string }[];
  onClose: () => void;
}) {
  const correct = useCorrectSubtask(ctx.projetId);
  const [title, setTitle] = useState(s.title);
  const [dueDate, setDueDate] = useState(s.due_on ?? "");
  const [chosen, setChosen] = useState<number[]>(idsOf(s));
  const [error, setError, key] = useAlertText();
  const fieldRef = useRef<HTMLInputElement>(null);
  const id = useId();
  useEffect(() => fieldRef.current?.focus(), []);

  return (
    <form
      noValidate
      aria-label={`Modifier la sous-tâche « ${s.title} »`}
      onKeyDown={(e) => e.key === "Escape" && (e.preventDefault(), onClose())}
      onSubmit={(e) => {
        e.preventDefault();
        if (correct.isPending) return;
        if (!title.trim()) {
          setError("Le titre ne peut pas être vide.");
          fieldRef.current?.focus();
          return;
        }
        setError(null);
        correct.mutate(
          { hubId: ctx.hubId, id: s.id, title: title.trim(), due_on: dueDate, assignee_ids: chosen },
          {
            onSuccess: () => {
              ctx.announce(`Sous-tâche « ${title.trim()} » enregistrée.`);
              onClose();
            },
            onError: (er) => {
              setError(refusal(er, "La sous-tâche n'a pas pu être enregistrée."));
              fieldRef.current?.focus();
            },
          },
        );
      }}
      className="my-2 flex w-full flex-col gap-2 rounded-xl border border-encre/10 bg-fond-vide/50 p-3"
    >
      <div className="flex flex-wrap items-end gap-2">
        <div className="flex min-w-48 flex-1 flex-col gap-1">
          <label htmlFor={`${id}-titre`} className={labelClass}>
            Titre de la sous-tâche
          </label>
          <input
            id={`${id}-titre`}
            ref={fieldRef}
            value={title}
            onChange={(e) => setTitle(e.target.value)}
            aria-invalid={error ? true : undefined}
            aria-describedby={error ? `${id}-erreur` : undefined}
            className={fieldClass}
          />
        </div>
        <label className="flex flex-col gap-1">
          <span className={labelClass}>Échéance de la sous-tâche</span>
          <input type="date" value={dueDate} onChange={(e) => setDueDate(e.target.value)} className={`${fieldClass} w-auto`} />
        </label>
      </div>
      <PeopleChoice
        titre="Personnes de la sous-tâche"
        textHelp="Les personnes du projet. Chacune retrouve la sous-tâche dans « Mes tâches »."
        proposable={offertes}
        chosen={chosen}
        onChange={setChosen}
      />
      {error && (
        <p id={`${id}-erreur`} key={key} role="alert" className="m-0 text-sm font-bold text-alerte">
          {error}
        </p>
      )}
      <div className="flex flex-wrap gap-2">
        <button type="submit" aria-disabled={correct.isPending || undefined} className={mainClass}>
          {correct.isPending ? "Enregistrement…" : "Enregistrer la sous-tâche"}
        </button>
        <button type="button" onClick={onClose} className={secondaryClass}>
          Annuler
        </button>
      </div>
    </form>
  );
}
