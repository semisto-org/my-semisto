import { useEffect, useId, useRef, useState, type FormEvent, type ReactNode } from "react";
import { Link, useNavigate, useParams, useSearchParams } from "react-router";
import { ApiError } from "../api/client";
import { natureEnChamps, useTimesheet, useTimesheetForm, useTrashTimesheet, useUpdateTimesheet, type Nature, type TimesheetFields, type TimesheetLine } from "../api/myTimesheets";
import { ConfirmationEnLigne } from "../ui/ConfirmationEnLigne";
import { Breadcrumb } from "../ui/Navigation";

// « Modifier un timesheet », d'après l'écran v1 `timesheets#edit` (#770) : tout
// ce que la ligne porte (date, heures, kilomètres, nature, hors forfait, note,
// phase), le projet qui ne bouge pas d'ici, la corbeille et le retour à l'écran
// d'où l'on vient (`?return_to=` : la réunion ou l'événement, sinon « Mes heures »).
// Le message v1 sur les heures de design (elles se pointent dans Terranova) suit
// le formulaire.

const focus = "focus-visible:outline-2 focus-visible:outline-prune";
const carte = "rounded-[22px] bg-white shadow-[0_1px_2px_rgba(26,26,26,.04),0_8px_24px_rgba(43,40,64,.06)]";
const bouton = `inline-flex min-h-11 items-center justify-center gap-1.5 rounded-full px-4 text-[15px] font-bold md:min-h-[38px] md:text-bouton no-underline ${focus}`;
const primaire = `${bouton} bg-encre text-white hover:bg-encre-douce aria-disabled:opacity-60`;
const secondaire = `${bouton} bg-white text-prune ring-1 ring-inset ring-encre/15 hover:bg-survol-liste`;
const saisie = `min-h-11 w-full min-w-0 rounded-xl border border-filet-champ bg-white px-3 text-[15px] text-encre aria-[invalid=true]:border-alerte ${focus}`;
const etiquette = "text-sm font-bold text-encre";

const NATURES: Record<Nature, string> = { billable: "Facturable", beyond_package: "Facturable · hors forfait", volunteer: "Bénévole (Semos)" };
const KM_VERROU = "Déjà remboursés dans une note de frais : ils ne peuvent plus être modifiés.";
const nombre = (brut: string) => brut.trim().replace(",", ".");

type Erreur = { champ: string; texte: string; n: number } | null;

export function ModifierTimesheet() {
  const { id } = useParams();
  const requete = useTimesheet(id);
  const h1 = useRef<HTMLHeadingElement>(null);
  const [params] = useSearchParams();
  // Le retour est un identifiant de réunion, jamais une adresse : pas de redirection ouverte.
  const retour = /^\d+$/.test(params.get("return_to") ?? "") ? `/events/${params.get("return_to")}` : "/my/timesheets";
  const l = requete.data;
  useEffect(() => {
    if (l) h1.current?.focus();
  }, [l?.id]); // eslint-disable-line react-hooks/exhaustive-deps

  return (
    <div className="flex min-w-0 max-w-2xl flex-col gap-5 pb-10">
      <Breadcrumb
        items={[
          { libelle: retour.startsWith("/events/") ? "Événement" : "Mes heures", to: retour },
          { libelle: "Modifier mes heures" },
        ]}
      />
      <h1 ref={h1} tabIndex={-1} className="m-0 text-[clamp(2rem,6vw,2.9rem)] font-black leading-tight text-encre focus:outline-none">
        Modifier mes heures
      </h1>
      {requete.isPending ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement…
        </p>
      ) : !l ? (
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">{requete.error instanceof ApiError && requete.error.status === 404 ? "Cette ligne n'existe pas, ou elle n'est pas à toi." : "Impossible de charger cette ligne."}</p>
          <Link to="/my/timesheets" className={secondaire}>
            Retour à Mes heures
          </Link>
        </div>
      ) : (
        <Formulaire key={l.id} l={l} retour={retour} />
      )}
    </div>
  );
}

function Formulaire({ l, retour }: { l: TimesheetLine; retour: string }) {
  const id = useId();
  const ids = { worked_on: `${id}-date`, hours: `${id}-heures`, kilometers: `${id}-km`, nature: `${id}-nature`, description: `${id}-note`, phase: `${id}-phase` };
  const navigate = useNavigate();
  const corriger = useUpdateTimesheet();
  const jeter = useTrashTimesheet();
  const designer = useTimesheetForm(true).data?.designer_url;
  const [v, setV] = useState({
    worked_on: l.worked_on,
    hours: String(l.hours).replace(".", ","),
    kilometers: String(l.kilometers),
    nature: l.nature,
    description: l.description ?? "",
    phase: l.phase ?? "",
  });
  const [erreur, setErreur] = useState<Erreur>(null);
  const [general, setGeneral] = useState<{ texte: string; n: number } | null>(null);
  const [suppression, setSuppression] = useState(false);
  const supprimer = useRef<HTMLButtonElement>(null);
  const alerte = useRef<HTMLParagraphElement>(null);
  // Une erreur générale reçoit le focus : après un échec de suppression, il ne reste pas sur BODY.
  useEffect(() => {
    if (general) alerte.current?.focus();
  }, [general?.n]); // eslint-disable-line react-hooks/exhaustive-deps
  useEffect(() => {
    if (erreur) document.getElementById(erreur.champ)?.focus();
  }, [erreur?.n]); // eslint-disable-line react-hooks/exhaustive-deps

  const poser = (champ: string, texte: string) => setErreur((e) => ({ champ, texte, n: (e?.n ?? 0) + 1 }));
  const changer = (cle: keyof typeof v, valeur: string) => {
    setV((x) => ({ ...x, [cle]: valeur }));
    if (erreur?.champ === ids[cle]) setErreur(null);
  };
  const decrit = (champ: string, autre?: string) => {
    const fautif = erreur?.champ === champ;
    const d = [fautif ? `${champ}-erreur` : null, autre].filter(Boolean).join(" ");
    return { "aria-invalid": fautif || undefined, "aria-describedby": d || undefined };
  };

  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    if (corriger.isPending) return;
    if (!v.worked_on) return poser(ids.worked_on, "Choisis le jour de ces heures.");
    const h = Number(nombre(v.hours));
    if (!v.hours.trim() || !Number.isFinite(h) || h <= 0) return poser(ids.hours, "Indique un nombre d'heures supérieur à 0 (ex. 1,5).");
    if (!l.kilometers_locked && !/^\d*$/.test(v.kilometers.trim())) return poser(ids.kilometers, "Indique un nombre entier de kilomètres (ou laisse vide).");
    setErreur(null);
    const champs: TimesheetFields = {
      worked_on: v.worked_on,
      hours: nombre(v.hours),
      description: v.description.trim(),
      phase: v.phase.trim(),
      ...natureEnChamps(v.nature),
    };
    if (!l.kilometers_locked) champs.kilometers = v.kilometers.trim() || "0";
    corriger.mutate(
      { id: l.id, champs },
      {
        onSuccess: () => void navigate(retour),
        onError: (err) => {
          if (err instanceof ApiError && err.code === "invalid") {
            const d = (err.details as { error?: { messages?: string[]; fields?: string[] } }).error;
            const carte: Record<string, string> = { worked_on: ids.worked_on, hours: ids.hours, kilometers: ids.kilometers, description: ids.description, phase: ids.phase, billable: ids.nature, beyond_package: ids.nature };
            const champ = (d?.fields ?? []).map((f) => carte[f]).find(Boolean);
            const texte = d?.messages?.join(" ") || "Ces heures n'ont pas pu être enregistrées.";
            if (champ) return poser(champ, texte);
            return setGeneral((g) => ({ texte, n: (g?.n ?? 0) + 1 }));
          }
          const texte = err instanceof ApiError && err.status === 404 ? "Cette ligne n'existe plus." : "Ces heures n'ont pas pu être enregistrées. Réessaie dans un instant.";
          setGeneral((g) => ({ texte, n: (g?.n ?? 0) + 1 }));
        },
      },
    );
  };

  const champ = (cle: keyof typeof ids, libelle: string, input: ReactNode) => (
    <div className="flex min-w-0 flex-col gap-1">
      <label htmlFor={ids[cle]} className={etiquette}>
        {libelle}
      </label>
      {input}
      {erreur?.champ === ids[cle] && (
        <p key={erreur.n} id={`${ids[cle]}-erreur`} role="alert" className="m-0 text-sm font-bold text-alerte">
          {erreur.texte}
        </p>
      )}
    </div>
  );

  return (
    <>
      <p className="m-0 text-encre-douce" data-testid="timesheet-projet">
        Projet : <strong className="text-encre">{l.project?.name ?? "sans projet"}</strong>. Le projet ne se change pas ici : pour déplacer ces heures, supprime la ligne et saisis-la de nouveau.
      </p>
      <form onSubmit={envoyer} noValidate aria-label="Modifier mes heures" className={`${carte} grid min-w-0 gap-4 p-5 sm:grid-cols-2 sm:p-6`} data-testid="timesheet-edit-form">
        {champ("worked_on", "Date", <input id={ids.worked_on} type="date" value={v.worked_on} onChange={(e) => changer("worked_on", e.target.value)} {...decrit(ids.worked_on)} className={saisie} />)}
        {champ("hours", "Heures", <input id={ids.hours} type="text" inputMode="decimal" autoComplete="off" value={v.hours} onChange={(e) => changer("hours", e.target.value)} {...decrit(ids.hours)} className={saisie} />)}
        {champ(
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
              onChange={(e) => changer("kilometers", e.target.value)}
              {...decrit(ids.kilometers, l.kilometers_locked ? `${ids.kilometers}-verrou` : undefined)}
              className={`${saisie} read-only:bg-fond-vide read-only:text-encre-douce`}
            />
            {l.kilometers_locked && (
              <p id={`${ids.kilometers}-verrou`} className="m-0 text-sm text-texte-discret" data-testid="timesheet-km-verrou">
                {KM_VERROU}
              </p>
            )}
          </>,
        )}
        {champ(
          "nature",
          "Nature",
          <select id={ids.nature} value={v.nature} onChange={(e) => changer("nature", e.target.value)} {...decrit(ids.nature, `${ids.nature}-aide`)} className={saisie}>
            {(Object.keys(NATURES) as Nature[]).map((cle) => (
              <option key={cle} value={cle}>
                {NATURES[cle]}
              </option>
            ))}
          </select>,
        )}
        <p id={`${ids.nature}-aide`} className="m-0 text-sm text-texte-discret sm:col-span-2">
          « Hors forfait » : des heures que je ne facturerai pas car tout le forfait est épuisé.
        </p>
        <div className="sm:col-span-2">{champ("description", "Notes", <input id={ids.description} type="text" value={v.description} onChange={(e) => changer("description", e.target.value)} {...decrit(ids.description)} className={saisie} />)}</div>
        <div className="sm:col-span-2">{champ("phase", "Phase", <input id={ids.phase} type="text" value={v.phase} onChange={(e) => changer("phase", e.target.value)} {...decrit(ids.phase)} className={saisie} />)}</div>
        {general && (
          <p key={general.n} ref={alerte} tabIndex={-1} role="alert" className="m-0 text-sm font-bold text-alerte focus:outline-none sm:col-span-2">
            {general.texte}
          </p>
        )}
        <div className="flex flex-wrap items-center gap-2 sm:col-span-2">
          <button type="submit" aria-disabled={corriger.isPending || undefined} className={primaire} data-testid="timesheet-edit-submit">
            {corriger.isPending ? "Enregistrement…" : "Enregistrer"}
          </button>
          <Link to={retour} className={secondaire}>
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
            <button ref={supprimer} type="button" aria-expanded={suppression} onClick={() => setSuppression((o) => !o)} className={`${secondaire} w-fit`} data-testid="timesheet-delete">
              Supprimer ces heures
            </button>
            {suppression && (
              <ConfirmationEnLigne
                texte="Supprimer ces heures ? Elles iront à la corbeille."
                libelle="Supprimer"
                danger
                envoi={jeter.isPending}
                nommeeParLaQuestion
                onConfirmer={() =>
                  jeter.mutate(l.id, {
                    onSuccess: () => void navigate(retour),
                    onError: (e) => {
                      setSuppression(false);
                      setGeneral((g) => ({ texte: e instanceof ApiError && e.status === 404 ? "Cette ligne n'existe plus." : "Ces heures n'ont pas pu être supprimées. Réessaie dans un instant.", n: (g?.n ?? 0) + 1 }));
                    },
                  })
                }
                onAnnuler={() => {
                  setSuppression(false);
                  supprimer.current?.focus();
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
