import { useEffect, useRef, useState, type ReactNode } from "react";
import { useNavigate, useParams } from "react-router";
import { ApiError } from "../../api/client";
import {
  euros,
  jourComplet,
  jourLong,
  useGesteProposition,
  useMinimum,
  useModifierDate,
  usePageDate,
  useSupprimerDate,
  type GesteProposition,
  type PageDate,
  type Proposition,
} from "../../api/academyExperience";
import { useMe } from "../../api/me";
import { ACCENT, AccesReserve, Ariane, bouton, carte, ErreurChargement, FormulaireDate, focus, Lien, majuscule, messagesErreur } from "./ExperienceCommun";
import type { EtatRetour } from "./Experience";

// La page d'une date Semisto Experience, d'après l'écran v1
// `/academio/experience/:id/edit` : les propositions reçues (retenir, ce qui
// crée la session et décline les autres ; décliner ; régler le minimum ;
// annuler la session retenue), le formulaire de la date, et sa suppression tant
// qu'aucune proposition n'est arrivée.

const petitBouton = `inline-flex min-h-11 items-center justify-center rounded-full border border-encre/20 px-4 text-sm font-bold text-encre aria-disabled:opacity-60 ${focus}`;

// Les refus du serveur sur une proposition, dans les mots de la v1.
const REFUS: Record<string, string> = {
  proposal_not_submitted: "Cette proposition n'est plus à examiner.",
  proposal_slot_taken: "Une proposition a déjà été retenue pour cette date.",
  proposal_not_cancellable: "Cette session n'est pas à annuler.",
};

export function ExperienceDate() {
  const { id: brut } = useParams();
  const id = Number(brut);
  const me = useMe();
  const lentille = me.data ? me.data.grants.includes("academio") : null;
  const page = usePageDate(id, lentille === true && Number.isInteger(id));
  const titre = useRef<HTMLHeadingElement>(null);
  const [annonce, setAnnonce] = useState("");

  const refuse = lentille === false || (page.error instanceof ApiError && page.error.status === 403);
  const absent = !Number.isInteger(id) || (page.error instanceof ApiError && page.error.status === 404);
  const p = page.data;

  return (
    <div className="flex max-w-[1280px] flex-col gap-6">
      <Ariane
        miettes={[
          { libelle: "Academy", vers: "/academy" },
          { libelle: "Experience", vers: p ? p.liens.calendrier.slice(4) : "/academy/experience" },
          { libelle: p ? majuscule(jourComplet(p.date.date)) : "Date" },
        ]}
      />
      {refuse ? (
        <AccesReserve />
      ) : absent ? (
        <div role="alert" className={`${carte} p-6`}>
          <h1 className="m-0 text-xl font-black text-encre">Date introuvable</h1>
          <p className="mb-0 mt-2 text-encre-douce">Elle a peut-être été supprimée, ou appartient à un autre hub.</p>
        </div>
      ) : page.isPending ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement de la date…
        </p>
      ) : page.isError || !p ? (
        <ErreurChargement quoi="la date" reessayer={() => void page.refetch()} />
      ) : (
        <>
          <header className="flex flex-col gap-1">
            <p className="m-0 text-xs font-bold uppercase tracking-[0.13em] text-texte-discret">Date Semisto Experience</p>
            <h1 ref={titre} tabIndex={-1} className="m-0 text-[clamp(1.9rem,5vw,2.6rem)] font-black leading-tight focus:outline-none" style={{ color: ACCENT }}>
              {majuscule(jourComplet(p.date.date))}
            </h1>
            <p className="m-0 text-encre-douce">{p.date.etat_libelle}</p>
          </header>
          <p role="status" className="m-0 font-bold text-encre">
            {annonce}
          </p>
          <Propositions page={p} annoncer={setAnnonce} />
          <Reglages key={`${p.date.id}-${p.date.statut}`} page={p} />
          {p.supprimable && <Suppression page={p} />}
        </>
      )}
    </div>
  );
}

// ── Les propositions ────────────────────────────────────────────────────────

function Propositions({ page: p, annoncer }: { page: PageDate; annoncer: (s: string) => void }) {
  const geste = useGesteProposition();
  const [erreur, setErreur] = useState("");
  const [aFocaliser, setAFocaliser] = useState<string | null>(null);
  const cibles = useRef(new Map<string, HTMLElement>());
  const cible = (cle: string) => (el: HTMLElement | null) => {
    if (el) cibles.current.set(cle, el);
    else cibles.current.delete(cle);
  };
  useEffect(() => {
    if (!aFocaliser) return;
    const el = cibles.current.get(aFocaliser);
    if (el) {
      el.focus();
      setAFocaliser(null);
    }
  });

  const agir = (x: { id: number; titre: string }, g: GesteProposition, apres: () => void) => {
    if (geste.isPending) return;
    setErreur("");
    geste.mutate(
      { id: x.id, geste: g },
      {
        onSuccess: () => {
          apres();
          annoncer(
            g === "select"
              ? `« ${x.titre} » est retenue : la session est créée.`
              : g === "decline"
                ? `« ${x.titre} » est déclinée.`
                : `La session « ${x.titre} » est annulée : les inscrits sont prévenus.`,
          );
          setAFocaliser(g === "select" ? "session" : g === "decline" ? `proposition-${x.id}` : "propositions");
        },
        onError: (e) => {
          const code = e instanceof ApiError ? e.code : "";
          setErreur(REFUS[code] ?? "Le geste n'a pas abouti. Réessaie.");
        },
      },
    );
  };

  const r = p.session_retenue;
  return (
    <section aria-labelledby="propositions-titre" className="flex max-w-3xl flex-col gap-3">
      <h2 id="propositions-titre" ref={cible("propositions")} tabIndex={-1} className="m-0 text-xl font-black text-encre focus:outline-none">
        Propositions
      </h2>
      {p.session && (
        <p className="m-0 text-encre-douce">
          Session créée :{" "}
          <Lien url={p.session.url} ref={cible("session")} className={`inline-flex min-h-11 items-center font-bold text-prune underline ${focus}`}>
            {p.session.nom}
          </Lien>
        </p>
      )}
      {r?.annulee_le ? (
        <p className="m-0 font-bold text-encre">Session annulée le {jourLong(r.annulee_le)}.</p>
      ) : r?.annulable ? (
        <Remplissage retenue={r} occupe={geste.isPending} annuler={(apres) => agir({ id: r.proposition_id, titre: r.titre }, "cancel", apres)} />
      ) : null}
      {erreur && (
        <p role="alert" className="m-0 font-bold text-encre">
          {erreur}
        </p>
      )}
      {p.propositions.length === 0 ? (
        <p className="m-0 rounded-2xl border border-dashed border-encre/20 px-4 py-6 text-center text-sm text-texte-discret">Aucune proposition sur cette date pour l'instant.</p>
      ) : (
        <ul className="m-0 flex list-none flex-col gap-3 p-0">
          {p.propositions.map((x) => (
            <li key={x.id}>
              <CarteProposition x={x} titreRef={cible(`proposition-${x.id}`)} occupe={geste.isPending} agir={agir} annoncer={annoncer} />
            </li>
          ))}
        </ul>
      )}
    </section>
  );
}

function Remplissage({
  retenue: r,
  occupe,
  annuler,
}: {
  retenue: NonNullable<PageDate["session_retenue"]>;
  occupe: boolean;
  annuler: (apres: () => void) => void;
}) {
  const [confirmer, setConfirmer] = useState(false);
  const question = useRef<HTMLParagraphElement>(null);
  const declencheur = useRef<HTMLButtonElement>(null);
  const inscrits = r.inscrits ?? 0;
  return (
    <div className={`${carte} flex flex-col gap-3 px-4 py-3`}>
      <div className="flex flex-wrap items-center gap-3">
        <span className={`text-sm tabular-nums ${r.sous_minimum ? "font-bold text-ton-attention" : "text-encre-douce"}`}>
          {inscrits === 0 ? "Aucun inscrit" : inscrits === 1 ? "1 inscrit" : `${inscrits} inscrits`} pour un minimum de {r.minimum}
        </span>
        {!confirmer && (
          <button
            ref={declencheur}
            type="button"
            onClick={() => {
              setConfirmer(true);
              window.requestAnimationFrame(() => question.current?.focus());
            }}
            className={petitBouton}
          >
            Annuler la session
          </button>
        )}
      </div>
      {confirmer && (
        <div className="flex flex-col gap-2 rounded-xl border border-alerte/30 bg-tuile-rose p-3">
          <p ref={question} tabIndex={-1} className="m-0 font-bold text-encre focus:outline-none">
            Annuler la session ? {inscrits === 0 ? "Aucune inscription à annuler" : inscrits === 1 ? "L'inscription est annulée" : `Les ${inscrits} inscriptions sont annulées`}, les paiements en ligne remboursés, et chacun est prévenu par email.
          </p>
          <div className="flex flex-wrap gap-2">
            <button type="button" onClick={() => annuler(() => setConfirmer(false))} aria-disabled={occupe || undefined} className={`${bouton} border-2 border-alerte bg-white text-alerte`}>
              {occupe ? "Annulation…" : "Annuler la session"}
            </button>
            <button
              type="button"
              onClick={() => {
                setConfirmer(false);
                window.requestAnimationFrame(() => declencheur.current?.focus());
              }}
              className={petitBouton}
            >
              Garder la session
            </button>
          </div>
        </div>
      )}
    </div>
  );
}

type PropsCarte = {
  x: Proposition;
  titreRef: (el: HTMLElement | null) => void;
  occupe: boolean;
  agir: (x: { id: number; titre: string }, g: GesteProposition, apres: () => void) => void;
  annoncer: (s: string) => void;
};

function CarteProposition({ x, titreRef, occupe, agir, annoncer }: PropsCarte) {
  const [retenir, setRetenir] = useState(false);
  const question = useRef<HTMLParagraphElement>(null);
  const declencheur = useRef<HTMLButtonElement>(null);
  const attenuee = x.statut === "declined" || x.statut === "withdrawn";
  const membre = x.adhesion.cle === "member";
  return (
    <article aria-labelledby={`proposition-${x.id}-titre`} data-testid="proposition" className={`${carte} p-4 sm:p-5 ${attenuee ? "bg-fond-vide" : ""}`}>
      <div className="flex flex-wrap items-start justify-between gap-3">
        <div className="min-w-0">
          <h3 id={`proposition-${x.id}-titre`} ref={titreRef} tabIndex={-1} className="m-0 break-words text-lg font-black text-encre focus:outline-none">
            {x.titre}
          </h3>
          <p className="m-0 mt-0.5 flex flex-wrap items-center gap-2 text-sm text-encre-douce">
            <span>{x.formateur}</span>
            <span
              className={`rounded-full px-2 py-0.5 text-xs font-bold ring-1 ring-inset ${
                membre ? "bg-tuile-pousse text-ton-succes ring-ton-succes/20" : "bg-tuile-ble text-ton-attention ring-ton-attention/20"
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
          {x.minimum_reglable && <Minimum x={x} annoncer={annoncer} />}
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
            <Detail key={d.libelle} terme={d.libelle}>
              <p className="m-0 whitespace-pre-line break-words">{d.texte}</p>
            </Detail>
          ))}
          {x.frais.length > 0 && (
            <Detail terme="Frais prévus">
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
          {retenir ? (
            <div className="flex flex-col gap-2 rounded-xl border border-encre/14 bg-fond-vide p-3">
              <p ref={question} tabIndex={-1} className="m-0 font-bold text-encre focus:outline-none">
                Retenir cette proposition crée la session et décline les autres propositions de la date. Continuer ?
              </p>
              <div className="flex flex-wrap gap-2">
                <button
                  type="button"
                  onClick={() => agir(x, "select", () => setRetenir(false))}
                  aria-disabled={occupe || undefined}
                  aria-label={`Retenir « ${x.titre} »`}
                  className={`${bouton} bg-encre text-white`}
                >
                  {occupe ? "Création de la session…" : "Retenir"}
                </button>
                <button
                  type="button"
                  onClick={() => {
                    setRetenir(false);
                    window.requestAnimationFrame(() => declencheur.current?.focus());
                  }}
                  className={petitBouton}
                >
                  Annuler
                </button>
              </div>
            </div>
          ) : (
            <div className="flex flex-wrap gap-3">
              {x.retenable && (
                <button
                  ref={declencheur}
                  type="button"
                  onClick={() => {
                    setRetenir(true);
                    window.requestAnimationFrame(() => question.current?.focus());
                  }}
                  aria-label={`Retenir « ${x.titre} »`}
                  className={`${bouton} bg-encre text-white`}
                >
                  Retenir
                </button>
              )}
              {x.declinable && (
                <button
                  type="button"
                  onClick={() => agir(x, "decline", () => undefined)}
                  aria-disabled={occupe || undefined}
                  aria-label={`Décliner « ${x.titre} »`}
                  className={petitBouton}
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

function Detail({ terme, children }: { terme: string; children: ReactNode }) {
  return (
    <div>
      <p className="m-0 text-texte-discret">{terme}</p>
      {children}
    </div>
  );
}

// Le minimum de participants : Semisto le fixe (convention v2), la coordination l'ajuste.
function Minimum({ x, annoncer }: { x: Proposition; annoncer: (s: string) => void }) {
  const [valeur, setValeur] = useState(String(x.minimum));
  const [erreur, setErreur] = useState("");
  const regler = useMinimum();
  const id = `minimum-${x.id}`;
  return (
    <form
      noValidate
      className="mt-1.5 flex flex-wrap items-end gap-2"
      onSubmit={(e) => {
        e.preventDefault();
        if (regler.isPending) return;
        setErreur("");
        const n = Number(valeur);
        if (!Number.isInteger(n) || n < 1) {
          setErreur("Le minimum est un nombre entier, au moins 1.");
          return;
        }
        regler.mutate(
          { id: x.id, minimum: n },
          {
            onSuccess: () => annoncer(`« ${x.titre} » est mise à jour.`),
            onError: (err) => setErreur(messagesErreur(err, "Le minimum n'est pas enregistré. Réessaie.").join(" ")),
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
          value={valeur}
          onChange={(e) => setValeur(e.target.value)}
          aria-invalid={erreur ? true : undefined}
          aria-describedby={erreur ? `${id}-erreur` : undefined}
          className={`min-h-11 w-20 rounded-xl border border-encre/20 bg-white px-2 text-[15px] ${focus}`}
        />
      </div>
      <button type="submit" aria-disabled={regler.isPending || undefined} aria-label={`Enregistrer le minimum de « ${x.titre} »`} className={petitBouton}>
        Enregistrer
      </button>
      {erreur && (
        <p id={`${id}-erreur`} role="alert" className="m-0 w-full text-sm font-bold text-encre">
          {erreur}
        </p>
      )}
    </form>
  );
}

// ── La date ────────────────────────────────────────────────────────────────

function Reglages({ page: p }: { page: PageDate }) {
  const modifier = useModifierDate(p.date.id);
  const [erreurs, setErreurs] = useState<string[]>([]);
  const navigate = useNavigate();
  const d = p.date;
  return (
    <section aria-labelledby="date-reglages" className={`${carte} max-w-2xl p-4 sm:p-6`}>
      <h2 id="date-reglages" className="m-0 mb-4 text-xl font-black text-encre">
        La date
      </h2>
      <FormulaireDate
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
        enCours={modifier.isPending}
        erreurs={erreurs}
        envoyer={(ecrite) => {
          setErreurs([]);
          modifier.mutate(ecrite, {
            // Comme la v1 : retour au calendrier de son année, sur sa ligne.
            onSuccess: (r) => {
              const date = String(r.experience_slot.date);
              const etat: EtatRetour = { annonce: `Date du ${jourLong(date)} enregistrée.`, date: d.id };
              navigate(`/academy/experience?year=${date.slice(0, 4)}`, { state: etat });
            },
            onError: (e) => setErreurs(messagesErreur(e, "La date n'est pas enregistrée. Réessaie.")),
          });
        }}
      />
    </section>
  );
}

function Suppression({ page: p }: { page: PageDate }) {
  const supprimer = useSupprimerDate(p.date.id);
  const [confirmer, setConfirmer] = useState(false);
  const [erreur, setErreur] = useState("");
  const question = useRef<HTMLHeadingElement>(null);
  const declencheur = useRef<HTMLButtonElement>(null);
  const navigate = useNavigate();
  return (
    <section aria-labelledby="date-supprimer" className="flex max-w-2xl flex-col gap-2">
      {confirmer ? (
        <div className="flex flex-col gap-2 rounded-2xl border border-alerte/30 bg-tuile-rose p-4">
          <h2 id="date-supprimer" ref={question} tabIndex={-1} className="m-0 text-lg font-black text-encre focus:outline-none">
            Supprimer cette date ?
          </h2>
          <p className="m-0 text-encre">La date disparaît du calendrier Semisto Experience. Pour la garder visible sans la proposer, ferme-la plutôt.</p>
          {erreur && (
            <p role="alert" className="m-0 font-bold text-encre">
              {erreur}
            </p>
          )}
          <div className="flex flex-wrap gap-2">
            <button
              type="button"
              aria-disabled={supprimer.isPending || undefined}
              onClick={() => {
                if (supprimer.isPending) return;
                setErreur("");
                supprimer.mutate(undefined, {
                  onSuccess: () => {
                    const etat: EtatRetour = { annonce: `Date du ${jourLong(p.date.date)} supprimée.` };
                    navigate(`/academy/experience?year=${p.date.date.slice(0, 4)}`, { state: etat });
                  },
                  onError: (e) =>
                    setErreur(
                      e instanceof ApiError && e.status === 409
                        ? "Cette date a reçu des propositions : ferme-la plutôt que de la supprimer."
                        : "La date n'est pas supprimée. Réessaie.",
                    ),
                });
              }}
              className={`${bouton} border-2 border-alerte bg-white text-alerte`}
            >
              {supprimer.isPending ? "Suppression…" : "Supprimer la date"}
            </button>
            <button
              type="button"
              onClick={() => {
                setConfirmer(false);
                window.requestAnimationFrame(() => declencheur.current?.focus());
              }}
              className={petitBouton}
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
            ref={declencheur}
            type="button"
            onClick={() => {
              setConfirmer(true);
              window.requestAnimationFrame(() => question.current?.focus());
            }}
            className={`${petitBouton.replace("border border-encre/20", "border-2 border-alerte bg-white").replace("text-encre", "text-alerte")} self-start`}
          >
            Supprimer la date
          </button>
        </>
      )}
    </section>
  );
}
