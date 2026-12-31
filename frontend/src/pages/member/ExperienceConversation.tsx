import { useId, useRef, useState, type FormEvent } from "react";
import { useParams } from "react-router";
import { ApiError } from "../../api/client";
import { useWriteToRelay, useExperienceThread, type ExperienceThread } from "../../api/memberExperience";
import { useAlertText, useAnnouncer } from "../../lib/announce";
import { Failure, initialFailure } from "../../ui/Failure";
import { Breadcrumb } from "../../ui/Navigation";
import { NotFound } from "../NotFound";
import { useFocusToArrival } from "../project/arrivalAnnouncement";
import "../../styles/herbarium.css";

// Le fil relais avec UN inscrit, d'après l'écran My Semisto
// (my_semisto/experience/conversation) : les messages dans les deux sens (le
// texte gardé, les pièces jointes transmises par e-mail seulement), puis le
// formulaire pour lui écrire. Aucune adresse n'apparaît.

const focus = "focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune";
const cardClass = "rounded-2xl border border-encre/10 bg-white";
const serif = "font-[family-name:var(--font-display)] font-medium text-encre";
const fieldClass = `mt-1.5 block min-h-11 w-full rounded-lg border border-filet-champ bg-white px-3 py-2 text-sm text-encre ${focus}`;
const buttonClass = `inline-flex min-h-11 items-center rounded-full bg-encre px-4 text-sm font-semibold text-white hover:bg-encre-douce disabled:cursor-not-allowed disabled:opacity-50 ${focus}`;

export function ExperienceConversation() {
  const { id, relayId } = useParams();
  const query = useExperienceThread(id, relayId);
  const title = useRef<HTMLHeadingElement>(null);
  const f = query.data;
  const refusal = query.error instanceof ApiError ? query.error : null;
  useFocusToArrival(f ? `fil-${relayId}` : refusal?.status === 403 ? "reserve" : query.isError ? "erreur" : null, title);

  if (refusal?.status === 404 && refusal.code !== "no_member" && !f) return <NotFound />;

  const sessionTo = f ? f.back.href.replace(/^\/app/, "") : `/member/experience/${id ?? ""}`;
  const back = (
    <Breadcrumb
      items={[
        { libelle: "Accueil", to: "/" },
        { libelle: "Semisto Experience", to: "/member/experience" },
        { libelle: f?.back.label ?? "Session", to: sessionTo },
        { libelle: f?.title ?? "Messages" },
      ]}
    />
  );

  if (!f)
    return (
      <div className="hb-page mx-auto flex max-w-3xl flex-col gap-4 pb-10">
        {back}
        <h1 ref={title} tabIndex={-1} className={`m-0 text-3xl focus:outline-none ${serif}`}>
          Messages
        </h1>
        {refusal?.status === 404 ? (
          <p className={`m-0 p-5 text-encre-douce ${cardClass}`}>Ton compte n'a pas de fiche membre : l'Espace Membre n'a rien à te montrer.</p>
        ) : refusal?.status === 403 ? (
          <p className={`m-0 p-5 text-encre-douce ${cardClass}`} data-testid="experience-reserve">
            Semisto Experience est réservé aux membres de l'association.
          </p>
        ) : initialFailure(query) ? (
          <Failure quoi="ce fil de messages" query={query} testId="experience-fil-echec" />
        ) : (
          <p role="status" className="m-0 text-texte-discret">
            Chargement des messages…
          </p>
        )}
      </div>
    );

  return (
    <div className="hb-page mx-auto flex max-w-3xl flex-col gap-5 pb-10" data-testid="experience-fil">
      {back}
      <header>
        <h1 ref={title} tabIndex={-1} className={`m-0 text-3xl [overflow-wrap:anywhere] focus:outline-none ${serif}`}>
          {f.title}
        </h1>
        <p className="m-0 mt-1 text-sm text-texte-discret">{f.subtitle}</p>
      </header>
      <section className={`${cardClass} p-6`} aria-label="Messages échangés" data-testid="experience-messages">
        {f.messages.length > 0 ? (
          <ol className="m-0 flex list-none flex-col gap-4 p-0">
            {f.messages.map((m) => {
              const received = m.direction === "to_trainer";
              return (
                <li
                  key={m.id}
                  className={`rounded-2xl border border-encre/7 p-4 ${received ? "mr-8 bg-fond-vide/60" : "ml-8 bg-white"}`}
                  data-testid="experience-message"
                  data-direction={m.direction}
                >
                  <p className="m-0 flex flex-wrap items-baseline justify-between gap-2 text-xs text-texte-discret">
                    <span className={`font-semibold ${received ? "text-[#B01A19]" : "text-[#2D6A4F]"}`}>{m.author}</span>
                    <span>{m.date}</span>
                  </p>
                  {m.subject && <p className="m-0 mt-1 text-sm font-medium text-encre [overflow-wrap:anywhere]">{m.subject}</p>}
                  <p className="m-0 mt-1 whitespace-pre-line text-sm text-encre-douce [overflow-wrap:anywhere]">{m.body}</p>
                  {m.attachments && <p className="m-0 mt-2 text-xs text-texte-discret">{m.attachments}</p>}
                </li>
              );
            })}
          </ol>
        ) : (
          <p className="m-0 text-sm text-texte-discret">{f.empty}</p>
        )}
      </section>
      <Write f={f} />
    </div>
  );
}

function refusalOf(err: unknown) {
  const e = err instanceof ApiError ? (err.details.error as { message?: unknown; fields?: unknown } | undefined) : undefined;
  return {
    texte: typeof e?.message === "string" ? e.message : "Le message n'est pas parti : réessaie dans un instant.",
    fields: Array.isArray(e?.fields) ? (e.fields as string[]) : [],
  };
}

function Write({ f }: { f: ExperienceThread }) {
  const { id, relayId } = useParams();
  const uid = useId();
  const object = useRef<HTMLInputElement>(null);
  const message = useRef<HTMLTextAreaElement>(null);
  const sendButton = useRef<HTMLButtonElement>(null);
  const [topic, setTopic] = useState("");
  const [body, setBody] = useState("");
  const [invalid, setInvalid] = useState<string[]>([]);
  const [error, setError, nError] = useAlertText();
  const [announcement, announce] = useAnnouncer();
  const write = useWriteToRelay(id, relayId);
  const form = f.form;

  const refuse = (text: string, fields: string[]) => {
    setInvalid(fields);
    setError(text);
    (fields.includes("subject") ? object : fields.includes("body") ? message : sendButton).current?.focus();
  };

  const send = async (ev: FormEvent) => {
    ev.preventDefault();
    if (write.isPending) return;
    if (!body.trim()) return refuse("Écris un message.", ["body"]);
    setInvalid([]);
    setError(null);
    try {
      const r = await write.mutateAsync({ subject: topic.trim(), body: body.trim() });
      setTopic("");
      setBody("");
      announce(r.notice);
      message.current?.focus();
    } catch (err) {
      const { texte: text, fields: fields } = refusalOf(err);
      refuse(text, fields);
    }
  };

  const described = (field: string) => (invalid.includes(field) && error ? `${uid}-erreur` : undefined);

  return (
    <section className={`${cardClass} p-6`} aria-labelledby={`${uid}-titre`} data-testid="experience-ecrire">
      <h2 id={`${uid}-titre`} className={`m-0 text-xl ${serif}`}>
        {form.title}
      </h2>
      <p className="m-0 mt-1 text-sm text-texte-discret">{form.hint}</p>
      {form.no_email ? (
        <p className="m-0 mt-4 text-sm font-semibold text-encre-douce" data-testid="experience-sans-email">
          {form.no_email}
        </p>
      ) : (
        <form className="mt-4 flex flex-col gap-3" onSubmit={send} noValidate>
          <div>
            <label htmlFor={`${uid}-objet`} className="text-sm font-medium text-encre-douce">
              {form.subject_label}
            </label>
            <input
              ref={object}
              id={`${uid}-objet`}
              value={topic}
              onChange={(v) => setTopic(v.target.value)}
              maxLength={160}
              aria-invalid={invalid.includes("subject") || undefined}
              aria-describedby={described("subject")}
              className={fieldClass}
            />
          </div>
          <div>
            <label htmlFor={`${uid}-message`} className="text-sm font-medium text-encre-douce">
              {form.body_label}
            </label>
            <textarea
              ref={message}
              id={`${uid}-message`}
              value={body}
              onChange={(v) => setBody(v.target.value)}
              rows={6}
              required
              aria-invalid={invalid.includes("body") || undefined}
              aria-describedby={described("body")}
              className={fieldClass}
            />
          </div>
          {error && (
            <p key={nError} id={`${uid}-erreur`} role="alert" className="m-0 text-sm font-semibold text-alerte">
              {error}
            </p>
          )}
          <div>
            <button ref={sendButton} type="submit" aria-disabled={write.isPending || undefined} className={buttonClass}>
              {form.send_label}
            </button>
          </div>
        </form>
      )}
      <p role="status" className="sr-only" data-testid="experience-fil-annonce">
        {announcement}
      </p>
    </section>
  );
}
