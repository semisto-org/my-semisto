import { useEffect, useRef, useState, type FormEvent } from "react";
import { Link, useParams } from "react-router";
import { ApiError } from "../../api/client";
import { dateAndHour, useThreadPage, useAnswer, type ThreadPage } from "../../api/academyExperienceMessages";
import { useMe } from "../../api/me";
import { button as buttonClass, PaneFrame, card as cardClass, focus, errorMessages, Refusal } from "./ExperienceShared";

// Semisto Experience, un fil relais vu par la coordination, d'après l'écran
// v1 `/academio/experience/messages/:id` : les messages entre l'inscrit·e et
// le ou la formateur·rice, et la réponse à l'inscrit·e à la place du ou de la
// formateur·rice (qui en reçoit une copie cachée).

const fieldClass = `min-h-11 w-full rounded-xl border border-filet-champ bg-white px-3 text-[15px] text-encre ${focus}`;
const labelClass = "text-sm font-bold text-encre";

const REFUSAL: Record<string, string> = {
  participant_without_email: "Cet inscrit n'a pas d'adresse email : la coordination peut le joindre autrement.",
  relay_closed: "Ce fil est fermé : l'inscription est annulée ou la session n'a plus de formateur.",
};

export function ExperienceThread() {
  const id = Number(useParams().id);
  const me = useMe();
  const lens = me.data ? me.data.grants.includes("academio") : null;
  const page = useThreadPage(id, lens === true);
  const title = useRef<HTMLHeadingElement>(null);
  const [announcement, setAnnouncement] = useState("");
  const p = page.data;
  const notFound = page.error instanceof ApiError && page.error.status === 404;

  // À l'arrivée sur un fil, le focus va au titre (comme la page d'une date) : on sait où l'on est.
  const set = useRef<number | null>(null);
  useEffect(() => {
    if (!p || set.current === id) return;
    set.current = id;
    title.current?.focus();
  }, [p, id]);

  if (notFound) {
    return (
      <div className="flex max-w-page flex-col gap-4">
        <h1 className="m-0 text-2xl font-black text-encre">Fil introuvable</h1>
        <p className="m-0 text-encre-douce">Ce fil n'existe pas dans ce hub.</p>
        <Link to="/academy/experience/messages" className={`inline-flex min-h-11 items-center self-start font-bold text-prune underline ${focus}`}>
          Retour aux messages
        </Link>
      </div>
    );
  }

  return (
    <PaneFrame
      title={p ? `Messages avec ${p.thread.registrant}` : "Messages"}
      breadcrumb={p ? p.thread.registrant : "Fil"}
      parent={{ label: "Messages", to: "/academy/experience/messages" }}
      active="conversations"
      what="du fil"
      lens={lens}
      query={page}
      announcement={announcement}
      titleRef={title}
      subtitle={
        p && (
          <p className="m-0 -mt-3 break-words text-encre-douce">
            {p.thread.session}
            {p.thread.trainer && ` · formateur·rice : ${p.thread.trainer}`}
          </p>
        )
      }
    >
      {p && (
        <>
          <Messages p={p} />
          <Answer
            p={p}
            sent={setAnnouncement}
          />
        </>
      )}
    </PaneFrame>
  );
}

function Messages({ p }: { p: ThreadPage }) {
  if (p.messages.length === 0) return <p className={`${cardClass} m-0 p-6 text-encre-douce`}>Aucun message échangé pour l'instant.</p>;
  return (
    <section aria-label="Messages du fil" className={`${cardClass} p-4 sm:p-5`}>
      <ol className="m-0 flex list-none flex-col gap-4 p-0">
        {p.messages.map((m) => {
          const received = m.direction === "to_trainer";
          return (
            <li
              key={m.id}
              id={`message-${m.id}`}
              tabIndex={-1}
              className={`rounded-2xl border border-encre/10 p-4 focus:outline-2 focus:outline-prune ${received ? "mr-0 bg-fond-vide sm:mr-8" : "ml-0 bg-white sm:ml-8"}`}
            >
              <div className="flex flex-wrap items-baseline justify-between gap-x-3 gap-y-1 text-sm">
                <span className={`font-bold ${received ? "text-encre" : "text-encre"}`}>
                  {m.de}
                  <span className="sr-only">{received ? ", à l'attention du ou de la formateur·rice" : ", à l'inscrit·e"}</span>
                </span>
                <span className="text-texte-discret">{dateAndHour(m.le)}</span>
              </div>
              {m.subject && <p className="m-0 mt-1 break-words font-bold text-encre">{m.subject}</p>}
              <p className="m-0 mt-1 whitespace-pre-line break-words text-[15px] text-encre">{m.body}</p>
              {m.attachments && <p className="m-0 mt-2 text-sm text-texte-discret">{m.attachments}</p>}
            </li>
          );
        })}
      </ol>
    </section>
  );
}

// Après l'envoi, le focus reste sur « Envoyer » ; l'envoi est annoncé.
function Answer({ p, sent: sent }: { p: ThreadPage; sent: (announcement: string) => void }) {
  const answer = useAnswer(p.thread.id);
  const [object, setObject] = useState("");
  const [body, setBody] = useState("");
  const [missing, setMissing] = useState(false);
  const [error, setError] = useState<string | null>(null);
  // La confirmation près du bouton (l'annonce, elle, passe par la ligne d'état de la page).
  const [confirmed, setConfirmed] = useState<string | null>(null);
  const bodyRef = useRef<HTMLTextAreaElement>(null);

  const send = (e: FormEvent) => {
    e.preventDefault();
    if (answer.isPending) return;
    setError(null);
    setConfirmed(null);
    const empty = !body.trim();
    setMissing(empty);
    if (empty) {
      bodyRef.current?.focus();
      return;
    }
    answer.mutate(
      { subject: object.trim(), body: body },
      {
        onSuccess: (r) => {
          setObject("");
          setBody("");
          setConfirmed(r.announcement);
          sent(r.announcement);
        },
        onError: (x) =>
          setError(
            `Pas envoyé : ${x instanceof ApiError && REFUSAL[x.code] ? REFUSAL[x.code] : errorMessages(x, "le message n'est pas parti. Réessaie.").join(" ")}`,
          ),
      },
    );
  };

  return (
    <section aria-labelledby="fil-repondre" className={`${cardClass} flex flex-col gap-3 p-4 sm:p-5`}>
      <h2 id="fil-repondre" className="m-0 text-lg font-bold text-encre">
        Répondre à la place du ou de la formateur·rice
      </h2>
      {p.reply.possible ? (
        <form onSubmit={send} noValidate aria-labelledby="fil-repondre" aria-describedby="fil-repondre-aide" className="flex flex-col gap-3">
          <p id="fil-repondre-aide" className="m-0 text-sm text-texte-discret">
            Ton message part à {p.thread.registrant} au nom de la coordination Semisto, sans montrer ton adresse. Le ou la formateur·rice en reçoit une copie
            et le retrouve dans son fil.
          </p>
          <div className="flex flex-col gap-1">
            <label htmlFor="fil-objet" className={labelClass}>
              Objet (facultatif)
            </label>
            <input id="fil-objet" maxLength={160} value={object} onChange={(e) => setObject(e.target.value)} className={fieldClass} />
          </div>
          <div className="flex flex-col gap-1">
            <label htmlFor="fil-corps" className={labelClass}>
              Message
            </label>
            <textarea
              ref={bodyRef}
              id="fil-corps"
              rows={6}
              required
              aria-required="true"
              aria-invalid={missing || undefined}
              aria-describedby={missing ? "fil-corps-erreur" : undefined}
              value={body}
              onChange={(e) => {
                setBody(e.target.value);
                setConfirmed(null);
              }}
              className={`${fieldClass} py-2`}
            />
            {missing && (
              <p id="fil-corps-erreur" className="m-0 text-sm font-bold text-alerte">
                Message : à remplir.
              </p>
            )}
          </div>
          <div className="flex flex-wrap items-center gap-3">
            <button type="submit" aria-disabled={answer.isPending || undefined} className={`${buttonClass} bg-encre text-white`}>
              {answer.isPending ? "Envoi…" : "Envoyer"}
            </button>
            {error && <Refusal>{error}</Refusal>}
            {confirmed && !error && (
              <p className="m-0 font-bold text-ton-succes" data-testid="reponse-envoyee">
                {confirmed}
              </p>
            )}
          </div>
        </form>
      ) : (
        <p className="m-0 font-bold text-ton-attention">{p.reply.refusal}</p>
      )}
    </section>
  );
}
