import { useParams } from "react-router";
import { ApiError } from "../../api/client";
import { useSessionAnswers, type SessionAnswers } from "../../api/academySessionAnswers";
import { button as buttonClass, card as cardClass, focus } from "./AcademyLayout";
import { SessionHeader, AppLink } from "./SessionHeader";
import { SessionThread } from "./Attendances";

// La sous-page « Réponses au formulaire » d'une session, d'après l'écran v1
// `participant_lists/answers` : la question libre du formulaire d'inscription,
// une ligne par inscrit·e avec sa réponse en entier, et l'export CSV pour la
// partager avec les formateurs.

export function SessionAnswers() {
  const { id } = useParams();
  const page = useSessionAnswers(id);
  const notFound = page.error instanceof ApiError && (page.error.status === 404 || page.error.status === 403);

  return (
    <div className="flex max-w-page flex-col gap-6">
      <SessionThread id={id} nom={page.data?.entete.session.nom} page="Réponses" />
      {page.isPending && page.fetchStatus !== "idle" ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement des réponses…
        </p>
      ) : notFound || !page.data ? (
        page.isError && !notFound ? (
          <div role="alert" className="flex flex-wrap items-center gap-3">
            <p className="m-0">Impossible de charger les réponses.</p>
            <button type="button" onClick={() => void page.refetch()} className={`${buttonClass} bg-encre text-white`}>
              Réessayer
            </button>
          </div>
        ) : (
          <p className="m-0 text-encre-douce">Cette session est introuvable, ou tu n'y as pas accès.</p>
        )
      ) : (
        <>
          <SessionHeader entete={page.data.entete} actif="answers" />
          <Answers d={page.data} />
        </>
      )}
    </div>
  );
}

function Answers({ d }: { d: SessionAnswers }) {
  return (
    <section aria-labelledby="session-reponses-titre" className="flex flex-col gap-6">
      <div className="flex flex-wrap items-end justify-between gap-3">
        <div className="min-w-0">
          <h2 id="session-reponses-titre" className="m-0 text-2xl font-extrabold text-encre">
            Réponses au formulaire
          </h2>
          <p className="m-0 mt-1 max-w-2xl text-texte-discret">Comment les inscrit·es ont connu la formation, et leur réponse à la question libre.</p>
        </div>
        {/* Le fichier vient de la porte v1 : un vrai lien, téléchargé, hors du routeur. */}
        <a href={d.export_url} download className={`${buttonClass} border border-encre/20 bg-white text-encre`} data-testid="export-answers">
          Exporter (CSV)
        </a>
      </div>

      <div className="flex flex-wrap items-center justify-between gap-3 rounded-2xl border border-encre/10 bg-fond-vide/60 px-5 py-4" data-testid="answers-question">
        {d.question ? (
          <p className="m-0 min-w-0 break-words text-base font-bold text-encre">« {d.question} »</p>
        ) : (
          <p className="m-0 text-sm text-texte-discret">
            Aucune question libre n'est posée pour cette activité. Elle se règle dans le gabarit du type d'activité (Academy › Réglages › Types d'activité).
          </p>
        )}
        {d.modifier_question && (
          <AppLink url={d.modifier_question} className={`inline-flex min-h-11 items-center text-sm font-bold text-prune underline ${focus}`}>
            Modifier la question
          </AppLink>
        )}
      </div>

      {d.reponses.length === 0 ? (
        <p className="m-0 rounded-vide bg-fond-vide px-5 py-6 text-center text-secondaire text-texte-discret">Personne n'a encore répondu.</p>
      ) : (
        <ul className={`${cardClass} m-0 list-none divide-y divide-encre/7 p-0`} data-testid="answers-list">
          {d.reponses.map((r) => (
            <li key={r.id} className="px-5 py-4" data-testid="answer-row">
              <div className="flex flex-wrap items-baseline justify-between gap-x-3">
                <AppLink url={r.fiche} className={`inline-flex min-h-11 items-center break-words font-bold text-encre underline hover:text-encre ${focus}`}>
                  {r.nom}
                </AppLink>
                <span className="text-sm text-texte-discret">Inscrit·e le {r.date_label}</span>
              </div>
              {r.reponse ? (
                <p className="m-0 whitespace-pre-line break-words text-encre">{r.reponse}</p>
              ) : (
                (d.question || r.question_posee) && <p className="m-0 italic text-texte-discret">Pas de réponse</p>
              )}
              {r.question_posee && <p className="m-0 mt-1 text-sm text-texte-discret">Question posée : « {r.question_posee} »</p>}
              {r.referral && <Referral question={d.referral_question} channels={r.referral} />}
            </li>
          ))}
        </ul>
      )}
    </section>
  );
}

function Referral({ question, channels }: { question: string; channels: string[] }) {
  return (
    <div className="mt-2 flex flex-wrap items-center gap-x-2 gap-y-1.5 text-sm" data-testid="answer-referral">
      <span className="text-texte-discret">{question}</span>
      {channels.length === 0 ? (
        <span className="italic text-texte-discret">Pas de réponse</span>
      ) : (
        channels.map((channel) => (
          <span key={channel} className="rounded-2xl bg-encre/7 px-2.5 py-0.5 font-bold text-encre [overflow-wrap:anywhere]">
            {channel}
          </span>
        ))
      )}
    </div>
  );
}
