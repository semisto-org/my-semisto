import { useId, useRef, useState } from "react";
import { Link } from "react-router";
import { ApiError } from "../../api/client";
import { notebookRefusal, useNotebooks, useSendDocument, useRemoveProposal, type NotebookCard, type Proposal } from "../../api/notebooks";
import { RichText } from "../../components/RichText";
import { useAlertText, useAnnouncer } from "../../lib/announce";
import { ConfirmationOnline } from "../../ui/InlineConfirmation";
import { Failure, initialFailure } from "../../ui/Failure";
import { useFocusToArrival } from "../project/arrivalAnnouncement";
import { useFocusAfterRender } from "./notebooksShared";
import "../../styles/notebooks.css";
import oxalis from "../../../../app/assets/images/my_semisto/oxalis.webp";

// Les carnets de l'Espace Membre v2, d'après l'écran My Semisto
// (my_semisto/carnets/index.html.erb) : les carnets écrits par des membres, à
// lire en ligne, et « Mes propositions », avec leurs gestes (envoyer son
// document, retirer). Proposer un carnet, les sujets demandés et l'atelier ont
// leurs écrans ; « Gérer les carnets » mène aux réglages du hub.

const pillClass =
  "inline-flex min-h-11 items-center gap-1.5 rounded-full border px-4 text-sm font-semibold focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune";
const fullPillClass = `${pillClass} border-encre bg-encre text-white hover:bg-encre-douce`;
const lightPillClass = `${pillClass} border-encre/10 bg-white text-encre-douce hover:border-prune hover:text-encre`;

export function NotebooksPage() {
  const query = useNotebooks();
  const title = useRef<HTMLHeadingElement>(null);
  const [announcement, announce] = useAnnouncer();
  const d = query.data;
  const refusal = query.error instanceof ApiError ? query.error : null;
  useFocusToArrival(d ? "carnets" : refusal?.status === 404 ? "sans-fiche" : refusal?.status === 403 ? "reserve" : query.isError ? "erreur" : null, title);

  if (!d)
    return (
      <div className="flex max-w-2xl flex-col gap-4 pb-10">
        
        <h1 ref={title} tabIndex={-1} className="m-0 text-[clamp(2rem,6vw,2.9rem)] font-black leading-tight text-encre focus:outline-none">
          Carnets
        </h1>
        {refusal?.status === 404 ? (
          <p className="m-0 rounded-2xl border border-encre/10 bg-white p-5 text-encre-douce">
            Ton compte n'a pas de fiche membre : l'Espace Membre n'a rien à te montrer.
          </p>
        ) : refusal?.status === 403 ? (
          <p className="m-0 rounded-2xl border border-encre/10 bg-white p-5 text-encre-douce" data-testid="carnets-reserve">
            Les carnets sont réservés aux membres de l'association.{" "}
            <a href="/my/designs" className="font-semibold text-prune underline">
              Voir mes designs
            </a>
          </p>
        ) : initialFailure(query) ? (
          <Failure quoi="les carnets" query={query} testId="carnets-echec" />
        ) : (
          <p role="status" className="m-0 text-texte-discret">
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
          <h1 ref={title} tabIndex={-1} className="mp-hero__title focus:outline-none">
            Carnets
          </h1>
          <p className="mp-hero__lead">Des carnets écrits par des membres de Semisto, à lire en ligne.</p>
          <div className="mp-hero__actions" data-testid="carnets-actions">
            {d.gerer && (
              <Link to="/hub/settings/notebooks" className={lightPillClass} data-testid="carnets-manage">
                Gérer les carnets
              </Link>
            )}
            <Link to="/member/notebooks/propose" className={fullPillClass} data-testid="carnets-propose">
              Proposer un carnet
            </Link>
            <Link to="/member/notebooks/requests" className={lightPillClass} data-testid="carnets-requests">
              Sujets demandés
              {d.demandes_ouvertes > 0 && (
                <span className="rounded-full bg-tuile-lavande px-2 py-0.5 text-xs text-prune">
                  {d.demandes_ouvertes}
                  <span className="sr-only"> {d.demandes_ouvertes === 1 ? "ouvert" : "ouverts"}</span>
                </span>
              )}
            </Link>
            {d.atelier !== null && (
              <Link to="/member/notebooks/workshop" className={lightPillClass} data-testid="carnets-workshop">
                Atelier des carnets
                {d.atelier > 0 && (
                  <span className="rounded-full bg-tuile-pousse px-2 py-0.5 text-xs text-ton-succes">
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
        <p className="mt-6 rounded-2xl border border-encre/10 bg-white p-8 text-center text-sm text-texte-discret" data-testid="carnets-empty">
          Aucun carnet n'est encore en ligne. Les premiers arrivent bientôt.
        </p>
      ) : (
        <>
          <p className="mt-6 text-sm font-medium text-texte-discret" data-testid="carnets-count">
            {d.carnets.length <= 1 ? `${d.carnets.length} carnet` : `${d.carnets.length} carnets`}
          </p>
          <ul className="mt-3 grid list-none gap-4 p-0 md:grid-cols-2" data-testid="carnets-list">
            {d.carnets.map((c) => (
              <NotebookTile key={c.id} c={c} />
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
              <MemberProposal key={p.id} p={p} announce={announce} afterRemoval={() => title.current?.focus()} />
            ))}
          </ul>
        </section>
      )}
      <p role="status" className="sr-only" data-testid="carnets-announce">
        {announcement}
      </p>
    </div>
  );
}

function NotebookTile({ c }: { c: NotebookCard }) {
  const link = `/member/notebooks/${c.id}`;
  return (
    <li className="flex min-w-0 flex-col rounded-2xl border border-encre/10 bg-white p-5" data-testid="carnet-card">
      <div className="flex items-start gap-3">
        {/* La couverture : la première page du PDF, servie par le portail ; sans aperçu, l'icône. */}
        <Link
          to={link}
          tabIndex={-1}
          aria-hidden="true"
          className="flex h-32 w-24 flex-none items-center justify-center overflow-hidden rounded-md border border-encre/10 bg-tuile-lavande text-encre hover:border-prune"
          data-testid="carnet-cover"
        >
          {c.couverture ? (
            <img src={c.couverture} alt="" loading="lazy" className="h-full w-full object-cover object-top" data-testid="carnet-cover-image" />
          ) : (
            <Leaf />
          )}
        </Link>
        <div className="min-w-0">
          <h2
            className="m-0 break-words text-xl font-medium leading-snug [overflow-wrap:anywhere] text-[var(--mh-prune-ink)] [font-family:var(--font-display)]"
            data-testid="carnet-title"
          >
            <Link
              to={link}
              className="inline-flex min-h-11 min-w-0 max-w-full items-center hover:underline focus-visible:outline-2 focus-visible:outline-prune"
            >
              <span className="min-w-0 [overflow-wrap:anywhere]">{c.titre}</span>
            </Link>
          </h2>
          {c.auteurs && (
            <p className="m-0 mt-0.5 text-sm text-texte-discret" data-testid="carnet-authors">
              {c.auteurs}
            </p>
          )}
          <p className="m-0 mt-0.5 text-xs text-texte-discret">{c.en_ligne}</p>
        </div>
      </div>
      {c.description_html && <RichText html={c.description_html} className="mt-3 text-sm text-encre-douce" data-testid="carnet-description" />}
      <div className="mt-auto pt-4">
        <Link to={link} className={fullPillClass} data-testid="carnet-read">
          <Book />
          Lire<span className="sr-only"> « {c.titre} »</span>
        </Link>
      </div>
    </li>
  );
}

function MemberProposal({ p, announce, afterRemoval }: { p: Proposal; announce: (t: string) => void; afterRemoval: () => void }) {
  const id = useId();
  const send = useSendDocument();
  const remove = useRemoveProposal();
  const [file, setFile] = useState<File | null>(null);
  const [progress, setProgress] = useState<number | null>(null);
  const [fileError, setFileError] = useState<string | null>(null);
  const [sent, setSent] = useState<string | null>(null);
  const [confirm, setConfirm] = useState(false);
  const [alert, setAlert, alertKey] = useAlertText();
  const fileField = useRef<HTMLInputElement>(null);
  const { lier: link, focus } = useFocusAfterRender<"retirer" | "alerte">();

  // (R)envoyer son document : l'envoi direct, puis le geste ; le serveur dit sa phrase.
  const sendDocument = () => {
    if (send.isPending) return;
    setSent(null);
    if (!file) {
      setFileError("Choisis d'abord le fichier de ton document.");
      fileField.current?.focus();
      return;
    }
    setFileError(null);
    setProgress(0);
    send.mutate(
      { id: p.id, fichier: file, progres: setProgress },
      {
        onSuccess: (r) => {
          setProgress(null);
          setFile(null);
          if (fileField.current) fileField.current.value = "";
          setSent(r.message);
          announce(r.message);
        },
        onError: (e) => {
          setProgress(null);
          const refusal = notebookRefusal(e);
          setFileError(refusal.champs.manuscript ?? refusal.message);
          fileField.current?.focus();
        },
      },
    );
  };

  const removeProposal = () => {
    if (remove.isPending) return;
    setAlert(null);
    remove.mutate(p.id, {
      onSuccess: (r) => {
        announce(r.message);
        afterRemoval();
      },
      onError: (e) => {
        setConfirm(false);
        setAlert(notebookRefusal(e).message);
        focus("alerte");
      },
    });
  };

  return (
    <li id={`proposition-${p.id}`} className="min-w-0 rounded-2xl border border-encre/10 bg-white p-5" data-testid="my-proposal" data-stage={p.etape}>
      <p className="m-0 break-words font-semibold text-encre [overflow-wrap:anywhere]">{p.titre}</p>
      <p className="m-0 mt-0.5 text-sm text-texte-discret" data-testid="my-proposal-state">
        {p.etat}
      </p>
      {p.etapes && p.atteinte !== null && (
        <ol className="m-0 mt-3 flex list-none flex-wrap items-center gap-x-2 gap-y-1 p-0 text-xs" aria-label="Les étapes" data-testid="my-proposal-steps">
          {p.etapes.map((e, i) => (
            <li key={e} className="flex items-center gap-2" aria-current={i === p.atteinte ? "step" : undefined}>
              <span className={`flex items-center gap-1.5 ${i <= p.atteinte! ? "font-semibold text-ton-succes" : "text-texte-discret"}`}>
                <span
                  aria-hidden="true"
                  className={`h-2 w-2 rounded-full ${i < p.atteinte! ? "bg-encre" : i === p.atteinte ? "bg-prune" : "bg-piste-switch"}`}
                />
                {e}
                {i < p.atteinte! && <span className="sr-only"> (faite)</span>}
              </span>
              {i < p.etapes!.length - 1 && (
                <span aria-hidden="true" className="text-filet-champ">
                  ·
                </span>
              )}
            </li>
          ))}
        </ol>
      )}
      {p.mot && (
        <p className="m-0 mt-3 rounded-lg bg-fond-vide px-3 py-2 text-sm text-encre-douce" data-testid="my-proposal-note">
          <span className="font-semibold">Le mot du comité :</span> « {p.mot} »
        </p>
      )}
      {alert && (
        <p key={alertKey} ref={link("alerte")} tabIndex={-1} role="alert" className="m-0 mt-3 rounded-xl bg-tuile-rose px-4 py-3 text-sm font-semibold text-ton-erreur focus:outline-none">
          {alert}
        </p>
      )}
      {p.envoi && (
        <form
          noValidate
          className="mt-3 flex flex-col gap-2"
          data-testid="my-proposal-manuscript"
          onSubmit={(e) => {
            e.preventDefault();
            sendDocument();
          }}
        >
          <label htmlFor={`${id}-document`} className="text-sm font-semibold text-encre">
            Mon document<span className="sr-only"> pour « {p.titre} »</span>
          </label>
          <input
            ref={fileField}
            id={`${id}-document`}
            type="file"
            accept={p.envoi.accept}
            aria-invalid={fileError ? true : undefined}
            aria-describedby={`${id}-aide${fileError ? ` ${id}-erreur` : ""}`}
            className="block min-h-11 text-sm text-encre-douce file:mr-3 file:min-h-11 file:rounded-full file:border-0 file:bg-tuile-lavande file:px-4 file:text-sm file:font-semibold file:text-prune"
            onChange={(e) => {
              setFile(e.target.files?.[0] ?? null);
              setFileError(null);
            }}
            data-testid="my-proposal-manuscript-file"
          />
          <p id={`${id}-aide`} className="m-0 text-xs text-texte-discret">
            {p.envoi.aide}
          </p>
          {fileError && (
            <p id={`${id}-erreur`} className="m-0 text-sm font-semibold text-alerte">
              {fileError}
            </p>
          )}
          <div>
            <button type="submit" aria-disabled={send.isPending || undefined} className={`${fullPillClass} aria-disabled:opacity-60`} data-testid="my-proposal-manuscript-submit">
              {send.isPending ? `Envoi en cours${progress !== null ? ` (${Math.round(progress * 100)} %)` : "…"}` : p.envoi.bouton}
            </button>
          </div>
          {sent && (
            <p className="m-0 text-sm font-semibold text-ton-succes" data-testid="my-proposal-manuscript-sent">
              {sent}
            </p>
          )}
        </form>
      )}
      {p.retirer &&
        (confirm ? (
          <div className="mt-3">
            <ConfirmationOnline
              texte="Retirer cette proposition ? Elle sera supprimée, avec ton document s'il y en a un."
              libelle="Retirer ma proposition"
              danger
              envoi={remove.isPending}
              testId="my-proposal-withdraw-confirm"
              onConfirm={removeProposal}
              onCancel={() => {
                setConfirm(false);
                focus("retirer");
              }}
            />
          </div>
        ) : (
          <button
            ref={link("retirer")}
            type="button"
            onClick={() => setConfirm(true)}
            className="mt-2 inline-flex min-h-11 items-center text-sm font-medium text-texte-discret hover:text-alerte focus-visible:outline-2 focus-visible:outline-prune"
            data-testid="my-proposal-withdraw"
          >
            Retirer<span className="sr-only"> la proposition « {p.titre} »</span>
          </button>
        ))}
    </li>
  );
}

export function Book() {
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

function Leaf() {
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
