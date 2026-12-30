import { useEffect, useId, useRef, useState, type FormEvent } from "react";
import { Link, useSearchParams } from "react-router";
import { ApiError } from "../../api/client";
import {
  useMergePreview,
  useMerge,
  usePreselectedMergePeople,
  useMergeSearch,
  type MergeablePerson,
  type MergeReach,
  type RecapMerge,
} from "../../api/network";
import { useAlertText, useAnnouncer } from "../../lib/announce";
import { button as buttonClass, card as cardClass, focus } from "../academy/AcademyLayout";
import { useFocusToArrival } from "../project/arrivalAnnouncement";

// « Fusionner des personnes » (v1 /adminland/people_merges, #549). Deux portées :
// `reseau` (superadmins, toutes les personnes, `/app/network/people-merges`) et
// `hub` (admins du hub, les humains de CE hub, `/app/hub/settings/people-merges` ;
// un compte présent dans un autre hub exige un superadmin, comme en v1, et les
// deux comptes choisis par la page v1 `?survivor_id=&absorbed_id=` sont repris).
// Un compte est GLOBAL : la fusion touche tous ses hubs. Le geste
// est DÉFINITIF : on choisit qui survit et qui est absorbé, l'écran dit COMBIEN
// de choses passeront de l'un à l'autre, puis une confirmation nomme les deux
// personnes avant d'envoyer. La fusion elle-même est celle du serveur (v1) ;
// elle est refusée pendant une prise d'identité.

const fieldClass = `block min-h-11 w-full min-w-0 rounded-lg border border-filet-champ bg-white px-3 py-2 text-[15px] text-encre ${focus}`;
const subheadingClass = "m-0 text-sm font-semibold uppercase tracking-[0.12em] text-texte-discret";
const number = new Intl.NumberFormat("fr-BE");
const plural = (n: number, a: string, several: string) => `${number.format(n)} ${n > 1 ? several : a}`;

export function recapRows(r: RecapMerge): string[] {
  return [
    `${plural(r.recordings, "enregistrement créé", "enregistrements créés")} (messages, documents, tâches…)`,
    plural(r.events, "événement d'activité", "événements d'activité"),
    plural(r.comments, "commentaire", "commentaires"),
    plural(r.subscriptions, "abonnement", "abonnements"),
    plural(r.assignments, "assignation de tâches et de cartes", "assignations de tâches et de cartes"),
    `${number.format(r.timesheet_hours)} ${r.timesheet_hours > 1 ? "heures" : "heure"} de timesheet`,
    plural(r.enrollments, "adhésion", "adhésions"),
  ];
}

function sentenceOf(err: unknown) {
  if (err instanceof ApiError) {
    const e = err.details.error as { message?: unknown; messages?: unknown } | undefined;
    if (typeof e?.message === "string") return e.message;
    if (Array.isArray(e?.messages) && typeof e.messages[0] === "string") return e.messages[0];
    if (err.code === "same_person") return "Choisis deux personnes différentes.";
    if (err.status === 404) return "Une de ces personnes n'existe plus. Relance la recherche.";
    if (err.status === 403) return "Seuls les superadmins fusionnent des personnes, et pas pendant une prise d'identité.";
  }
  return "La fusion n'a pas pu se faire : réessaie dans un instant.";
}

// Un refus (403) se dit au niveau de la page : réservé aux superadmins, ou
// geste refusé pendant une prise d'identité (comme PrisesIdentite).
// Un compte d'un autre hub (`needs_superadmin`) n'est pas un refus de page : il se dit sous le choix.
const isRefusal = (err: unknown): err is ApiError =>
  err instanceof ApiError && err.status === 403 && err.code !== "same_person" && err.code !== "needs_superadmin";

function refusalSentence(err: ApiError, reach: MergeReach) {
  const m = (err.details.error as { message?: unknown } | undefined)?.message;
  if (typeof m === "string") return m;
  if (err.code === "impersonation_refused") return "Pendant une prise d'identité, on ne fusionne pas de comptes.";
  return reach === "hub" ? "Cette page est réservée aux admins du hub." : "Cette page est réservée aux superadmins.";
}

function searchSentence(err: unknown) {
  const m = err instanceof ApiError ? (err.details.error as { message?: unknown } | undefined)?.message : undefined;
  return typeof m === "string" ? m : "La recherche n'a pas abouti : réessaie dans un instant.";
}

const hubsOf = (p: MergeablePerson) => {
  const names = p.hubs.length ? p.hubs.map((h) => h.name).join(", ") : "aucun hub";
  return p.hors_portee ? `${names}, et un autre hub : seul un superadmin la fusionne` : names;
};

function Choice({
  etiquette: label,
  aide: help,
  chosen,
  other,
  onChoose,
  onChange,
  onRefusal,
  testId,
  portee: reach,
}: {
  portee: MergeReach;
  etiquette: string;
  aide: string;
  chosen: MergeablePerson | null;
  other: MergeablePerson | null;
  onChoose: (p: MergeablePerson) => void;
  onChange: () => void;
  onRefusal: (err: ApiError) => void;
  testId: string;
}) {
  const uid = useId();
  const [input, setInput] = useState("");
  const [reason, setReason] = useState("");
  const query = useMergeSearch(reason, reach);
  const fieldRef = useRef<HTMLInputElement>(null);
  const changeRef = useRef<HTMLButtonElement>(null);
  const focusAfter = useRef<"changer" | "champ" | null>(null);
  const [announcement, announce] = useAnnouncer();
  const refusal = isRefusal(query.error) ? query.error : null;

  useEffect(() => {
    if (refusal) onRefusal(refusal);
  }, [refusal, onRefusal]);

  // Le bouton cliqué (« Choisir » ou « Changer ») est démonté : le focus passe
  // au bouton « Changer » de la personne choisie, ou au champ de recherche.
  useEffect(() => {
    if (focusAfter.current === "changer" && chosen) changeRef.current?.focus();
    else if (focusAfter.current === "champ" && !chosen) fieldRef.current?.focus();
    focusAfter.current = null;
  }, [chosen]);

  const search = (ev: FormEvent) => {
    ev.preventDefault();
    const m = input.trim();
    setReason(m.length >= 2 ? m : "");
    if (m.length < 2) announce("Tape au moins deux lettres.");
  };

  const results = query.data && query.data.query === reason ? query.data : null;

  return (
    <section aria-labelledby={`${uid}-t`} className={`${cardClass} flex min-w-0 flex-col gap-3 px-5 py-4`} data-testid={testId}>
      <h2 id={`${uid}-t`} className={subheadingClass}>
        {label}
      </h2>
      {chosen ? (
        <div className="flex flex-wrap items-center gap-3">
          <span className="min-w-0 flex-1" data-testid={`${testId}-choisie`}>
            <strong className="block text-encre">{chosen.name}</strong>
            {chosen.email && <span className="block text-xs text-texte-discret [overflow-wrap:anywhere]">{chosen.email}</span>}
            <span className="block text-xs text-encre-douce">{hubsOf(chosen)}</span>
          </span>
          <button
            ref={changeRef}
            type="button"
            onClick={() => {
              focusAfter.current = "champ";
              onChange();
            }}
            aria-label={`Changer la personne : ${chosen.name}`} className={`${buttonClass} border border-encre/20 bg-white text-encre`}>
            Changer
          </button>
        </div>
      ) : (
        <>
          <p className="m-0 text-sm text-encre-douce">{help}</p>
          <form onSubmit={search} role="search" aria-labelledby={`${uid}-t`} className="flex flex-col gap-2">
            <label htmlFor={`${uid}-q`} className="text-sm font-medium text-encre-douce">
              Nom, prénom ou e-mail
            </label>
            <div className="flex flex-wrap items-center gap-2">
              <input
                id={`${uid}-q`}
                ref={fieldRef}
                type="search"
                value={input}
                onChange={(e) => setInput(e.target.value)}
                autoComplete="off"
                className={`${fieldClass} flex-1`}
              />
              <button type="submit" className={`${buttonClass} bg-encre text-white`}>
                Chercher
              </button>
            </div>
          </form>
          {query.isError && !refusal && (
            <p role="alert" className="m-0 text-sm font-semibold text-alerte" data-testid={`${testId}-erreur`}>
              {searchSentence(query.error)}
            </p>
          )}
          {reason && !results && !query.isError && <p className="m-0 text-sm text-texte-discret">Recherche…</p>}
          {results && results.results.length === 0 && (
            <p className="m-0 text-sm text-texte-discret" data-testid={`${testId}-aucun`}>
              Aucune personne ne correspond.
            </p>
          )}
          {results && results.results.length > 0 && (
            <>
              {results.truncated && <p className="m-0 text-sm text-encre-douce">Plus de {results.results_max} personnes : affine la recherche.</p>}
              <ul className="m-0 flex list-none flex-col divide-y divide-encre/7 p-0">
                {results.results.map((p) => (
                  <li key={p.id} className="flex flex-wrap items-center gap-2 py-2 text-sm" data-testid={`${testId}-candidat`}>
                    <span className="min-w-0 flex-1">
                      <strong className="block text-encre">{p.name}</strong>
                      {p.email && <span className="block text-xs text-texte-discret [overflow-wrap:anywhere]">{p.email}</span>}
                      <span className="block text-xs text-encre-douce">{hubsOf(p)}</span>
                    </span>
                    <button
                      type="button"
                      disabled={other?.id === p.id}
                      onClick={() => {
                        focusAfter.current = "changer";
                        onChoose(p);
                      }}
                      aria-label={`Choisir ${p.name}`}
                      className={`${buttonClass} bg-encre text-sm text-white disabled:cursor-not-allowed disabled:opacity-50`}
                    >
                      {other?.id === p.id ? "Déjà choisie" : "Choisir"}
                    </button>
                  </li>
                ))}
              </ul>
            </>
          )}
        </>
      )}
      <p role="status" className="sr-only">
        {announcement}
      </p>
    </section>
  );
}

export function PeopleMerge({ portee: reach = "reseau" }: { portee?: MergeReach }) {
  const [kept, setKept] = useState<MergeablePerson | null>(null);
  const [wasAbsorbed, setAbsorbed] = useState<MergeablePerson | null>(null);
  const [confirm, setConfirm] = useState(false);
  const [done, setDone] = useState<string | null>(null);
  const [error, setError, nError] = useAlertText();
  const [tour, setTour] = useState(0);
  const [searchRefusal, setSearchRefusal] = useState<ApiError | null>(null);
  const preview = useMergePreview(kept?.id ?? null, wasAbsorbed?.id ?? null, reach);
  const merge = useMerge(reach);

  // La page v1 emportait deux comptes déjà choisis (`?survivor_id=&absorbed_id=`) : on les reprend, relus dans le hub.
  const [params] = useSearchParams();
  const preselection = reach === "hub" ? [params.get("survivor_id"), params.get("absorbed_id")].map((v) => Number(v)).filter((n) => Number.isInteger(n) && n > 0) : [];
  const preselected = usePreselectedMergePeople(preselection);
  const resumption = useRef(false);
  useEffect(() => {
    if (resumption.current || !preselected.data) return;
    resumption.current = true;
    const [survivor, absorbed] = [params.get("survivor_id"), params.get("absorbed_id")].map((v) => preselected.data.find((p) => String(p.id) === v) ?? null);
    if (survivor) setKept(survivor);
    if (absorbed) setAbsorbed(absorbed);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [preselected.data]);
  const title = useRef<HTMLHeadingElement>(null);
  const confirmation = useRef<HTMLDivElement>(null);
  const trigger = useRef<HTMLButtonElement>(null);
  useFocusToArrival("fusion-personnes", title);

  const refusal = isRefusal(preview.error) ? preview.error : searchRefusal;
  const hub = reach === "hub";
  const d = preview.data;

  const request = () => {
    setError(null);
    setConfirm(true);
    window.setTimeout(() => confirmation.current?.focus(), 0);
  };
  const cancel = () => {
    setConfirm(false);
    window.setTimeout(() => trigger.current?.focus(), 0);
  };
  const validate = () => {
    if (!kept || !wasAbsorbed || merge.isPending) return;
    setError(null);
    merge.mutate(
      { survivor_id: kept.id, absorbed_id: wasAbsorbed.id },
      {
        onSuccess: (r) => {
          setDone(r.message);
          setConfirm(false);
          setKept(null);
          setAbsorbed(null);
          setTour((n) => n + 1);
          setSearchRefusal(null);
          window.setTimeout(() => title.current?.focus(), 0);
        },
        onError: (err) => {
          setError(sentenceOf(err));
          setConfirm(false);
          window.setTimeout(() => trigger.current?.focus(), 0);
        },
      },
    );
  };

  const reset = (action: () => void) => {
    setConfirm(false);
    setDone(null);
    setError(null);
    action();
  };

  return (
    <div className="flex min-w-0 max-w-3xl flex-col gap-6" data-testid="fusion-personnes">
      <header className="flex flex-col gap-2">
        <nav aria-label="Fil d'Ariane" className="text-sm text-texte-discret">
          <Link to={hub ? "/hub/settings/adminland" : "/network/hubs"} className={`inline-flex min-h-11 items-center font-bold text-prune underline ${focus}`}>
            {hub ? "Adminland" : "Réseau des hubs"}
          </Link>
        </nav>
        <h1 ref={title} tabIndex={-1} className="m-0 text-[clamp(2rem,6vw,2.9rem)] font-black leading-tight text-encre focus:outline-none">
          Fusionner des personnes
        </h1>
        <p className="m-0 text-encre-douce">
          {hub
            ? "Pour réunir deux comptes en double de ce hub. Un compte est global : si l'une des deux personnes est aussi dans un autre hub, seul un superadmin peut les fusionner. "
            : "Pour réunir deux comptes en double. Un compte est global : la fusion touche tous les hubs de la personne absorbée. "}
          Elle est définitive et ne peut pas être annulée.
        </p>
      </header>

      {done && (
        <p role="status" className="m-0 rounded-xl bg-tuile-lavande px-4 py-3 text-sm font-semibold text-encre" data-testid="fusion-faite">
          {done}
        </p>
      )}

      <Choice
        key={`gardee-${tour}`}
        portee={reach}
        testId="fusion-gardee"
        etiquette="Personne conservée"
        aide="Son compte reste : il reçoit tout l'historique de l'autre."
        chosen={kept}
        other={wasAbsorbed}
        onChoose={(p) => reset(() => setKept(p))}
        onChange={() => reset(() => setKept(null))}
        onRefusal={setSearchRefusal}
      />
      <Choice
        key={`absorbee-${tour}`}
        portee={reach}
        testId="fusion-absorbee"
        etiquette="Personne absorbée"
        aide="Son compte disparaît : tout ce qu'elle a fait passe à la personne conservée."
        chosen={wasAbsorbed}
        other={kept}
        onChoose={(p) => reset(() => setAbsorbed(p))}
        onChange={() => reset(() => setAbsorbed(null))}
        onRefusal={setSearchRefusal}
      />

      {error && (
        <p key={nError} role="alert" className="m-0 text-sm font-semibold text-alerte" data-testid="fusion-erreur">
          {error}
        </p>
      )}

      {refusal ? (
        <p role="alert" className="m-0 text-encre" data-testid="fusion-refus">
          {refusalSentence(refusal, reach)}
        </p>
      ) : preview.isError ? (
        <p role="alert" className="m-0 text-sm font-semibold text-alerte" data-testid="fusion-apercu-erreur">
          {sentenceOf(preview.error)}
        </p>
      ) : preview.isPending && preview.fetchStatus === "fetching" ? (
        <p role="status" className="m-0 text-texte-discret">
          Calcul du récapitulatif…
        </p>
      ) : d && kept && wasAbsorbed ? (
        <section className={`${cardClass} flex flex-col gap-3 px-5 py-4`} aria-labelledby="fusion-recap-t" data-testid="fusion-recap">
          <h2 id="fusion-recap-t" className={subheadingClass}>
            Ce qui sera déplacé
          </h2>
          <p className="m-0 text-sm text-encre-douce">
            En validant, voici ce qui passera de {wasAbsorbed.name} à {kept.name} :
          </p>
          <ul className="m-0 grid list-none gap-1 p-0 text-sm text-encre sm:grid-cols-2" data-testid="fusion-comptes">
            {recapRows(d.preview).map((l) => (
              <li key={l}>{l}</li>
            ))}
          </ul>
          {d.preview.double_paid_hubs.length > 0 && (
            <p className="m-0 rounded-lg bg-tuile-ble p-3 text-sm text-ton-attention" data-testid="fusion-double-paiement">
              Cotisation payée deux fois dans : {d.preview.double_paid_hubs.join(", ")}. La fusion garde les deux paiements visibles sur l'adhésion restante :
              l'avoir éventuel reste un geste manuel.
            </p>
          )}
          <p className="m-0 text-sm text-texte-discret" data-testid="fusion-alias">
            L'adresse {d.absorbed.alias_email} restera un alias du compte conservé : les e-mails transférés continueront d'arriver, mais elle ne permettra plus de
            se connecter.
          </p>
          <p className="m-0 text-sm font-semibold text-alerte">Cette fusion est définitive. Elle ne peut pas être annulée.</p>

          {confirm ? (
            <div
              ref={confirmation}
              tabIndex={-1}
              role="alertdialog"
              aria-labelledby="fusion-confirme-t"
              className="flex flex-col gap-3 rounded-xl border-2 border-alerte/30 bg-tuile-rose p-4 focus:outline-none"
              data-testid="fusion-confirmation"
            >
              <p id="fusion-confirme-t" className="m-0 text-sm font-semibold text-ton-erreur">
                Fusionner {wasAbsorbed.name} dans {kept.name} ? Le compte de {wasAbsorbed.name} disparaîtra et tout ce qui est listé ci-dessus passera à {kept.name}.
                C'est définitif.
              </p>
              <div className="flex flex-wrap gap-2">
                <button
                  type="button"
                  onClick={validate}
                  aria-disabled={merge.isPending || undefined}
                  className={`${buttonClass} border-2 border-alerte bg-white text-alerte aria-disabled:cursor-wait aria-disabled:opacity-70`}
                  data-testid="fusion-valider"
                >
                  {merge.isPending ? "Fusion en cours…" : `Oui, fusionner ${wasAbsorbed.name} dans ${kept.name}`}
                </button>
                <button type="button" onClick={cancel} className={`${buttonClass} border border-encre/20 bg-white text-encre`}>
                  Annuler
                </button>
              </div>
            </div>
          ) : (
            <div>
              <button ref={trigger} type="button" onClick={request} className={`${buttonClass} border-2 border-alerte bg-white text-alerte`} data-testid="fusion-demander">
                Fusionner…
              </button>
            </div>
          )}
        </section>
      ) : null}
    </div>
  );
}
