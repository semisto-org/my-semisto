import { useRef, useState } from "react";
import { Link } from "react-router";
import { notebookRefusal, useRequest, useRequests, useRequestAction, type OpenRequest } from "../../api/notebooks";
import { RichText } from "../../components/RichText";
import { useAlertText, useAnnouncer } from "../../lib/announce";
import { ConfirmationOnline } from "../../ui/InlineConfirmation";
import { initialFailure } from "../../ui/Failure";
import { useFocusToArrival } from "../project/arrivalAnnouncement";
import { ClosedNotebooks, card as cardClass, subtleLink as subtleLinkClass, NotebookTitle, useFocusAfterRender } from "./notebooksShared";
import { TopicForm } from "./TopicForm";

// Les sujets demandés, d'après l'écran My Semisto (my_semisto/carnet_requests/index) :
// les sujets sur lesquels des membres aimeraient lire un carnet. Chacun vote
// pour ceux qui l'intéressent, les plus demandés montent ; on retire sa demande
// tant que personne d'autre n'a voté. En bas, ceux déjà réalisés.

export function RequestedTopics() {
  const query = useRequests();
  const askFor = useRequest();
  const title = useRef<HTMLHeadingElement>(null);
  const summary = useRef<HTMLElement>(null);
  const folded = useRef<HTMLDetailsElement>(null);
  const [open, setOpen] = useState(false);
  const [formKey, setFormKey] = useState(0);
  const [success, setSuccess] = useState<string | null>(null);
  const [announcement, announce] = useAnnouncer();
  const [alert, setAlert, alertKey] = useAlertText();
  const d = query.data;
  useFocusToArrival(d ? "demandes" : initialFailure(query) ? "erreur" : null, title);

  return (
    <div className="mx-auto flex max-w-3xl flex-col gap-4 pb-10" data-testid="carnet-requests">
      <NotebookTitle
        titre="Sujets demandés"
        h1={title}
        intro="Les sujets sur lesquels des membres aimeraient lire un carnet. Vote pour ceux qui t'intéressent : les plus demandés montent, et l'équipe sait quoi chercher. Tu connais le sujet ? Propose ton carnet."
      />
      {!d ? (
        initialFailure(query) ? (
          <ClosedNotebooks query={query} quoi="les sujets demandés" />
        ) : (
          <p role="status" className="m-0 text-texte-discret">
            Chargement des sujets…
          </p>
        )
      ) : (
        <>
          <p className="m-0">
            <Link to="/member/notebooks/propose" className="inline-flex min-h-11 items-center font-semibold text-prune underline">
              Proposer un carnet
            </Link>
          </p>
          {success && (
            <p className="m-0 rounded-xl bg-tuile-pousse px-4 py-3 text-sm font-semibold text-ton-succes" data-testid="carnet-request-sent">
              {success}
            </p>
          )}
          {alert && (
            <p key={alertKey} role="alert" className="m-0 rounded-xl bg-tuile-rose px-4 py-3 text-sm font-semibold text-ton-erreur">
              {alert}
            </p>
          )}
          <details
            ref={folded}
            className={cardClass}
            open={open}
            onToggle={(e) => setOpen((e.target as HTMLDetailsElement).open)}
            data-testid="carnet-request-new"
          >
            <summary ref={summary} className="min-h-11 cursor-pointer py-2 text-sm font-semibold text-prune">
              Demander un sujet
            </summary>
            <div className="mt-4">
              <TopicForm
                key={formKey}
                hubs={d.hubs}
                testId="carnet-request-form"
                inProgress={askFor.isPending}
                libelles={{
                  sujet: "Le sujet",
                  example: "Ex. Tailler un jeune fruitier les trois premières années",
                  descriptif: "Descriptif",
                  aide: "Ce que tu aimerais y trouver : tes questions, ton contexte.",
                  bouton: "Demander ce sujet",
                }}
                envoyer={(body) =>
                  askFor.mutateAsync(body).then((r) => {
                    // Replié comme après la redirection de la v1 (le DOM aussi, si
                    // le navigateur n'a pas signalé l'ouverture par `toggle`).
                    setOpen(false);
                    if (folded.current) folded.current.open = false;
                    setFormKey((n) => n + 1);
                    setSuccess(r.message ?? null);
                    announce(r.message ?? "");
                    summary.current?.focus();
                  })
                }
              />
            </div>
          </details>

          {d.ouvertes.length === 0 ? (
            <p className="m-0 rounded-vide bg-fond-vide px-5 py-6 text-center text-secondaire text-texte-discret" data-testid="carnet-requests-empty">
              Aucun sujet demandé pour l'instant. Lance le premier avec « Demander un sujet ».
            </p>
          ) : (
            <ul className="m-0 flex list-none flex-col gap-3 p-0" data-testid="carnet-requests-list">
              {d.ouvertes.map((request) => (
                <Request key={request.id} request={request} announce={announce} alert={setAlert} afterRemoval={() => title.current?.focus()} />
              ))}
            </ul>
          )}

          {d.realisees.length > 0 && (
            <section className="mt-6" aria-labelledby="sujets-realises" data-testid="carnet-requests-fulfilled">
              <h2 id="sujets-realises" className="m-0 text-2xl font-medium text-[var(--mh-prune-ink)] [font-family:var(--font-display)]">
                Déjà réalisés
              </h2>
              <ul className="m-0 mt-3 flex list-none flex-col gap-2 p-0">
                {d.realisees.map((r) => (
                  <li key={r.id} className="flex flex-wrap items-baseline gap-x-2 text-sm text-encre-douce">
                    <span className="font-medium text-encre">{r.titre}</span>
                    {r.carnet && (
                      <>
                        <span aria-hidden="true">→</span>
                        <Link to={`/member/notebooks/${r.carnet.id}`} className="inline-flex min-h-11 items-center font-medium text-prune hover:underline">
                          <span className="sr-only">Lire le carnet </span>
                          {r.carnet.titre}
                        </Link>
                      </>
                    )}
                  </li>
                ))}
              </ul>
            </section>
          )}
        </>
      )}
      <p role="status" className="sr-only" data-testid="carnet-requests-announce">
        {announcement}
      </p>
    </div>
  );
}

function Request({
  request,
  announce,
  alert,
  afterRemoval,
}: {
  request: OpenRequest;
  announce: (t: string) => void;
  alert: (t: string | null) => void;
  afterRemoval: () => void;
}) {
  const action = useRequestAction();
  const [confirm, setConfirm] = useState(false);
  // Après une confirmation refermée (annulée ou refusée), « Retirer ma demande »
  // revient : il reprend le focus une fois remonté.
  const { lier: link, focus } = useFocusAfterRender<"retirer">();
  const titleId = `demande-${request.id}-titre`;

  const perform = (what: "voter" | "retirer_vote" | "retirer") => {
    if (action.isPending) return;
    alert(null);
    action.mutate(
      { quoi: what, id: request.id },
      {
        onSuccess: (r) => {
          announce(r.message ?? (what === "voter" ? `Ton vote est compté pour « ${request.titre} ».` : `Ton vote est retiré de « ${request.titre} ».`));
          // La demande retirée quitte la liste : le focus revient au titre de la page.
          if (what === "retirer") afterRemoval();
        },
        onError: (e) => {
          setConfirm(false);
          alert(notebookRefusal(e).message);
          if (what === "retirer") focus("retirer");
        },
      },
    );
  };

  return (
    <li className={`${cardClass} flex gap-4`} data-testid="carnet-request" aria-labelledby={titleId}>
      <button
        type="button"
        aria-pressed={request.vote}
        aria-disabled={action.isPending || undefined}
        onClick={() => perform(request.vote ? "retirer_vote" : "voter")}
        className={`flex min-h-11 w-16 flex-none flex-col items-center justify-center gap-0.5 rounded-xl border py-2 text-sm font-semibold focus-visible:outline-2 focus-visible:outline-prune ${
          request.vote ? "border-prune bg-tuile-lavande text-prune" : "border-encre/10 text-encre-douce hover:border-prune hover:text-encre"
        }`}
        data-testid="carnet-request-vote"
      >
        <Thumb />
        <span aria-hidden="true" data-testid="carnet-request-votes">
          {request.votes}
        </span>
        {/* Un nom qui ne change pas : aria-pressed dit si mon vote est posé. */}
        <span className="sr-only">
          Je veux le lire aussi : « {request.titre} », {request.votes} {request.votes <= 1 ? "vote" : "votes"}
        </span>
      </button>
      <div className="min-w-0 flex-1">
        <h2 id={titleId} className="m-0 break-words text-base font-semibold text-encre [overflow-wrap:anywhere]" data-testid="carnet-request-title">
          {request.titre}
        </h2>
        <p className="m-0 mt-0.5 text-xs text-texte-discret">{request.demandee}</p>
        {request.description_html && <RichText html={request.description_html} className="mt-2 text-sm text-encre-douce" />}
        {request.retirer &&
          (confirm ? (
            <div className="mt-2">
              <ConfirmationOnline
                texte="Retirer ta demande ?"
                libelle="Retirer ma demande"
                danger
                envoi={action.isPending}
                testId="carnet-request-withdraw-confirm"
                onConfirm={() => perform("retirer")}
                onCancel={() => {
                  setConfirm(false);
                  focus("retirer");
                }}
              />
            </div>
          ) : (
            <button ref={link("retirer")} type="button" className={`${subtleLinkClass} mt-1 -ml-2`} onClick={() => setConfirm(true)} data-testid="carnet-request-withdraw">
              Retirer ma demande<span className="sr-only"> « {request.titre} »</span>
            </button>
          ))}
      </div>
    </li>
  );
}

function Thumb() {
  return (
    <svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
      <path d="M7 10v12M15 5.88 14 10h5.83a2 2 0 0 1 1.92 2.56l-2.33 8A2 2 0 0 1 17.5 22H4a2 2 0 0 1-2-2v-8a2 2 0 0 1 2-2h2.76a2 2 0 0 0 1.79-1.11L12 2a3.13 3.13 0 0 1 3 3.88Z" />
    </svg>
  );
}
