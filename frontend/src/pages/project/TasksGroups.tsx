import { useEffect, useId, useState, type FormEvent } from "react";
import { usePromoteGroup, useTransformInGroup, type ProjectTask } from "../../api/projectTodoset";
import { useUpdateTodo } from "../../api/projectTodo";
import { SearchableList } from "../../ui/SearchableList";
import { PeopleChoice } from "../academy/Settings";

// Les gestes qui changent la nature d'un conteneur de tâches (une liste devient
// un groupe d'une autre liste, un groupe devient une liste) et l'assignation
// d'une tâche depuis sa ligne, sans ouvrir sa page.

const buttonClass =
  "inline-flex min-h-11 items-center justify-center rounded-full px-4 text-bouton font-bold focus-visible:outline-2 focus-visible:outline-prune md:min-h-9";
const mainClass = `${buttonClass} bg-vert-action text-white aria-disabled:cursor-wait aria-disabled:opacity-70`;
const secondaryClass = `${buttonClass} border border-encre/14 bg-white text-encre`;
const panelClass = "my-2 flex flex-col gap-3 rounded-xl border border-encre/10 bg-canevas/60 p-3";

const onEscape = (close: () => void) => (e: React.KeyboardEvent) => {
  if (e.key === "Escape" && !e.defaultPrevented) {
    e.preventDefault();
    close();
  }
};

// « Transformer en groupe d'une autre liste » : la liste rejoint la liste choisie
// comme groupe, avec ses tâches et ses commentaires.
export function TransformInGroup({
  liste: list,
  autres: other,
  withDescription,
  hubId,
  projetId: projectId,
  announce,
  onClose,
  onDone,
}: {
  liste: { id: number; title: string };
  autres: { id: number; title: string }[];
  withDescription: boolean;
  hubId: number;
  projetId: string;
  announce: (message: string) => void;
  onClose: () => void;
  onDone?: (targetId: number) => void;
}) {
  const id = useId();
  const transform = useTransformInGroup(projectId);
  const [choice, setChoice] = useState("");
  const [error, setError] = useState<string | null>(null);
  const options = [{ valeur: "", libelle: "Choisis une liste" }, ...other.map((l) => ({ valeur: String(l.id), libelle: l.title }))];
  useEffect(() => {
    document.getElementById(`${id}-champ`)?.focus();
  }, [id]);
  const send = (e: FormEvent) => {
    e.preventDefault();
    if (transform.isPending) return;
    if (!choice) return setError("Choisis la liste qui va accueillir ce groupe.");
    const target = other.find((l) => String(l.id) === choice)!;
    setError(null);
    transform.mutate(
      { listeId: list.id, cibleId: target.id, hubId },
      {
        onSuccess: () => {
          announce(`« ${list.title} » est maintenant un groupe de la liste « ${target.title} ».`);
          if (onDone) onDone(target.id);
          else onClose();
        },
        onError: () => setError("La liste n'a pas pu devenir un groupe. Rien n'a été modifié."),
      },
    );
  };
  return (
    <form noValidate onSubmit={send} onKeyDown={onEscape(onClose)} aria-label={`Transformer la liste « ${list.title} » en groupe d'une autre liste`} className={panelClass}>
      {other.length === 0 ? (
        <p className="m-0 text-encre-douce">Il n'y a aucune autre liste dans ces tâches.</p>
      ) : (
        <>
          <SearchableList
            etiquette="Devenir un groupe de la liste"
            visibleLabel="text-sm font-bold text-encre"
            options={options}
            valeur={choice}
            onChoose={(v) => {
              setChoice(v);
              setError(null);
            }}
            inputId={`${id}-champ`}
            invalid={error ? true : undefined}
            describedBy={`${id}-aide${error ? ` ${id}-erreur` : ""}`}
            className="sm:max-w-md"
            compact
          />
          <p id={`${id}-aide`} className="m-0 text-sm text-encre-douce">
            Ses tâches, accomplies comprises, et ses commentaires la suivent. Si elle a des groupes, ils deviennent des groupes de la liste choisie.
            {withDescription && " Sa description, elle, ne sera pas gardée : un groupe n'a qu'un nom."}
          </p>
        </>
      )}
      {error && (
        <p id={`${id}-erreur`} role="alert" className="m-0 text-sm font-bold text-alerte">
          {error}
        </p>
      )}
      <div className="flex flex-wrap gap-2">
        {other.length > 0 && (
          <button type="submit" aria-disabled={transform.isPending || undefined} className={mainClass}>
            {transform.isPending ? "Transformation…" : "Transformer en groupe"}
          </button>
        )}
        <button type="button" onClick={onClose} className={secondaryClass}>
          Annuler
        </button>
      </div>
    </form>
  );
}

// « Transformer en liste » : le groupe devient une liste à part entière, au pied des listes.
export function usePromote(projectId: string, hubId: number, announce: (message: string) => void) {
  const promote = usePromoteGroup(projectId);
  return {
    inProgress: promote.isPending,
    launch: (group: { id: number; title: string }, after?: () => void) => {
      if (promote.isPending) return;
      promote.mutate(
        { groupeId: group.id, hubId },
        {
          onSuccess: () => {
            announce(`Le groupe « ${group.title} » est maintenant une liste.`);
            after?.();
          },
          onError: () => announce(`Le groupe « ${group.title} » n'a pas pu devenir une liste.`),
        },
      );
    },
  };
}

// Assigner depuis la ligne : les personnes de l'espace, cherchables, puis « Enregistrer ».
export function AssignTask({
  t,
  personnes: people,
  hubId,
  projetId: projectId,
  announce,
  onClose,
}: {
  t: ProjectTask;
  personnes: { id: number; name: string }[];
  hubId: number;
  projetId: string;
  announce: (message: string) => void;
  onClose: () => void;
}) {
  const id = useId();
  const save = useUpdateTodo(projectId, t.id);
  const [chosen, setChosen] = useState<number[]>(t.assignees.map((a) => a.id));
  const [error, setError] = useState<string | null>(null);
  // Quelqu'un d'assigné qui n'est plus proposé reste dans la liste : enregistrer ne le retire pas en silence.
  const proposable = [...people, ...t.assignees.filter((a) => !people.some((p) => p.id === a.id))].map((p) => ({ id: p.id, nom: p.name }));
  useEffect(() => {
    document.getElementById(id)?.querySelector<HTMLInputElement>("input")?.focus();
  }, [id]);
  const send = (e: FormEvent) => {
    e.preventDefault();
    if (save.isPending) return;
    setError(null);
    save.mutate(
      { hubId, fields: { assignee_ids: chosen } },
      {
        onSuccess: () => {
          const names = proposable.filter((p) => chosen.includes(p.id)).map((p) => p.nom);
          announce(names.length ? `« ${t.title} » est assignée à ${names.join(", ")}.` : `« ${t.title} » n'est plus assignée à personne.`);
          onClose();
        },
        onError: () => setError("L'assignation n'a pas pu être enregistrée."),
      },
    );
  };
  return (
    <form id={id} noValidate onSubmit={send} onKeyDown={onEscape(onClose)} aria-label={`Assigner « ${t.title} »`} className={panelClass}>
      <PeopleChoice
        titre="Assignée à"
        textHelp="Tape un nom pour chercher. Chaque personne assignée est prévenue."
        proposable={proposable}
        chosen={chosen}
        onChange={setChosen}
      />
      {error && (
        <p role="alert" className="m-0 text-sm font-bold text-alerte">
          {error}
        </p>
      )}
      <div className="flex flex-wrap gap-2">
        <button type="submit" aria-disabled={save.isPending || undefined} className={mainClass}>
          {save.isPending ? "Enregistrement…" : "Enregistrer"}
        </button>
        <button type="button" onClick={onClose} className={secondaryClass}>
          Annuler
        </button>
      </div>
    </form>
  );
}
