import { useEffect, useRef, useState } from "react";
import { useLocation, useNavigate, useParams } from "react-router";
import { ApiError } from "../../api/client";
import { useMessage, useRetry, type PageMessage } from "../../api/academyEmails";
import { sanitize } from "../messaging/rich";
import { button as buttonClass, card as cardClass } from "./AcademyLayout";
import { statusBadge } from "./Emails";
import { SessionHeader } from "./SessionHeader";
import { SessionThread } from "./Attendances";

// Un e-mail écrit aux participant·es, tel qu'il est parti (v1 `participant_lists/messages#show`) :
// par où, à qui (et qui l'a reçu en rattrapage), avec quels fichiers. Un envoi en
// file se relit seul ; un échec se relance d'ici, pour qui écrit dans la session.

export function EmailMessage() {
  const { id, messageId } = useParams();
  const page = useMessage(id, messageId);
  const notFound = page.error instanceof ApiError && (page.error.status === 404 || page.error.status === 403);

  return (
    <div className="flex max-w-page flex-col gap-6">
      <SessionThread id={id} nom={page.data?.entete.session.nom} parent={{ libelle: "E-mails", to: `/academy/sessions/${id}/emails` }} page={page.data?.subject ?? "E-mail"} />
      {page.isPending && page.fetchStatus !== "idle" ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement de l'e-mail…
        </p>
      ) : notFound || !page.data ? (
        page.isError && !notFound ? (
          <div role="alert" className="flex flex-wrap items-center gap-3">
            <p className="m-0">Impossible de charger l'e-mail.</p>
            <button type="button" onClick={() => void page.refetch()} className={`${buttonClass} bg-encre text-white`}>
              Réessayer
            </button>
          </div>
        ) : (
          <p className="m-0 text-encre-douce">Cet e-mail est introuvable, ou tu n'y as pas accès.</p>
        )
      ) : (
        <>
          <SessionHeader entete={page.data.entete} actif="emails" />
          <Message m={page.data} sessionId={Number(id)} />
        </>
      )}
    </div>
  );
}

function Message({ m, sessionId }: { m: PageMessage; sessionId: number }) {
  const retry = useRetry(sessionId, m.id);
  const [announcement, setAnnouncement] = useState("");
  const [error, setError] = useState<{ texte: string; n: number } | null>(null);
  const title = useRef<HTMLHeadingElement>(null);
  const alert = useRef<HTMLParagraphElement>(null);
  const [aim, setAim] = useState<{ cible: "titre" | "alerte"; n: number } | null>(null);
  useEffect(() => {
    if (aim) (aim.cible === "titre" ? title.current : alert.current)?.focus();
  }, [aim]);
  const focusOn = (target: "titre" | "alerte") => setAim((v) => ({ cible: target, n: (v?.n ?? 0) + 1 }));
  // Arrivée depuis « Écrire aux participant·es » : l'envoi se dit, et le focus
  // quitte le bouton disparu pour le titre de l'e-mail. L'état se consomme une
  // fois : un rechargement ne le redit pas.
  const location = useLocation();
  const navigate = useNavigate();
  const sent = (location.state as { envoye?: boolean } | null)?.envoye;
  useEffect(() => {
    if (!sent) return;
    setAnnouncement("C'est parti : l'e-mail s'envoie.");
    focusOn("titre");
    navigate(location.pathname + location.search, { replace: true, state: null });
  }, [sent, navigate, location.pathname, location.search]);
  // L'issue d'un envoi relancé se dit quand la relecture la connaît.
  const before = useRef(m.status);
  useEffect(() => {
    if (before.current === "sending" && m.status !== "sending") setAnnouncement(m.status === "sent" ? `${m.status_label}.` : "L'envoi a de nouveau échoué.");
    before.current = m.status;
  }, [m.status, m.status_label]);

  const remind = () => {
    if (retry.isPending) return;
    setAnnouncement("");
    retry.mutate(undefined, {
      onSuccess: () => {
        setError(null);
        setAnnouncement("C'est reparti : l'e-mail s'envoie.");
        focusOn("titre");
      },
      onError: (e) => {
        const code = e instanceof ApiError ? e.code : null;
        setError((x) => ({
          texte: code === "not_failed" ? "Cet envoi n'est plus en échec : rien à relancer." : code === "read_only_project" ? "Tu ne fais que lire cette session : l'envoi ne se relance pas d'ici." : "Le geste n'a pas abouti. Réessaie dans un instant.",
          n: (x?.n ?? 0) + 1,
        }));
        focusOn("alerte");
      },
    });
  };

  return (
    <article className="flex max-w-3xl flex-col gap-6" aria-labelledby="message-titre">
      <p role="status" className="sr-only" data-testid="message-annonce">
        {announcement}
      </p>
      <div className="flex flex-wrap items-start justify-between gap-3">
        <div className="min-w-0">
          <h2 id="message-titre" ref={title} tabIndex={-1} className="m-0 text-2xl font-extrabold text-encre outline-none [overflow-wrap:anywhere]">
            {m.subject}
          </h2>
          <p className="m-0 mt-1 text-texte-discret">{m.by}</p>
        </div>
        <span className={`shrink-0 rounded-full px-2.5 py-0.5 text-sm font-semibold ring-1 ring-inset ${statusBadge[m.status]}`} data-testid="message-statut">
          {m.status_label}
        </span>
      </div>

      {m.status === "sending" && <p className="m-0 text-texte-discret">L'envoi est en cours : la page se met à jour d'elle-même.</p>}
      {error && (
        <p key={error.n} ref={alert} role="alert" tabIndex={-1} className="m-0 font-bold text-encre focus:outline-none">
          {error.texte}
        </p>
      )}
      {m.status === "failed" ? (
        <div className="flex flex-wrap items-center justify-between gap-3 rounded-xl bg-tuile-rose px-4 py-3 text-ton-erreur" data-testid="message-echec">
          <span className="min-w-0 [overflow-wrap:anywhere]">L'envoi n'est pas parti{m.error ? ` : ${m.error}` : "."}</span>
          {m.can_retry && (
            <button type="button" aria-disabled={retry.isPending || undefined} onClick={remind} className={`${buttonClass} border border-encre/20 bg-white text-encre`}>
              {retry.isPending ? "Envoi…" : "Réessayer l'envoi"}
            </button>
          )}
        </div>
      ) : (
        m.error && <p className="m-0 rounded-xl bg-tuile-ble px-4 py-3 text-ton-attention [overflow-wrap:anywhere]">{m.error}</p>
      )}

      <dl className={`${cardClass} m-0 grid gap-x-4 gap-y-2 p-5 text-[15px] sm:grid-cols-[10rem_minmax(0,1fr)]`} data-testid="message-entetes">
        <dt className="text-texte-discret">De</dt>
        <dd className="m-0 text-encre [overflow-wrap:anywhere]">{m.from}</dd>
        <dt className="text-texte-discret">Destinataires</dt>
        <dd className="m-0 text-encre">{m.mode}</dd>
        {m.cc.length > 0 && (
          <>
            <dt className="text-texte-discret">Cc</dt>
            <dd className="m-0 text-encre [overflow-wrap:anywhere]">{m.cc.join(", ")}</dd>
          </>
        )}
        {m.files.length > 0 && (
          <>
            <dt className="text-texte-discret">Pièces jointes</dt>
            <dd className="m-0 flex flex-col">
              {m.files.map((f) => (
                <a key={f.url} href={f.url} className="inline-flex min-h-11 items-center font-bold text-prune underline [overflow-wrap:anywhere]">
                  {f.name}
                </a>
              ))}
            </dd>
          </>
        )}
      </dl>

      <div className={`${cardClass} prose-sm max-w-none p-6 text-encre [overflow-wrap:anywhere] [&_p]:my-3 [&_ol]:pl-6 [&_ul]:pl-6`} data-testid="message-corps" dangerouslySetInnerHTML={{ __html: sanitize(m.body_html) }} />

      <section aria-labelledby="message-recu-titre" className="flex flex-col gap-3">
        <h3 id="message-recu-titre" className="m-0 text-lg font-extrabold text-encre">
          Reçu par <span className="font-semibold text-texte-discret">({m.delivered.length})</span>
        </h3>
        <ul className="m-0 grid list-none gap-x-6 gap-y-1 p-0 text-[15px] sm:grid-cols-2" data-testid="message-recu">
          {m.delivered.map((r) => (
            <li key={r.email} className="flex flex-wrap items-baseline justify-between gap-2 py-0.5">
              <span className="min-w-0 [overflow-wrap:anywhere]">
                <span className="text-encre">{r.name}</span> <span className="text-sm text-texte-discret">{r.email}</span>
              </span>
              {r.catch_up && <span className="shrink-0 rounded-full bg-tuile-ble px-2 py-0.5 text-xs font-semibold text-ton-attention">{r.catch_up}</span>}
            </li>
          ))}
        </ul>
        {m.excluded.length > 0 && <p className="m-0 text-sm text-texte-discret">Laissé·es de côté à l'envoi : {m.excluded.join(", ")}.</p>}
      </section>
    </article>
  );
}
