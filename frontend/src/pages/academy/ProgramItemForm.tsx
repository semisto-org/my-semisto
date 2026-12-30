import { useId, useRef, useState, type FormEvent } from "react";
import { useProgramChange, type ProgramItem, type ProgramItemInput, type SessionProgram } from "../../api/academyProgram";
import { ApiError } from "../../api/client";
import { dayName } from "../../lib/program";
import { TextField } from "../../ui/Fields";
import { ConfirmationOnline } from "../../ui/InlineConfirmation";
import { SearchableList } from "../../ui/SearchableList";
import { focus } from "./AcademyLayout";
import { danger, main as mainClass, secondary as secondaryClass, check } from "./PriceShared";
import { PeopleChoice } from "./Settings";
import { Rich } from "./ClassSession";

// The drawer that adds a moment to the programme, or corrects one. « Ajouter et
// continuer » keeps it open on the next moment, starting where this one ends: a
// whole week is typed in one go.

export function ProgramItemForm({
  program,
  item,
  day: firstDay,
  starts: firstStart,
  onClose,
  onDone,
}: {
  program: SessionProgram;
  // The moment to correct; none to add one.
  item: ProgramItem | undefined;
  day: string;
  starts: string;
  onClose: () => void;
  // `next`: where the following moment starts, when the person goes on adding.
  onDone: (text: string, next?: { day: string; starts: string }) => void;
}) {
  const ids = useId();
  const change = useProgramChange(program);
  const [title, setTitle] = useState(item?.title ?? "");
  const [day, setDay] = useState(item?.day ?? firstDay);
  const [starts, setStarts] = useState(item?.starts ?? firstStart);
  const [ends, setEnds] = useState(item?.ends ?? "");
  const [people, setPeople] = useState<number[]>(item?.facilitator_ids ?? []);
  const details = useRef(item?.details_source ?? "");
  const [errors, setErrors] = useState<Record<string, string>>({});
  const [refusal, setRefusal] = useState<string | null>(null);
  const [removing, setRemoving] = useState(false);
  const remover = useRef<HTMLButtonElement>(null);

  const fail = (e: unknown) => {
    const error = e instanceof ApiError ? (e.details as { error?: { fields?: Record<string, string> } }).error : undefined;
    setRemoving(false);
    if (error?.fields) {
      setErrors(error.fields);
      document.getElementById(`${ids}-${Object.keys(error.fields)[0]}`)?.focus();
    } else if (e instanceof ApiError && e.code === "read_only_project") setRefusal("Tu ne fais que lire cette session : son déroulement ne se modifie pas d'ici.");
    else if (e instanceof ApiError && e.status === 404) setRefusal("Ce moment vient d'être supprimé.");
    else setRefusal("L'enregistrement n'a pas abouti. Réessaie dans un instant.");
  };

  const send = (goOn: boolean) => {
    if (change.isPending) return;
    setRefusal(null);
    const found = check([
      [`${ids}-title`, title.trim() ? null : "Indique ce qui se passe."],
      [`${ids}-day`, day ? null : "Choisis un jour."],
      [`${ids}-starts`, ends && !starts ? "Indique d'abord l'heure de début." : null],
      [`${ids}-ends`, starts && ends && ends <= starts ? "La fin doit venir après le début." : null],
    ]);
    setErrors(Object.fromEntries(Object.entries(found).map(([k, v]) => [k.slice(ids.length + 1), v])));
    if (Object.keys(found).length) return;
    const input: ProgramItemInput = { day, starts, ends, title: title.trim(), details: details.current, facilitator_ids: people };
    change.mutate(item ? { action: "update", id: item.id, input } : { action: "create", input }, {
      onSuccess: () => onDone(`${input.title} : ${item ? "modifié" : "ajouté"}.`, goOn ? { day, starts: ends } : undefined),
      onError: fail,
    });
  };
  const submit = (e: FormEvent) => {
    e.preventDefault();
    send(false);
  };
  const remove = () => item && change.mutate({ action: "remove", id: item.id }, { onSuccess: () => onDone(`${item.title} : supprimé.`), onError: fail });

  const days = program.days.map((d) => ({ valeur: d.date, libelle: dayName(d.date) }));

  return (
    <form onSubmit={submit} noValidate className="flex min-h-full flex-col gap-5 px-5 pb-[max(1.5rem,env(safe-area-inset-bottom))] pt-[max(1.75rem,env(safe-area-inset-top))] sm:px-7" data-testid="program-item-form">
      <header className="flex items-start justify-between gap-3">
        <div>
          <h2 id="program-item-title" className="m-0 text-2xl font-black leading-tight text-encre">
            {item ? "Modifier le moment" : "Ajouter un moment"}
          </h2>
          <p className="m-0 mt-1 text-courant text-texte-discret">{program.entete.session.nom}</p>
        </div>
        <button type="button" onClick={onClose} aria-label="Fermer" className={`inline-flex h-11 w-11 flex-none items-center justify-center rounded-full bg-fond-vide text-xl text-prune ${focus}`}>
          <span aria-hidden="true">×</span>
        </button>
      </header>

      {refusal && (
        <p role="alert" className="m-0 rounded-champ bg-tuile-rose px-4 py-3 text-courant font-bold text-ton-erreur">
          {refusal}
        </p>
      )}

      <TextField id={`${ids}-title`} label="Que se passe-t-il ?" value={title} onChange={(e) => setTitle(e.target.value)} erreur={errors.title} maxLength={160} autoComplete="off" autoFocus={!item} />

      {days.length > 0 ? (
        <SearchableList etiquette="Jour" visibleLabel="text-libelle font-black text-encre" compact options={days} valeur={day} onChoose={setDay} inputId={`${ids}-day`} />
      ) : (
        <TextField id={`${ids}-day`} label="Jour" type="date" value={day} onChange={(e) => setDay(e.target.value)} erreur={errors.day} />
      )}

      <div className="flex flex-col gap-1.5">
        <div className="grid grid-cols-2 items-start gap-3.5">
          <TextField id={`${ids}-starts`} label="De" type="time" value={starts} onChange={(e) => setStarts(e.target.value)} erreur={errors.starts} />
          <TextField id={`${ids}-ends`} label="À" type="time" value={ends} onChange={(e) => setEnds(e.target.value)} erreur={errors.ends} />
        </div>
        <p className="m-0 text-secondaire text-texte-discret">Sans heure, le moment vaut pour toute la journée : le thème du jour, par exemple.</p>
      </div>

      <div className="[&_input]:max-w-none [&_legend]:text-libelle [&_legend]:font-black [&_legend]:text-encre">
        <PeopleChoice titre="Qui anime ? (facultatif)" textHelp="Les contacts de l'annuaire Academy." proposable={program.facilitator_candidates} chosen={people} onChange={setPeople} />
      </div>
      {errors.facilitator_ids && <p className="m-0 text-secondaire font-bold text-alerte">{errors.facilitator_ids}</p>}

      <Rich id={`${ids}-details`} libelle="Détails (facultatif)" initial={details.current} editable onChange={(html) => (details.current = html)} />

      <div className="mt-auto">
        {removing ? (
          <ConfirmationOnline
            danger
            envoi={change.isPending}
            libelle="Supprimer"
            texte="Supprimer ce moment du déroulement ?"
            onConfirm={remove}
            onCancel={() => {
              setRemoving(false);
              window.setTimeout(() => remover.current?.focus(), 0);
            }}
          />
        ) : (
          <div className="flex flex-wrap justify-end gap-2.5">
            {item ? (
              <>
                <button type="button" ref={remover} onClick={() => setRemoving(true)} className={`${danger} mr-auto`}>
                  Supprimer
                </button>
                <button type="button" onClick={onClose} className={secondaryClass}>
                  Annuler
                </button>
              </>
            ) : (
              <button type="button" onClick={() => send(true)} aria-disabled={change.isPending || undefined} className={secondaryClass}>
                Ajouter et continuer
              </button>
            )}
            <button type="submit" aria-disabled={change.isPending || undefined} className={mainClass}>
              {change.isPending ? "Enregistrement…" : item ? "Enregistrer" : "Ajouter"}
            </button>
          </div>
        )}
      </div>
    </form>
  );
}
