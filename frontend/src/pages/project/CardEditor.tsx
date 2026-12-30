import { useEffect, useId, useRef, useState, type FormEvent } from "react";
import { Link, useNavigate, useParams, useSearchParams } from "react-router";
import { ApiError } from "../../api/client";
import { useAddCard, useCardTable, type NewCard } from "../../api/projectCardTable";
import { useAlertText, useAnnouncer } from "../../lib/announce";
import { Failure, initialFailure } from "../../ui/Failure";
import { PeopleChoice } from "../academy/Settings";
import { DocumentEditor, type EditorHandle } from "../messaging/RichEditor";
import { textOf } from "../messaging/rich";
import { button as buttonClass, field as fieldClass, label as labelClass, focus, main as mainClass, refusal, secondary as secondaryClass } from "./cards";

// « Ajouter une carte » : le formulaire de la modale v1 (titre, assignés,
// échéance, notes, sous-tâches), dans une page. « Enregistrer et nouvelle »
// reste sur la page, vide, dans la même colonne.

type SubtaskRow = { cle: number; title: string; due_on: string; assignees: number[] };

export function WriteCard() {
  const { id = "", tableId = "" } = useParams();
  const [params] = useSearchParams();
  const valid = [id, tableId].every((n) => /^[1-9]\d*$/.test(n));
  const query = useCardTable(valid ? id : "", valid ? tableId : "");
  const data = query.data;
  const h1Title = useRef<HTMLHeadingElement>(null);
  const [announcement, announce] = useAnnouncer();

  const notFound = !valid || (!data && query.error instanceof ApiError && [403, 404].includes(query.error.status));
  useEffect(() => {
    if (data || notFound) h1Title.current?.focus();
  }, [data?.tableau.id, notFound]); // eslint-disable-line react-hooks/exhaustive-deps
  return (
    <div className="flex max-w-[760px] flex-col gap-5 pb-10">
      <nav aria-label="Fil d'Ariane">
        <Link to={`/projects/${id}/card-tables/${tableId}`} className={`inline-flex min-h-11 items-center gap-1 text-sm font-bold text-prune no-underline hover:underline ${focus}`}>
          <span aria-hidden="true">←</span>
          {data ? data.tableau.title : "Tableau de cartes"}
        </Link>
      </nav>
      <p role="status" className="sr-only">
        {announcement}
      </p>
      <h1 ref={h1Title} tabIndex={-1} className="m-0 text-2xl font-black text-encre focus:outline-none">
        Ajouter une carte
      </h1>
      {notFound ? (
        <p className="m-0 text-encre-douce">Ce tableau est introuvable, ou tu n'y as pas accès.</p>
      ) : data ? (
        data.projet.writable ? (
          <Form key={tableId} projetId={id} tableId={tableId} data={data} initialColumn={Number(params.get("column"))} announce={announce} />
        ) : (
          <p className="m-0 text-encre-douce">Tu lis ce projet sans pouvoir y écrire.</p>
        )
      ) : initialFailure(query) ? (
        <Failure quoi="le tableau" query={query} />
      ) : (
        <p role="status" className="text-texte-discret">
          Chargement…
        </p>
      )}
    </div>
  );
}

function Form({
  projetId: projectId,
  tableId,
  data,
  initialColumn,
  announce,
}: {
  projetId: string;
  tableId: string;
  data: NonNullable<ReturnType<typeof useCardTable>["data"]>;
  initialColumn: number;
  announce: (t: string) => void;
}) {
  const navigate = useNavigate();
  const add = useAddCard(projectId);
  // Terminé est terminal : on y arrive en déplaçant une carte, jamais en y posant.
  const columns = data.colonnes.filter((c) => c.kind !== "done");
  const [column, setColumn] = useState(String(columns.find((c) => c.id === initialColumn)?.id ?? columns[0]?.id ?? ""));
  const [title, setTitle] = useState("");
  const [assigned, setAssigned] = useState<number[]>([]);
  const [dueDate, setDueDate] = useState("");
  const [under, setUnder] = useState<SubtaskRow[]>([]);
  const [titleError, setTitleError, titleKey] = useAlertText();
  const [error, setError, errorKey] = useAlertText();
  const [n, setN] = useState(0);
  const editor = useRef<EditorHandle>(null);
  const titleField = useRef<HTMLInputElement>(null);
  const next = useRef(0);
  const id = useId();
  const people = data.personnes.flatMap((p) => (p.id ? [{ id: p.id, nom: p.name }] : []));

  const send = (e: FormEvent, still: boolean) => {
    e.preventDefault();
    if (add.isPending) return;
    setError(null);
    if (!title.trim()) {
      setTitleError("Donne un titre à la carte.");
      titleField.current?.focus();
      return;
    }
    setTitleError(null);
    const html = editor.current?.html() ?? "";
    const card: NewCard = {
      title: title.trim(),
      assignee_ids: assigned,
      due_on: dueDate || undefined,
      content: textOf(html) ? html : undefined,
      subtasks: under
        .filter((s) => s.title.trim())
        .map((s) => ({ title: s.title.trim(), due_on: s.due_on || undefined, assignee_ids: s.assignees })),
    };
    add.mutate(
      { hubId: data.projet.hub_id, colonneId: Number(column), carte: card },
      {
        onSuccess: () => {
          if (still) {
            announce("Carte ajoutée. Le formulaire est vide pour la suivante.");
            setTitle("");
            setAssigned([]);
            setDueDate("");
            setUnder([]);
            editor.current?.empty();
            setN((x) => x + 1);
            titleField.current?.focus();
          } else {
            navigate(`/projects/${projectId}/card-tables/${tableId}`, { state: { annonce: "Carte ajoutée." } });
          }
        },
        onError: (er) => setError(refusal(er, er instanceof ApiError && er.status === 422 ? "La carte n'a pas pu être enregistrée : vérifie les champs." : "La carte n'a pas pu être enregistrée. Réessaie.")),
      },
    );
  };

  return (
    <form onSubmit={(e) => send(e, false)} noValidate className="flex flex-col gap-5 rounded-2xl border border-encre/10 bg-white p-5 shadow-sm sm:p-7">
      <div className="flex flex-col gap-1">
        <label htmlFor={`${id}-colonne`} className={labelClass}>
          Colonne
        </label>
        <select id={`${id}-colonne`} value={column} onChange={(e) => setColumn(e.target.value)} className={fieldClass}>
          {columns.map((c) => (
            <option key={c.id} value={c.id}>
              {c.name}
            </option>
          ))}
        </select>
      </div>

      <div className="flex flex-col gap-1">
        <label htmlFor={`${id}-titre`} className={labelClass}>
          Titre de la carte
        </label>
        <input
          id={`${id}-titre`}
          ref={titleField}
          value={title}
          onChange={(e) => setTitle(e.target.value)}
          aria-invalid={titleError ? true : undefined}
          aria-describedby={titleError ? `${id}-titre-erreur` : undefined}
          className={fieldClass}
        />
        {titleError && (
          <p id={`${id}-titre-erreur`} key={titleKey} role="alert" className="m-0 text-sm font-bold text-alerte">
            {titleError}
          </p>
        )}
      </div>

      <PeopleChoice titre="Assigner" textHelp="Les personnes du projet. Chacune retrouve la carte dans « Mes tâches »." proposable={people} chosen={assigned} onChange={setAssigned} />

      <div className="flex flex-col gap-1">
        <label htmlFor={`${id}-echeance`} className={labelClass}>
          Échéance
        </label>
        <input id={`${id}-echeance`} type="date" value={dueDate} onChange={(e) => setDueDate(e.target.value)} className={`${fieldClass} w-auto`} />
      </div>

      <div className="flex flex-col gap-1">
        <span id={`${id}-notes`} className={labelClass}>
          Notes
        </span>
        <DocumentEditor key={n} ref={editor} id={`${id}-notes-zone`} label="Notes de la carte" labelledBy={`${id}-notes`} placeholder="Ajouter des détails…" initial="" />
      </div>

      <fieldset className="m-0 flex flex-col gap-3 border-0 p-0">
        <legend className={labelClass}>Sous-tâches</legend>
        {under.map((s, i) => (
          <div key={s.cle} className="flex flex-col gap-2 rounded-lg border border-encre/10 p-3">
            <div className="flex flex-wrap items-end gap-2">
              <div className="flex min-w-48 flex-1 flex-col gap-1">
                <label htmlFor={`${id}-s${s.cle}-titre`} className={labelClass}>
                  Titre de la sous-tâche {i + 1}
                </label>
                <input id={`${id}-s${s.cle}-titre`} value={s.title} onChange={(e) => setUnder(under.map((x) => (x.cle === s.cle ? { ...x, title: e.target.value } : x)))} className={fieldClass} />
              </div>
              <div className="flex flex-col gap-1">
                <label htmlFor={`${id}-s${s.cle}-date`} className={labelClass}>
                  Échéance de la sous-tâche {i + 1}
                </label>
                <input id={`${id}-s${s.cle}-date`} type="date" value={s.due_on} onChange={(e) => setUnder(under.map((x) => (x.cle === s.cle ? { ...x, due_on: e.target.value } : x)))} className={`${fieldClass} w-auto`} />
              </div>
              <button
                type="button"
                onClick={() => {
                  const remainder = under.filter((x) => x.cle !== s.cle);
                  setUnder(remainder);
                  announce(`Sous-tâche ${i + 1} retirée.`);
                  window.setTimeout(() => document.getElementById(`${id}-ajouter-sous`)?.focus());
                }}
                className={secondaryClass}
              >
                Retirer{" "}<span className="sr-only">la sous-tâche {i + 1}</span>
              </button>
            </div>
            <PeopleChoice
              titre={`Assigner la sous-tâche ${i + 1}`}
              textHelp="Les personnes du projet."
              proposable={people}
              chosen={s.assignees}
              onChange={(ids) => setUnder(under.map((x) => (x.cle === s.cle ? { ...x, assignees: ids } : x)))}
            />
          </div>
        ))}
        <div>
          <button
            id={`${id}-ajouter-sous`}
            type="button"
            onClick={() => {
              const key = next.current++;
              setUnder([...under, { cle: key, title: "", due_on: "", assignees: [] }]);
              window.setTimeout(() => document.getElementById(`${id}-s${key}-titre`)?.focus());
            }}
            className={secondaryClass}
          >
            Ajouter une sous-tâche
          </button>
        </div>
      </fieldset>

      {error && (
        <p key={errorKey} role="alert" className="m-0 text-sm font-bold text-alerte">
          {error}
        </p>
      )}
      <div className="flex flex-wrap gap-2">
        <button type="submit" aria-disabled={add.isPending || undefined} className={mainClass}>
          {add.isPending ? "Enregistrement…" : "Enregistrer la carte"}
        </button>
        <button type="button" aria-disabled={add.isPending || undefined} onClick={(e) => send(e as unknown as FormEvent, true)} className={secondaryClass}>
          Enregistrer et nouvelle
        </button>
        <Link to={`/projects/${projectId}/card-tables/${tableId}`} className={`${buttonClass} text-encre underline`}>
          Annuler
        </Link>
      </div>
    </form>
  );
}
