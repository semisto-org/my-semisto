import { useId, useRef, useState } from "react";
import { Link } from "react-router";
import { ApiError } from "../../api/client";
import { refusCarnet, useCarnets, useEnvoyerDocument, useRetirerProposition, type CarteCarnet, type Proposition } from "../../api/notebooks";
import { RichText } from "../../components/RichText";
import { useAlertText, useAnnouncer } from "../../lib/announce";
import { ConfirmationEnLigne } from "../../ui/ConfirmationEnLigne";
import { Echec, echecInitial } from "../../ui/Echec";
import { useFocusALArrivee } from "../projet/annonceDArrivee";
import "../../styles/carnets.css";
import oxalis from "../../../../app/assets/images/my_semisto/oxalis.webp";

// Les carnets de l'Espace Membre v2, d'après l'écran My Semisto
// (my_semisto/carnets/index.html.erb) : les carnets écrits par des membres, à
// lire en ligne, et « Mes propositions », avec leurs gestes (envoyer son
// document, retirer). Proposer un carnet, les sujets demandés et l'atelier ont
// leurs écrans ; « Gérer les carnets » mène aux réglages du hub.

const pilule =
  "inline-flex min-h-11 items-center gap-1.5 rounded-full border px-4 text-sm font-semibold focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-brand-600";
const pilulePleine = `${pilule} border-brand-600 bg-brand-600 text-white hover:bg-brand-700`;
const piluleClaire = `${pilule} border-loam-200 bg-white text-loam-700 hover:border-brand-600 hover:text-brand-700`;

export function Carnets() {
  const requete = useCarnets();
  const titre = useRef<HTMLHeadingElement>(null);
  const [annonce, annoncer] = useAnnouncer();
  const d = requete.data;
  const refus = requete.error instanceof ApiError ? requete.error : null;
  useFocusALArrivee(d ? "carnets" : refus?.status === 404 ? "sans-fiche" : refus?.status === 403 ? "reserve" : requete.isError ? "erreur" : null, titre);

  if (!d)
    return (
      <div className="flex max-w-2xl flex-col gap-4 pb-10">
        <h1 ref={titre} tabIndex={-1} className="m-0 text-[clamp(2rem,6vw,2.9rem)] font-black leading-tight text-brand-600 focus:outline-none">
          Carnets
        </h1>
        {refus?.status === 404 ? (
          <p className="m-0 rounded-2xl border border-loam-900/10 bg-white p-5 text-loam-700">
            Ton compte n'a pas de fiche membre : l'Espace Membre n'a rien à te montrer.
          </p>
        ) : refus?.status === 403 ? (
          <p className="m-0 rounded-2xl border border-loam-900/10 bg-white p-5 text-loam-700" data-testid="carnets-reserve">
            Les carnets sont réservés aux membres de l'association.{" "}
            <a href="/my/designs" className="font-semibold text-brand-700 underline">
              Voir mes designs
            </a>
          </p>
        ) : echecInitial(requete) ? (
          <Echec quoi="les carnets" requete={requete} testId="carnets-echec" />
        ) : (
          <p role="status" className="m-0 text-loam-600">
            Chargement des carnets…
          </p>
        )}
      </div>
    );

  return (
    <div className="mx-auto max-w-5xl pb-10" data-testid="carnets">
      <section className="mp-hero" data-testid="carnets-entete">
        <div className="mp-hero__text">
          <p className="mh-eyebrow">Les savoirs des membres</p>
          <h1 ref={titre} tabIndex={-1} className="mp-hero__title focus:outline-none">
            Carnets
          </h1>
          <p className="mp-hero__lead">Des carnets écrits par des membres de Semisto, à lire en ligne.</p>
          <div className="mp-hero__actions" data-testid="carnets-actions">
            {d.gerer && (
              <Link to="/hub/reglages/notebooks" className={piluleClaire} data-testid="carnets-manage">
                Gérer les carnets
              </Link>
            )}
            <Link to="/member/notebooks/propose" className={pilulePleine} data-testid="carnets-propose">
              Proposer un carnet
            </Link>
            <Link to="/member/notebooks/requests" className={piluleClaire} data-testid="carnets-requests">
              Sujets demandés
              {d.demandes_ouvertes > 0 && (
                <span className="rounded-full bg-brand-50 px-2 py-0.5 text-xs text-brand-700">
                  {d.demandes_ouvertes}
                  <span className="sr-only"> {d.demandes_ouvertes === 1 ? "ouvert" : "ouverts"}</span>
                </span>
              )}
            </Link>
            {d.atelier !== null && (
              <Link to="/member/notebooks/workshop" className={piluleClaire} data-testid="carnets-workshop">
                Atelier des carnets
                {d.atelier > 0 && (
                  <span className="rounded-full bg-feuille-50 px-2 py-0.5 text-xs text-feuille-700">
                    {d.atelier}
                    <span className="sr-only"> en attente</span>
                  </span>
                )}
              </Link>
            )}
          </div>
        </div>
        <img src={oxalis} alt="" className="mp-hero__pic" width={210} height={262} />
      </section>

      {d.carnets.length === 0 ? (
        <p className="mt-6 rounded-2xl border border-loam-900/10 bg-white p-8 text-center text-sm text-loam-600" data-testid="carnets-empty">
          Aucun carnet n'est encore en ligne. Les premiers arrivent bientôt.
        </p>
      ) : (
        <>
          <p className="mt-6 text-sm font-medium text-loam-600" data-testid="carnets-count">
            {d.carnets.length <= 1 ? `${d.carnets.length} carnet` : `${d.carnets.length} carnets`}
          </p>
          <ul className="mt-3 grid list-none gap-4 p-0 md:grid-cols-2" data-testid="carnets-list">
            {d.carnets.map((c) => (
              <CarteDeCarnet key={c.id} c={c} />
            ))}
          </ul>
        </>
      )}

      {d.propositions.length > 0 && (
        <section className="mt-10" aria-labelledby="mes-propositions" data-testid="my-proposals">
          <h2 id="mes-propositions" className="m-0 text-2xl font-medium text-[var(--mh-prune-ink)] [font-family:var(--font-display)]">
            Mes propositions
          </h2>
          <ul className="mt-3 flex list-none flex-col gap-3 p-0">
            {d.propositions.map((p) => (
              <PropositionDuMembre key={p.id} p={p} annoncer={annoncer} apresRetrait={() => titre.current?.focus()} />
            ))}
          </ul>
        </section>
      )}
      <p role="status" className="sr-only" data-testid="carnets-announce">
        {annonce}
      </p>
    </div>
  );
}

function CarteDeCarnet({ c }: { c: CarteCarnet }) {
  const lien = `/member/notebooks/${c.id}`;
  return (
    <li className="flex min-w-0 flex-col rounded-2xl border border-loam-900/10 bg-white p-5" data-testid="carnet-card">
      <div className="flex items-start gap-3">
        {/* La couverture : la première page du PDF, servie par le portail ; sans aperçu, l'icône. */}
        <Link
          to={lien}
          tabIndex={-1}
          aria-hidden="true"
          className="flex h-32 w-24 flex-none items-center justify-center overflow-hidden rounded-md border border-loam-200 bg-brand-50 text-brand-600 hover:border-brand-600"
          data-testid="carnet-cover"
        >
          {c.couverture ? (
            <img src={c.couverture} alt="" loading="lazy" className="h-full w-full object-cover object-top" data-testid="carnet-cover-image" />
          ) : (
            <Feuillet />
          )}
        </Link>
        <div className="min-w-0">
          <h2
            className="m-0 break-words text-xl font-medium leading-snug [overflow-wrap:anywhere] text-[var(--mh-prune-ink)] [font-family:var(--font-display)]"
            data-testid="carnet-title"
          >
            <Link
              to={lien}
              className="inline-flex min-h-11 min-w-0 max-w-full items-center hover:underline focus-visible:outline-2 focus-visible:outline-brand-600"
            >
              <span className="min-w-0 [overflow-wrap:anywhere]">{c.titre}</span>
            </Link>
          </h2>
          {c.auteurs && (
            <p className="m-0 mt-0.5 text-sm text-loam-600" data-testid="carnet-authors">
              {c.auteurs}
            </p>
          )}
          <p className="m-0 mt-0.5 text-xs text-loam-500">{c.en_ligne}</p>
        </div>
      </div>
      {c.description_html && <RichText html={c.description_html} className="mt-3 text-sm text-loam-700" data-testid="carnet-description" />}
      <div className="mt-auto pt-4">
        <Link to={lien} className={pilulePleine} data-testid="carnet-read">
          <Livre />
          Lire<span className="sr-only"> « {c.titre} »</span>
        </Link>
      </div>
    </li>
  );
}

function PropositionDuMembre({ p, annoncer, apresRetrait }: { p: Proposition; annoncer: (t: string) => void; apresRetrait: () => void }) {
  const id = useId();
  const envoyer = useEnvoyerDocument();
  const retirer = useRetirerProposition();
  const [fichier, setFichier] = useState<File | null>(null);
  const [progres, setProgres] = useState<number | null>(null);
  const [erreurFichier, setErreurFichier] = useState<string | null>(null);
  const [envoye, setEnvoye] = useState<string | null>(null);
  const [confirmer, setConfirmer] = useState(false);
  const [alerte, setAlerte, cleAlerte] = useAlertText();
  const champFichier = useRef<HTMLInputElement>(null);
  const boutonRetirer = useRef<HTMLButtonElement>(null);
  const alerteRef = useRef<HTMLParagraphElement>(null);

  // (R)envoyer son document : l'envoi direct, puis le geste ; le serveur dit sa phrase.
  const envoyerDocument = () => {
    if (envoyer.isPending) return;
    setEnvoye(null);
    if (!fichier) {
      setErreurFichier("Choisis d'abord le fichier de ton document.");
      champFichier.current?.focus();
      return;
    }
    setErreurFichier(null);
    setProgres(0);
    envoyer.mutate(
      { id: p.id, fichier, progres: setProgres },
      {
        onSuccess: (r) => {
          setProgres(null);
          setFichier(null);
          if (champFichier.current) champFichier.current.value = "";
          setEnvoye(r.message);
          annoncer(r.message);
        },
        onError: (e) => {
          setProgres(null);
          const refus = refusCarnet(e);
          setErreurFichier(refus.champs.manuscript ?? refus.message);
          champFichier.current?.focus();
        },
      },
    );
  };

  const retirerProposition = () => {
    if (retirer.isPending) return;
    setAlerte(null);
    retirer.mutate(p.id, {
      onSuccess: (r) => {
        annoncer(r.message);
        apresRetrait();
      },
      onError: (e) => {
        setConfirmer(false);
        setAlerte(refusCarnet(e).message);
        requestAnimationFrame(() => alerteRef.current?.focus());
      },
    });
  };

  return (
    <li id={`proposition-${p.id}`} className="min-w-0 rounded-2xl border border-loam-900/10 bg-white p-5" data-testid="my-proposal" data-stage={p.etape}>
      <p className="m-0 break-words font-semibold text-loam-800 [overflow-wrap:anywhere]">{p.titre}</p>
      <p className="m-0 mt-0.5 text-sm text-loam-600" data-testid="my-proposal-state">
        {p.etat}
      </p>
      {p.etapes && p.atteinte !== null && (
        <ol className="m-0 mt-3 flex list-none flex-wrap items-center gap-x-2 gap-y-1 p-0 text-xs" aria-label="Les étapes" data-testid="my-proposal-steps">
          {p.etapes.map((e, i) => (
            <li key={e} className="flex items-center gap-2" aria-current={i === p.atteinte ? "step" : undefined}>
              <span className={`flex items-center gap-1.5 ${i <= p.atteinte! ? "font-semibold text-feuille-700" : "text-loam-500"}`}>
                <span
                  aria-hidden="true"
                  className={`h-2 w-2 rounded-full ${i < p.atteinte! ? "bg-feuille-600" : i === p.atteinte ? "bg-brand-600" : "bg-loam-200"}`}
                />
                {e}
                {i < p.atteinte! && <span className="sr-only"> (faite)</span>}
              </span>
              {i < p.etapes!.length - 1 && (
                <span aria-hidden="true" className="text-loam-300">
                  ·
                </span>
              )}
            </li>
          ))}
        </ol>
      )}
      {p.mot && (
        <p className="m-0 mt-3 rounded-lg bg-loam-50 px-3 py-2 text-sm text-loam-700" data-testid="my-proposal-note">
          <span className="font-semibold">Le mot du comité :</span> « {p.mot} »
        </p>
      )}
      {alerte && (
        <p key={cleAlerte} ref={alerteRef} tabIndex={-1} role="alert" className="m-0 mt-3 rounded-xl bg-danger-50 px-4 py-3 text-sm font-semibold text-danger-700 focus:outline-none">
          {alerte}
        </p>
      )}
      {p.envoi && (
        <form
          noValidate
          className="mt-3 flex flex-col gap-2"
          data-testid="my-proposal-manuscript"
          onSubmit={(e) => {
            e.preventDefault();
            envoyerDocument();
          }}
        >
          <label htmlFor={`${id}-document`} className="text-sm font-semibold text-loam-800">
            Mon document<span className="sr-only"> pour « {p.titre} »</span>
          </label>
          <input
            ref={champFichier}
            id={`${id}-document`}
            type="file"
            accept={p.envoi.accept}
            aria-invalid={erreurFichier ? true : undefined}
            aria-describedby={`${id}-aide${erreurFichier ? ` ${id}-erreur` : ""}`}
            className="block min-h-11 text-sm text-loam-700 file:mr-3 file:min-h-11 file:rounded-full file:border-0 file:bg-brand-50 file:px-4 file:text-sm file:font-semibold file:text-brand-700"
            onChange={(e) => {
              setFichier(e.target.files?.[0] ?? null);
              setErreurFichier(null);
            }}
            data-testid="my-proposal-manuscript-file"
          />
          <p id={`${id}-aide`} className="m-0 text-xs text-loam-600">
            {p.envoi.aide}
          </p>
          {erreurFichier && (
            <p id={`${id}-erreur`} className="m-0 text-sm font-semibold text-danger-700">
              {erreurFichier}
            </p>
          )}
          <div>
            <button type="submit" aria-disabled={envoyer.isPending || undefined} className={`${pilulePleine} aria-disabled:opacity-60`} data-testid="my-proposal-manuscript-submit">
              {envoyer.isPending ? `Envoi en cours${progres !== null ? ` (${Math.round(progres * 100)} %)` : "…"}` : p.envoi.bouton}
            </button>
          </div>
          {envoye && (
            <p className="m-0 text-sm font-semibold text-success-700" data-testid="my-proposal-manuscript-sent">
              {envoye}
            </p>
          )}
        </form>
      )}
      {p.retirer &&
        (confirmer ? (
          <div className="mt-3">
            <ConfirmationEnLigne
              texte="Retirer cette proposition ? Elle sera supprimée, avec ton document s'il y en a un."
              libelle="Retirer ma proposition"
              danger
              envoi={retirer.isPending}
              testId="my-proposal-withdraw-confirm"
              onConfirmer={retirerProposition}
              onAnnuler={() => {
                setConfirmer(false);
                requestAnimationFrame(() => boutonRetirer.current?.focus());
              }}
            />
          </div>
        ) : (
          <button
            ref={boutonRetirer}
            type="button"
            onClick={() => setConfirmer(true)}
            className="mt-2 inline-flex min-h-11 items-center text-sm font-medium text-loam-600 hover:text-danger-700 focus-visible:outline-2 focus-visible:outline-brand-600"
            data-testid="my-proposal-withdraw"
          >
            Retirer<span className="sr-only"> la proposition « {p.titre} »</span>
          </button>
        ))}
    </li>
  );
}

export function Livre() {
  return (
    <svg
      width="16"
      height="16"
      viewBox="0 0 24 24"
      fill="none"
      stroke="currentColor"
      strokeWidth="2"
      strokeLinecap="round"
      strokeLinejoin="round"
      aria-hidden="true"
    >
      <path d="M2 4h6a4 4 0 0 1 4 4v13a3 3 0 0 0-3-3H2zM22 4h-6a4 4 0 0 0-4 4v13a3 3 0 0 1 3-3h7z" />
    </svg>
  );
}

function Feuillet() {
  return (
    <svg
      width="22"
      height="22"
      viewBox="0 0 24 24"
      fill="none"
      stroke="currentColor"
      strokeWidth="2"
      strokeLinecap="round"
      strokeLinejoin="round"
      aria-hidden="true"
    >
      <path d="M14 2H6a2 2 0 0 0-2 2v16a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V8zM14 2v6h6M16 13H8M16 17H8M10 9H8" />
    </svg>
  );
}
