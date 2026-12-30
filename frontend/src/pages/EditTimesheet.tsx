import { useEffect, useId, useRef, useState, type FormEvent, type ReactNode } from "react";
import { Link, useNavigate, useParams, useSearchParams } from "react-router";
import { ApiError } from "../api/client";
import { kindInFields, useTimesheet, useTimesheetForm, useTrashTimesheet, useUpdateTimesheet, type Kind, type TimesheetFields, type TimesheetLine } from "../api/myTimesheets";
import { ConfirmationOnline } from "../ui/InlineConfirmation";
import { Breadcrumb } from "../ui/Navigation";

// « Modifier un timesheet », d'après l'écran v1 `timesheets#edit` (#770) : tout
// ce que la ligne porte (date, heures, kilomètres, nature, hors forfait, note,
// phase), le projet qui ne bouge pas d'ici, la corbeille et le retour à l'écran
// d'où l'on vient (`?return_to=` : la réunion ou l'événement, sinon « Mes heures »).
// Le message v1 sur les heures de design (elles se pointent dans Terranova) suit
// le formulaire.

const focus = "focus-visible:outline-2 focus-visible:outline-prune";
const cardClass = "rounded-[22px] bg-white shadow-[0_1px_2px_rgba(26,26,26,.04),0_8px_24px_rgba(43,40,64,.06)]";
const buttonClass = `inline-flex min-h-11 items-center justify-center gap-1.5 rounded-full px-4 text-[15px] font-bold md:min-h-[38px] md:text-bouton no-underline ${focus}`;
const primaryClass = `${buttonClass} bg-encre text-white hover:bg-encre-douce aria-disabled:opacity-60`;
const secondaryClass = `${buttonClass} bg-white text-prune ring-1 ring-inset ring-encre/15 hover:bg-survol-liste`;
const inputClass = `min-h-11 w-full min-w-0 rounded-xl border border-filet-champ bg-white px-3 text-[15px] text-encre aria-[invalid=true]:border-alerte ${focus}`;
const labelClass = "text-sm font-bold text-encre";

const KINDS: Record<Kind, string> = { billable: "Facturable", beyond_package: "Facturable · hors forfait", volunteer: "Bénévole (Semos)" };
const KM_LOCK = "Déjà remboursés dans une note de frais : ils ne peuvent plus être modifiés.";
const number = (raw: string) => raw.trim().replace(",", ".");

type Error = { champ: string; texte: string; n: number } | null;

export function EditTimesheet() {
  const { id } = useParams();
  const query = useTimesheet(id);
  const h1 = useRef<HTMLHeadingElement>(null);
  const [params] = useSearchParams();
  // Le retour est un identifiant de réunion, jamais une adresse : pas de redirection ouverte.
  const back = /^\d+$/.test(params.get("return_to") ?? "") ? `/events/${params.get("return_to")}` : "/my/timesheets";
  const l = query.data;
  useEffect(() => {
    if (l) h1.current?.focus();
  }, [l?.id]); // eslint-disable-line react-hooks/exhaustive-deps

  return (
    <div className="flex min-w-0 max-w-2xl flex-col gap-5 pb-10">
      <Breadcrumb
        items={[
          { libelle: back.startsWith("/events/") ? "Événement" : "Mes heures", to: back },
          { libelle: "Modifier mes heures" },
        ]}
      />
      <h1 ref={h1} tabIndex={-1} className="m-0 text-[clamp(2rem,6vw,2.9rem)] font-black leading-tight text-encre focus:outline-none">
        Modifier mes heures
      </h1>
      {query.isPending ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement…
        </p>
      ) : !l ? (
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">{query.error instanceof ApiError && query.error.status === 404 ? "Cette ligne n'existe pas, ou elle n'est pas à toi." : "Impossible de charger cette ligne."}</p>
          <Link to="/my/timesheets" className={secondaryClass}>
            Retour à Mes heures
          </Link>
        </div>
      ) : (
        <Form key={l.id} l={l} retour={back} />
      )}
    </div>
  );
}

function Form({ l, retour: back }: { l: TimesheetLine; retour: string }) {
  const id = useId();
  const ids = { worked_on: `${id}-date`, hours: `${id}-heures`, kilometers: `${id}-km`, nature: `${id}-nature`, description: `${id}-note`, phase: `${id}-phase` };
  const navigate = useNavigate();
  const correct = useUpdateTimesheet();
  const discard = useTrashTimesheet();
  const designer = useTimesheetForm(true).data?.designer_url;
  const [v, setV] = useState({
    worked_on: l.worked_on,
    hours: String(l.hours).replace(".", ","),
    kilometers: String(l.kilometers),
    nature: l.nature,
    description: l.description ?? "",
    phase: l.phase ?? "",
  });
  const [error, setError] = useState<Error>(null);
  const [general, setGeneral] = useState<{ texte: string; n: number } | null>(null);
  const [deletion, setDeletion] = useState(false);
  const remove = useRef<HTMLButtonElement>(null);
  const alert = useRef<HTMLParagraphElement>(null);
  // Une erreur générale reçoit le focus : après un échec de suppression, il ne reste pas sur BODY.
  useEffect(() => {
    if (general) alert.current?.focus();
  }, [general?.n]); // eslint-disable-line react-hooks/exhaustive-deps
  useEffect(() => {
    if (error) document.getElementById(error.champ)?.focus();
  }, [error?.n]); // eslint-disable-line react-hooks/exhaustive-deps

  const set = (field: string, text: string) => setError((e) => ({ champ: field, texte: text, n: (e?.n ?? 0) + 1 }));
  const change = (key: keyof typeof v, value: string) => {
    setV((x) => ({ ...x, [key]: value }));
    if (error?.champ === ids[key]) setError(null);
  };
  const described = (field: string, other?: string) => {
    const faulty = error?.champ === field;
    const d = [faulty ? `${field}-erreur` : null, other].filter(Boolean).join(" ");
    return { "aria-invalid": faulty || undefined, "aria-describedby": d || undefined };
  };

  const send = (e: FormEvent) => {
    e.preventDefault();
    if (correct.isPending) return;
    if (!v.worked_on) return set(ids.worked_on, "Choisis le jour de ces heures.");
    const h = Number(number(v.hours));
    if (!v.hours.trim() || !Number.isFinite(h) || h <= 0) return set(ids.hours, "Indique un nombre d'heures supérieur à 0 (ex. 1,5).");
    if (!l.kilometers_locked && !/^\d*$/.test(v.kilometers.trim())) return set(ids.kilometers, "Indique un nombre entier de kilomètres (ou laisse vide).");
    setError(null);
    const fields: TimesheetFields = {
      worked_on: v.worked_on,
      hours: number(v.hours),
      description: v.description.trim(),
      phase: v.phase.trim(),
      ...kindInFields(v.nature),
    };
    if (!l.kilometers_locked) fields.kilometers = v.kilometers.trim() || "0";
    correct.mutate(
      { id: l.id, champs: fields },
      {
        onSuccess: () => void navigate(back),
        onError: (err) => {
          if (err instanceof ApiError && err.code === "invalid") {
            const d = (err.details as { error?: { messages?: string[]; fields?: string[] } }).error;
            const card: Record<string, string> = { worked_on: ids.worked_on, hours: ids.hours, kilometers: ids.kilometers, description: ids.description, phase: ids.phase, billable: ids.nature, beyond_package: ids.nature };
            const field = (d?.fields ?? []).map((f) => card[f]).find(Boolean);
            const text = d?.messages?.join(" ") || "Ces heures n'ont pas pu être enregistrées.";
            if (field) return set(field, text);
            return setGeneral((g) => ({ texte: text, n: (g?.n ?? 0) + 1 }));
          }
          const text = err instanceof ApiError && err.status === 404 ? "Cette ligne n'existe plus." : "Ces heures n'ont pas pu être enregistrées. Réessaie dans un instant.";
          setGeneral((g) => ({ texte: text, n: (g?.n ?? 0) + 1 }));
        },
      },
    );
  };

  const field = (key: keyof typeof ids, label: string, input: ReactNode) => (
    <div className="flex min-w-0 flex-col gap-1">
      <label htmlFor={ids[key]} className={labelClass}>
        {label}
      </label>
      {input}
      {error?.champ === ids[key] && (
        <p key={error.n} id={`${ids[key]}-erreur`} role="alert" className="m-0 text-sm font-bold text-alerte">
          {error.texte}
        </p>
      )}
    </div>
  );

  return (
    <>
      <p className="m-0 text-encre-douce" data-testid="timesheet-projet">
        Projet : <strong className="text-encre">{l.project?.name ?? "sans projet"}</strong>. Le projet ne se change pas ici : pour déplacer ces heures, supprime la ligne et saisis-la de nouveau.
      </p>
      <form onSubmit={send} noValidate aria-label="Modifier mes heures" className={`${cardClass} grid min-w-0 gap-4 p-5 sm:grid-cols-2 sm:p-6`} data-testid="timesheet-edit-form">
        {field("worked_on", "Date", <input id={ids.worked_on} type="date" value={v.worked_on} onChange={(e) => change("worked_on", e.target.value)} {...described(ids.worked_on)} className={inputClass} />)}
        {field("hours", "Heures", <input id={ids.hours} type="text" inputMode="decimal" autoComplete="off" value={v.hours} onChange={(e) => change("hours", e.target.value)} {...described(ids.hours)} className={inputClass} />)}
        {field(
          "kilometers",
          "Kilomètres",
          <>
            <input
              id={ids.kilometers}
              type="text"
              inputMode="numeric"
              autoComplete="off"
              value={v.kilometers}
              readOnly={l.kilometers_locked}
              onChange={(e) => change("kilometers", e.target.value)}
              {...described(ids.kilometers, l.kilometers_locked ? `${ids.kilometers}-verrou` : undefined)}
              className={`${inputClass} read-only:bg-fond-vide read-only:text-encre-douce`}
            />
            {l.kilometers_locked && (
              <p id={`${ids.kilometers}-verrou`} className="m-0 text-sm text-texte-discret" data-testid="timesheet-km-verrou">
                {KM_LOCK}
              </p>
            )}
          </>,
        )}
        {field(
          "nature",
          "Nature",
          <select id={ids.nature} value={v.nature} onChange={(e) => change("nature", e.target.value)} {...described(ids.nature, `${ids.nature}-aide`)} className={inputClass}>
            {(Object.keys(KINDS) as Kind[]).map((key) => (
              <option key={key} value={key}>
                {KINDS[key]}
              </option>
            ))}
          </select>,
        )}
        <p id={`${ids.nature}-aide`} className="m-0 text-sm text-texte-discret sm:col-span-2">
          « Hors forfait » : des heures que je ne facturerai pas car tout le forfait est épuisé.
        </p>
        <div className="sm:col-span-2">{field("description", "Notes", <input id={ids.description} type="text" value={v.description} onChange={(e) => change("description", e.target.value)} {...described(ids.description)} className={inputClass} />)}</div>
        <div className="sm:col-span-2">{field("phase", "Phase", <input id={ids.phase} type="text" value={v.phase} onChange={(e) => change("phase", e.target.value)} {...described(ids.phase)} className={inputClass} />)}</div>
        {general && (
          <p key={general.n} ref={alert} tabIndex={-1} role="alert" className="m-0 text-sm font-bold text-alerte focus:outline-none sm:col-span-2">
            {general.texte}
          </p>
        )}
        <div className="flex flex-wrap items-center gap-2 sm:col-span-2">
          <button type="submit" aria-disabled={correct.isPending || undefined} className={primaryClass} data-testid="timesheet-edit-submit">
            {correct.isPending ? "Enregistrement…" : "Enregistrer"}
          </button>
          <Link to={back} className={secondaryClass}>
            Annuler
          </Link>
        </div>
      </form>

      {designer && (
        <div role="note" className="rounded-xl bg-fond-vide p-3 text-sm" data-testid="timesheet-terranova">
          <p className="m-0 font-bold text-encre">Projets de design</p>
          <p className="m-0 text-encre-douce">Les heures prestées sur les projets de design peuvent désormais être enregistrées directement dans Terranova.</p>
          <a href={designer} target="_blank" rel="noopener" className={`inline-flex min-h-11 items-center font-bold text-prune underline ${focus}`}>
            Pointer dans Terranova<span className="sr-only"> (nouvel onglet)</span>
          </a>
        </div>
      )}

      <div className="flex flex-col gap-2 border-t border-encre/10 pt-4">
        {l.trashable ? (
          <>
            <button ref={remove} type="button" aria-expanded={deletion} onClick={() => setDeletion((o) => !o)} className={`${secondaryClass} w-fit`} data-testid="timesheet-delete">
              Supprimer ces heures
            </button>
            {deletion && (
              <ConfirmationOnline
                texte="Supprimer ces heures ? Elles iront à la corbeille."
                libelle="Supprimer"
                danger
                envoi={discard.isPending}
                namedByQuestion
                onConfirm={() =>
                  discard.mutate(l.id, {
                    onSuccess: () => void navigate(back),
                    onError: (e) => {
                      setDeletion(false);
                      setGeneral((g) => ({ texte: e instanceof ApiError && e.status === 404 ? "Cette ligne n'existe plus." : "Ces heures n'ont pas pu être supprimées. Réessaie dans un instant.", n: (g?.n ?? 0) + 1 }));
                    },
                  })
                }
                onCancel={() => {
                  setDeletion(false);
                  remove.current?.focus();
                }}
              />
            )}
          </>
        ) : (
          <p className="m-0 text-sm text-texte-discret" data-testid="timesheet-delete-locked">
            Ces heures sont reprises dans une note de frais : elles ne peuvent plus être supprimées.
          </p>
        )}
      </div>
    </>
  );
}
