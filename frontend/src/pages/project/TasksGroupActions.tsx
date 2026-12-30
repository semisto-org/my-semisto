import { useId, useMemo, useRef, useState } from "react";
import { ApiError } from "../../api/client";
import { minutes, useGroupAction, type GroupAction, type TodosetProject } from "../../api/projectTodoset";
import { ConfirmationOnline } from "../../ui/InlineConfirmation";
import { SearchableList } from "../../ui/SearchableList";
import { field as fieldClass, focus } from "./editing";

// Les gestes GROUPÉS de l'outil Tâches (v1 #791) : on coche des tâches, à travers
// les listes de la page, et la barre propose d'assigner, poser ou décaler une
// échéance, déplacer, archiver ou mettre à la corbeille d'un coup. Chaque geste
// appelle POST /todosets/:id/todos/bulk, qui rejoue les mêmes règles que le geste
// unitaire ; la barre ne décide de rien.

const smallClass = `inline-flex min-h-11 items-center justify-center rounded-full border border-encre/20 bg-white px-3 text-sm font-bold text-encre hover:bg-survol-liste aria-disabled:opacity-60 ${focus}`;

const errorMessage = (e: unknown): string => {
  if (e instanceof ApiError) {
    if (e.code === "read_only_project") return "Tu lis ce projet sans pouvoir y écrire.";
    if (e.code === "empty_selection") return "Ces tâches ne sont plus là. Recharge la page puis réessaie.";
    if (e.code === "not_project_members") return "Cette personne ne voit pas le projet : elle ne peut pas recevoir les tâches.";
    if (e.code === "confirmation_required") return "Mettre des tâches à la corbeille demande une confirmation.";
  }
  return "Le geste n'a pas pu être appliqué. Rien n'a été modifié.";
};

const number = (n: number) => (n > 1 ? `${n} tâches sélectionnées` : `${n} tâche sélectionnée`);

export function GroupedBar({
  ids,
  todoset,
  hubId,
  projetId: projectId,
  announce,
  onEmpty,
  apres: after,
}: {
  ids: number[];
  todoset: TodosetProject;
  hubId: number;
  projetId: string;
  announce: (message: string) => void;
  onEmpty: () => void;
  // Où poser le focus quand la barre disparaît (la sélection a été vidée).
  apres: () => void;
}) {
  const gesture = useGroupAction(projectId);
  const id = useId();
  const [person, setPerson] = useState("");
  const [dueDate, setDueDate] = useState("");
  const [days, setDays] = useState("7");
  const [target, setTarget] = useState("");
  const [confirm, setConfirm] = useState(false);
  const [error, setError] = useState<string | null>(null);
  // Le champ en faute (sa saisie manque) : il porte `aria-invalid` et `aria-describedby`, et reprend le focus.
  const [inMistake, setInMistake] = useState<"personne" | "echeance" | "jours" | "cible" | null>(null);
  const trashTrigger = useRef<HTMLButtonElement>(null);
  const busy = gesture.isPending;

  const people = useMemo(
    () => [{ valeur: "", libelle: "Choisir une personne" }, ...(todoset.personnes ?? []).map((p) => ({ valeur: String(p.id), libelle: p.name }))],
    [todoset.personnes],
  );
  const targets = useMemo(
    () => [
      { valeur: "", libelle: "Choisir une liste" },
      ...(todoset.cibles ?? []).map((c) => ({ valeur: String(c.id), libelle: c.liste ? `${c.liste} : ${c.title}` : c.title })),
    ],
    [todoset.cibles],
  );

  const launch = (action: GroupAction, extra: { personne?: number; echeance?: string; jours?: number; cible?: number } = {}) => {
    if (busy) return;
    setError(null);
    setInMistake(null);
    gesture.mutate(
      { todosetId: todoset.id, hubId, action, ids, ...extra },
      {
        onSuccess: (r) => {
          const absent = r.absent_assignees ?? [];
          const notify =
            absent.length === 0
              ? ""
              : absent.length === 1
                ? ` ${absent[0]!.name} est absent·e${absent[0]!.back_on ? `, de retour le ${absent[0]!.back_on.slice(8, 10)}/${absent[0]!.back_on.slice(5, 7)}` : ""}.`
                : ` ${absent.map((a) => a.name).join(", ")} sont absent·es.`;
          announce(`${minutes(action, r.count)}${notify}`);
          setConfirm(false);
          onEmpty();
          after();
        },
        onError: (e) => {
          const says = errorMessage(e);
          // Le role="alert" de la barre l'annonce : pas de seconde annonce.
          setError(says);
          if (action === "trash") setConfirm(false);
        },
      },
    );
  };

  const errorId = `${id}-erreur`;
  const fieldId = (name: string) => `${id}-${name}`;
  const missing = (field: "personne" | "echeance" | "jours" | "cible", message: string) => {
    setError(message);
    setInMistake(field);
    document.getElementById(fieldId(field))?.focus();
  };
  const linked = (field: "personne" | "echeance" | "jours" | "cible") =>
    inMistake === field && error ? ({ "aria-invalid": true, "aria-describedby": errorId } as const) : {};

  return (
    <section
      aria-label="Gestes sur les tâches sélectionnées"
      data-testid="barre-groupee"
      className="sticky top-2 z-20 flex flex-wrap items-end gap-x-4 gap-y-3 rounded-xl border border-prune/20 bg-tuile-lavande/95 px-3 py-3 shadow-sm backdrop-blur"
    >
      <p role="status" className="m-0 min-h-11 self-center text-sm font-bold text-encre">
        {number(ids.length)}
      </p>

      {people.length > 1 && (
        <div className="flex flex-wrap items-end gap-2">
          <SearchableList etiquette="Assigner à" visibleLabel="text-xs font-bold text-encre-douce" options={people} valeur={person} onChoose={setPerson}
            className="w-56"
            inputId={fieldId("personne")}
            invalid={inMistake === "personne" && !!error}
            describedBy={inMistake === "personne" && error ? errorId : undefined}
          />
          <button
            type="button"
            aria-disabled={busy}
            onClick={() => (person ? launch("assign", { personne: Number(person) }) : missing("personne", "Choisis d'abord une personne à assigner."))}
            className={smallClass}
          >
            Assigner
          </button>
        </div>
      )}

      <div className="flex flex-wrap items-end gap-2">
        <label className="flex flex-col gap-1 text-xs font-bold text-encre-douce">
          Échéance
          <input id={fieldId("echeance")} type="date" value={dueDate} onChange={(e) => setDueDate(e.target.value)} className={`${fieldClass} w-44`} {...linked("echeance")} />
        </label>
        <button
          type="button"
          aria-disabled={busy}
          onClick={() => (dueDate ? launch("due", { echeance: dueDate }) : missing("echeance", "Choisis d'abord une date d'échéance."))}
          className={smallClass}
        >
          Poser l'échéance
        </button>
      </div>

      <div className="flex flex-wrap items-end gap-2">
        <label className="flex flex-col gap-1 text-xs font-bold text-encre-douce">
          Décaler de (jours)
          <input id={fieldId("jours")} type="number" step={1} value={days} onChange={(e) => setDays(e.target.value)} className={`${fieldClass} w-24`} {...linked("jours")} />
        </label>
        <button
          type="button"
          aria-disabled={busy}
          onClick={() => {
            const n = Number.parseInt(days, 10);
            if (!Number.isFinite(n) || n === 0) return missing("jours", "Indique un nombre de jours différent de zéro.");
            launch("shift", { jours: n });
          }}
          className={smallClass}
        >
          Décaler
        </button>
      </div>

      {targets.length > 1 && (
        <div className="flex flex-wrap items-end gap-2">
          <SearchableList etiquette="Déplacer vers" visibleLabel="text-xs font-bold text-encre-douce" options={targets} valeur={target} onChoose={setTarget}
            className="w-64"
            inputId={fieldId("cible")}
            invalid={inMistake === "cible" && !!error}
            describedBy={inMistake === "cible" && error ? errorId : undefined}
          />
          <button
            type="button"
            aria-disabled={busy}
            onClick={() => (target ? launch("move", { cible: Number(target) }) : missing("cible", "Choisis d'abord la liste où ranger ces tâches."))}
            className={smallClass}
          >
            Déplacer
          </button>
        </div>
      )}

      <div className="flex flex-wrap items-end gap-2">
        <button type="button" aria-disabled={busy} onClick={() => launch("archive")} className={smallClass}>
          Archiver
        </button>
        {confirm ? (
          <ConfirmationOnline
            texte="Mettre les tâches sélectionnées à la corbeille ?"
            libelle="Mettre à la corbeille"
            danger
            envoi={busy}
            onConfirm={() => launch("trash")}
            onCancel={() => {
              setConfirm(false);
              window.setTimeout(() => trashTrigger.current?.focus());
            }}
          />
        ) : (
          <button
            ref={trashTrigger}
            type="button"
            aria-disabled={busy}
            aria-expanded={false}
            onClick={() => setConfirm(true)}
            className={smallClass.replace("border border-encre/20", "border-2 border-alerte").replace("text-encre hover:bg-survol-liste", "text-alerte hover:bg-tuile-rose hover:text-ton-erreur")}
          >
            Mettre à la corbeille
          </button>
        )}
      </div>

      <button
        type="button"
        onClick={() => {
          onEmpty();
          after();
        }}
        className={`ml-auto inline-flex min-h-11 items-center px-2 text-sm text-texte-discret underline ${focus}`}
      >
        Tout décocher
      </button>

      {error && (
        <p id={errorId} role="alert" className="m-0 basis-full text-sm font-bold text-alerte">
          {error}
        </p>
      )}
    </section>
  );
}
