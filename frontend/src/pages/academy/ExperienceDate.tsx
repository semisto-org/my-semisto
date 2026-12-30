import { useEffect, useRef, useState, type ReactNode } from "react";
import { useNavigate, useParams } from "react-router";
import { ApiError } from "../../api/client";
import {
  euros,
  fullDay,
  longDay,
  useProposalAction,
  useMinimum,
  useEditDate,
  usePageDate,
  useDeleteDate,
  type ProposalAction,
  type PageDate,
  type Proposal,
} from "../../api/academyExperience";
import { useMe } from "../../api/me";
import { BookedAccess, Ariane, button as buttonClass, card as cardClass, LoadingError, DateForm, focus, AppLink, uppercase, errorMessages } from "./ExperienceShared";
import type { BackState } from "./Experience";

// La page d'une date Semisto Experience, d'après l'écran v1
// `/academio/experience/:id/edit` : les propositions reçues (retenir, ce qui
// crée la session et décline les autres ; décliner ; régler le minimum ;
// annuler la session retenue), le formulaire de la date, et sa suppression tant
// qu'aucune proposition n'est arrivée.

const smallButtonClass = `inline-flex min-h-11 items-center justify-center rounded-full border border-encre/20 px-4 text-sm font-bold text-encre aria-disabled:opacity-60 ${focus}`;

// Les refus du serveur sur une proposition, dans les mots de la v1.
const REFUSAL: Record<string, string> = {
  proposal_not_submitted: "Cette proposition n'est plus à examiner.",
  proposal_slot_taken: "Une proposition a déjà été retenue pour cette date.",
  proposal_not_cancellable: "Cette session n'est pas à annuler.",
};

export function ExperienceDate() {
  const { id: raw } = useParams();
  const id = Number(raw);
  const me = useMe();
  const lens = me.data ? me.data.grants.includes("academio") : null;
  const page = usePageDate(id, lens === true && Number.isInteger(id));
  const title = useRef<HTMLHeadingElement>(null);
  const [announcement, setAnnouncement] = useState("");

  const refuse = lens === false || (page.error instanceof ApiError && page.error.status === 403);
  const absent = !Number.isInteger(id) || (page.error instanceof ApiError && page.error.status === 404);
  const p = page.data;

  return (
    <div className="flex max-w-page flex-col gap-6">
      <Ariane
        breadcrumbs={[
          { libelle: "Academy", to: "/academy" },
          { libelle: "Experience", to: p ? p.liens.calendrier.slice(4) : "/academy/experience" },
          { libelle: p ? uppercase(fullDay(p.date.date)) : "Date" },
        ]}
      />
      {refuse ? (
        <BookedAccess />
      ) : absent ? (
        <div role="alert" className={`${cardClass} p-6`}>
          <h1 className="m-0 text-xl font-black text-encre">Date introuvable</h1>
          <p className="mb-0 mt-2 text-encre-douce">Elle a peut-être été supprimée, ou appartient à un autre hub.</p>
        </div>
      ) : page.isPending ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement de la date…
        </p>
      ) : page.isError || !p ? (
        <LoadingError quoi="la date" retry={() => void page.refetch()} />
      ) : (
        <>
          <header className="flex flex-col gap-1">
            <p className="m-0 text-xs font-bold uppercase tracking-[0.13em] text-texte-discret">Date Semisto Experience</p>
            <h1 ref={title} tabIndex={-1} className="m-0 text-[clamp(1.9rem,5vw,2.6rem)] font-black leading-tight focus:outline-none">
              {uppercase(fullDay(p.date.date))}
            </h1>
            <p className="m-0 text-encre-douce">{p.date.etat_libelle}</p>
          </header>
          <p role="status" className="m-0 font-bold text-encre">
            {announcement}
          </p>
          <Proposals page={p} announce={setAnnouncement} />
          <Settings key={`${p.date.id}-${p.date.statut}`} page={p} />
          {p.supprimable && <Deletion page={p} />}
        </>
      )}
    </div>
  );
}

// ── Les propositions ────────────────────────────────────────────────────────

function Proposals({ page: p, announce }: { page: PageDate; announce: (s: string) => void }) {
  const action = useProposalAction();
  const [error, setError] = useState("");
  const [toFocus, setToFocus] = useState<string | null>(null);
  const targets = useRef(new Map<string, HTMLElement>());
  const target = (key: string) => (el: HTMLElement | null) => {
    if (el) targets.current.set(key, el);
    else targets.current.delete(key);
  };
  useEffect(() => {
    if (!toFocus) return;
    const el = targets.current.get(toFocus);
    if (el) {
      el.focus();
      setToFocus(null);
    }
  });

  const act = (x: { id: number; titre: string }, g: ProposalAction, after: () => void) => {
    if (action.isPending) return;
    setError("");
    action.mutate(
      { id: x.id, geste: g },
      {
        onSuccess: () => {
          after();
          announce(
            g === "select"
              ? `« ${x.titre} » est retenue : la session est créée.`
              : g === "decline"
                ? `« ${x.titre} » est déclinée.`
                : `La session « ${x.titre} » est annulée : les inscrits sont prévenus.`,
          );
          setToFocus(g === "select" ? "session" : g === "decline" ? `proposition-${x.id}` : "propositions");
        },
        onError: (e) => {
          const code = e instanceof ApiError ? e.code : "";
          setError(REFUSAL[code] ?? "Le geste n'a pas abouti. Réessaie.");
        },
      },
    );
  };

  const r = p.session_retenue;
  return (
    <section aria-labelledby="propositions-titre" className="flex max-w-3xl flex-col gap-3">
      <h2 id="propositions-titre" ref={target("propositions")} tabIndex={-1} className="m-0 text-xl font-black text-encre focus:outline-none">
        Propositions
      </h2>
      {p.session && (
        <p className="m-0 text-encre-douce">
          Session créée :{" "}
          <AppLink url={p.session.url} ref={target("session")} className={`inline-flex min-h-11 items-center font-bold text-prune underline ${focus}`}>
            {p.session.nom}
          </AppLink>
        </p>
      )}
      {r?.annulee_le ? (
        <p className="m-0 font-bold text-encre">Session annulée le {longDay(r.annulee_le)}.</p>
      ) : r?.annulable ? (
        <Fill retained={r} busy={action.isPending} cancel={(after) => act({ id: r.proposition_id, titre: r.titre }, "cancel", after)} />
      ) : null}
      {error && (
        <p role="alert" className="m-0 font-bold text-encre">
          {error}
        </p>
      )}
      {p.propositions.length === 0 ? (
        <p className="m-0 rounded-vide bg-fond-vide px-5 py-6 text-center text-secondaire text-texte-discret">Aucune proposition sur cette date pour l'instant.</p>
      ) : (
        <ul className="m-0 flex list-none flex-col gap-3 p-0">
          {p.propositions.map((x) => (
            <li key={x.id}>
              <ProposalCard x={x} titleRef={target(`proposition-${x.id}`)} busy={action.isPending} agir={act} announce={announce} />
            </li>
          ))}
        </ul>
      )}
    </section>
  );
}

function Fill({
  retained: r,
  busy,
  cancel,
}: {
  retained: NonNullable<PageDate["session_retenue"]>;
  busy: boolean;
  cancel: (after: () => void) => void;
}) {
  const [confirm, setConfirm] = useState(false);
  const question = useRef<HTMLParagraphElement>(null);
  const trigger = useRef<HTMLButtonElement>(null);
  const registrants = r.inscrits ?? 0;
  return (
    <div className={`${cardClass} flex flex-col gap-3 px-4 py-3`}>
      <div className="flex flex-wrap items-center gap-3">
        <span className={`text-sm tabular-nums ${r.sous_minimum ? "font-bold text-ton-attention" : "text-encre-douce"}`}>
          {registrants === 0 ? "Aucun inscrit" : registrants === 1 ? "1 inscrit" : `${registrants} inscrits`} pour un minimum de {r.minimum}
        </span>
        {!confirm && (
          <button
            ref={trigger}
            type="button"
            onClick={() => {
              setConfirm(true);
              window.requestAnimationFrame(() => question.current?.focus());
            }}
            className={smallButtonClass}
          >
            Annuler la session
          </button>
        )}
      </div>
      {confirm && (
        <div className="flex flex-col gap-2 rounded-xl border border-alerte/30 bg-tuile-rose p-3">
          <p ref={question} tabIndex={-1} className="m-0 font-bold text-encre focus:outline-none">
            Annuler la session ? {registrants === 0 ? "Aucune inscription à annuler" : registrants === 1 ? "L'inscription est annulée" : `Les ${registrants} inscriptions sont annulées`}, les paiements en ligne remboursés, et chacun est prévenu par email.
          </p>
          <div className="flex flex-wrap gap-2">
            <button type="button" onClick={() => cancel(() => setConfirm(false))} aria-disabled={busy || undefined} className={`${buttonClass} border-2 border-alerte bg-white text-alerte`}>
              {busy ? "Annulation…" : "Annuler la session"}
            </button>
            <button
              type="button"
              onClick={() => {
                setConfirm(false);
                window.requestAnimationFrame(() => trigger.current?.focus());
              }}
              className={smallButtonClass}
            >
              Garder la session
            </button>
          </div>
        </div>
      )}
    </div>
  );
}

type CardProps = {
  x: Proposal;
  titleRef: (el: HTMLElement | null) => void;
  busy: boolean;
  agir: (x: { id: number; titre: string }, g: ProposalAction, after: () => void) => void;
  announce: (s: string) => void;
};

function ProposalCard({ x, titleRef, busy, agir: act, announce }: CardProps) {
  const [retain, setRetain] = useState(false);
  const question = useRef<HTMLParagraphElement>(null);
  const trigger = useRef<HTMLButtonElement>(null);
  const dimmed = x.statut === "declined" || x.statut === "withdrawn";
  const member = x.adhesion.cle === "member";
  return (
    <article aria-labelledby={`proposition-${x.id}-titre`} data-testid="proposition" className={`${cardClass} p-4 sm:p-5 ${dimmed ? "bg-fond-vide" : ""}`}>
      <div className="flex flex-wrap items-start justify-between gap-3">
        <div className="min-w-0">
          <h3 id={`proposition-${x.id}-titre`} ref={titleRef} tabIndex={-1} className="m-0 break-words text-lg font-black text-encre focus:outline-none">
            {x.titre}
          </h3>
          <p className="m-0 mt-0.5 flex flex-wrap items-center gap-2 text-sm text-encre-douce">
            <span>{x.formateur}</span>
            <span
              className={`rounded-full px-2 py-0.5 text-xs font-bold ring-1 ring-inset ${
                member ? "bg-tuile-pousse text-ton-succes ring-ton-succes/20" : "bg-tuile-ble text-ton-attention ring-ton-attention/20"
              }`}
            >
              {x.adhesion.libelle}
            </span>
          </p>
        </div>
        <span className="rounded-full bg-tuile-lavande px-2.5 py-0.5 text-xs font-bold text-encre-douce">{x.statut_libelle}</span>
      </div>

      <p className="mb-0 mt-3 whitespace-pre-line break-words text-sm text-encre">{x.resume}</p>

      <dl className="m-0 mt-4 grid grid-cols-1 gap-x-6 gap-y-2 text-sm sm:grid-cols-3">
        <div>
          <dt className="text-texte-discret">Groupe</dt>
          <dd className="m-0 font-bold tabular-nums text-encre">
            {x.minimum} à {x.maximum} personnes
          </dd>
          {x.minimum_reglable && <Minimum x={x} announce={announce} />}
        </div>
        <div>
          <dt className="text-texte-discret">Prix par participant</dt>
          <dd className="m-0 font-bold tabular-nums text-encre">{euros(x.prix_cents)}</dd>
        </div>
        <div>
          <dt className="text-texte-discret">Frais prévus</dt>
          <dd className="m-0 font-bold tabular-nums text-encre">{euros(x.frais_cents)}</dd>
        </div>
      </dl>

      <details className="mt-3 text-sm">
        <summary className={`inline-flex min-h-11 cursor-pointer items-center font-bold text-prune ${focus}`}>
          Voir le détail<span className="sr-only">{`, ${x.titre}`}</span>
        </summary>
        <div className="mt-2 flex flex-col gap-3 text-encre">
          {x.details.map((d) => (
            <Detail key={d.libelle} term={d.libelle}>
              <p className="m-0 whitespace-pre-line break-words">{d.texte}</p>
            </Detail>
          ))}
          {x.frais.length > 0 && (
            <Detail term="Frais prévus">
              <ul className="m-0 pl-5">
                {x.frais.map((f, i) => (
                  <li key={i}>
                    {f.libelle} · <span className="tabular-nums">{euros(f.montant_cents)}</span>
                  </li>
                ))}
              </ul>
            </Detail>
          )}
          <p className="m-0 break-words">
            <span className="text-texte-discret">Rémunération :</span> {x.remuneration} · {x.facturation_nom}
            {x.facturation_numero ? ` · ${x.facturation_numero}` : ""}
          </p>
          <p className="m-0 break-words">
            <span className="text-texte-discret">Contact public :</span> {x.contact}
            {x.telephone ? ` · ${x.telephone}` : ""}
          </p>
          <p className="m-0 text-texte-discret">{x.convention}</p>
        </div>
      </details>

      {(x.retenable || x.declinable) && (
        <div className="mt-4 flex flex-col gap-3 border-t border-encre/10 pt-4">
          {retain ? (
            <div className="flex flex-col gap-2 rounded-xl border border-encre/14 bg-fond-vide p-3">
              <p ref={question} tabIndex={-1} className="m-0 font-bold text-encre focus:outline-none">
                Retenir cette proposition crée la session et décline les autres propositions de la date. Continuer ?
              </p>
              <div className="flex flex-wrap gap-2">
                <button
                  type="button"
                  onClick={() => act(x, "select", () => setRetain(false))}
                  aria-disabled={busy || undefined}
                  aria-label={`Retenir « ${x.titre} »`}
                  className={`${buttonClass} bg-encre text-white`}
                >
                  {busy ? "Création de la session…" : "Retenir"}
                </button>
                <button
                  type="button"
                  onClick={() => {
                    setRetain(false);
                    window.requestAnimationFrame(() => trigger.current?.focus());
                  }}
                  className={smallButtonClass}
                >
                  Annuler
                </button>
              </div>
            </div>
          ) : (
            <div className="flex flex-wrap gap-3">
              {x.retenable && (
                <button
                  ref={trigger}
                  type="button"
                  onClick={() => {
                    setRetain(true);
                    window.requestAnimationFrame(() => question.current?.focus());
                  }}
                  aria-label={`Retenir « ${x.titre} »`}
                  className={`${buttonClass} bg-encre text-white`}
                >
                  Retenir
                </button>
              )}
              {x.declinable && (
                <button
                  type="button"
                  onClick={() => act(x, "decline", () => undefined)}
                  aria-disabled={busy || undefined}
                  aria-label={`Décliner « ${x.titre} »`}
                  className={smallButtonClass}
                >
                  Décliner
                </button>
              )}
            </div>
          )}
        </div>
      )}
    </article>
  );
}

function Detail({ term, children }: { term: string; children: ReactNode }) {
  return (
    <div>
      <p className="m-0 text-texte-discret">{term}</p>
      {children}
    </div>
  );
}

// Le minimum de participants : Semisto le fixe (convention v2), la coordination l'ajuste.
function Minimum({ x, announce }: { x: Proposal; announce: (s: string) => void }) {
  const [value, setValue] = useState(String(x.minimum));
  const [error, setError] = useState("");
  const settle = useMinimum();
  const id = `minimum-${x.id}`;
  return (
    <form
      noValidate
      className="mt-1.5 flex flex-wrap items-end gap-2"
      onSubmit={(e) => {
        e.preventDefault();
        if (settle.isPending) return;
        setError("");
        const n = Number(value);
        if (!Number.isInteger(n) || n < 1) {
          setError("Le minimum est un nombre entier, au moins 1.");
          return;
        }
        settle.mutate(
          { id: x.id, minimum: n },
          {
            onSuccess: () => announce(`« ${x.titre} » est mise à jour.`),
            onError: (err) => setError(errorMessages(err, "Le minimum n'est pas enregistré. Réessaie.").join(" ")),
          },
        );
      }}
    >
      <div className="flex flex-col gap-1">
        <label htmlFor={id} className="text-xs text-encre-douce">
          Minimum fixé par Semisto
        </label>
        <input
          id={id}
          type="number"
          inputMode="numeric"
          min={1}
          value={value}
          onChange={(e) => setValue(e.target.value)}
          aria-invalid={error ? true : undefined}
          aria-describedby={error ? `${id}-erreur` : undefined}
          className={`min-h-11 w-20 rounded-xl border border-encre/20 bg-white px-2 text-[15px] ${focus}`}
        />
      </div>
      <button type="submit" aria-disabled={settle.isPending || undefined} aria-label={`Enregistrer le minimum de « ${x.titre} »`} className={smallButtonClass}>
        Enregistrer
      </button>
      {error && (
        <p id={`${id}-erreur`} role="alert" className="m-0 w-full text-sm font-bold text-encre">
          {error}
        </p>
      )}
    </form>
  );
}

// ── La date ────────────────────────────────────────────────────────────────

function Settings({ page: p }: { page: PageDate }) {
  const edit = useEditDate(p.date.id);
  const [errors, setErrors] = useState<string[]>([]);
  const navigate = useNavigate();
  const d = p.date;
  return (
    <section aria-labelledby="date-reglages" className={`${cardClass} max-w-2xl p-4 sm:p-6`}>
      <h2 id="date-reglages" className="m-0 mb-4 text-xl font-black text-encre">
        La date
      </h2>
      <DateForm
        depart={{
          date: d.date,
          debut: d.debut,
          fin: d.fin,
          type_id: d.type_id,
          lieu_id: d.lieu_id,
          theme: d.theme,
          date_limite: d.date_limite ?? "",
          notes: d.notes,
          fermee: d.statut === "closed",
        }}
        types={p.types}
        lieux={p.lieux}
        fermable={d.fermable}
        libelle="La date"
        enregistrer="Enregistrer"
        inProgress={edit.isPending}
        erreurs={errors}
        envoyer={(written) => {
          setErrors([]);
          edit.mutate(written, {
            // Comme la v1 : retour au calendrier de son année, sur sa ligne.
            onSuccess: (r) => {
              const date = String(r.experience_slot.date);
              const state: BackState = { annonce: `Date du ${longDay(date)} enregistrée.`, date: d.id };
              navigate(`/academy/experience?year=${date.slice(0, 4)}`, { state: state });
            },
            onError: (e) => setErrors(errorMessages(e, "La date n'est pas enregistrée. Réessaie.")),
          });
        }}
      />
    </section>
  );
}

function Deletion({ page: p }: { page: PageDate }) {
  const remove = useDeleteDate(p.date.id);
  const [confirm, setConfirm] = useState(false);
  const [error, setError] = useState("");
  const question = useRef<HTMLHeadingElement>(null);
  const trigger = useRef<HTMLButtonElement>(null);
  const navigate = useNavigate();
  return (
    <section aria-labelledby="date-supprimer" className="flex max-w-2xl flex-col gap-2">
      {confirm ? (
        <div className="flex flex-col gap-2 rounded-2xl border border-alerte/30 bg-tuile-rose p-4">
          <h2 id="date-supprimer" ref={question} tabIndex={-1} className="m-0 text-lg font-black text-encre focus:outline-none">
            Supprimer cette date ?
          </h2>
          <p className="m-0 text-encre">La date disparaît du calendrier Semisto Experience. Pour la garder visible sans la proposer, ferme-la plutôt.</p>
          {error && (
            <p role="alert" className="m-0 font-bold text-encre">
              {error}
            </p>
          )}
          <div className="flex flex-wrap gap-2">
            <button
              type="button"
              aria-disabled={remove.isPending || undefined}
              onClick={() => {
                if (remove.isPending) return;
                setError("");
                remove.mutate(undefined, {
                  onSuccess: () => {
                    const state: BackState = { annonce: `Date du ${longDay(p.date.date)} supprimée.` };
                    navigate(`/academy/experience?year=${p.date.date.slice(0, 4)}`, { state: state });
                  },
                  onError: (e) =>
                    setError(
                      e instanceof ApiError && e.status === 409
                        ? "Cette date a reçu des propositions : ferme-la plutôt que de la supprimer."
                        : "La date n'est pas supprimée. Réessaie.",
                    ),
                });
              }}
              className={`${buttonClass} border-2 border-alerte bg-white text-alerte`}
            >
              {remove.isPending ? "Suppression…" : "Supprimer la date"}
            </button>
            <button
              type="button"
              onClick={() => {
                setConfirm(false);
                window.requestAnimationFrame(() => trigger.current?.focus());
              }}
              className={smallButtonClass}
            >
              Annuler
            </button>
          </div>
        </div>
      ) : (
        <>
          <h2 id="date-supprimer" className="sr-only">
            Supprimer cette date
          </h2>
          <button
            ref={trigger}
            type="button"
            onClick={() => {
              setConfirm(true);
              window.requestAnimationFrame(() => question.current?.focus());
            }}
            className={`${smallButtonClass.replace("border border-encre/20", "border-2 border-alerte bg-white").replace("text-encre", "text-alerte")} self-start`}
          >
            Supprimer la date
          </button>
        </>
      )}
    </section>
  );
}
