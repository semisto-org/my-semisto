import { useId, useRef, useState, type FormEvent } from "react";
import { Link, useParams } from "react-router";
import { ApiError } from "../../api/client";
import { useWriteToRegistrants, useSessionExperience, type SessionExperience } from "../../api/memberExperience";
import { useAlertText, useAnnouncer } from "../../lib/announce";
import { ConfirmationOnline } from "../../ui/InlineConfirmation";
import { Failure, initialFailure } from "../../ui/Failure";
import { Breadcrumb } from "../../ui/Navigation";
import { NotFound } from "../NotFound";
import { useFocusToArrival } from "../project/arrivalAnnouncement";
import { MemberIcon } from "./memberIcons";
import "../../styles/herbarium.css";

// Une activité Semisto Experience v2, d'après l'écran My Semisto
// (my_semisto/experience/show) : mes inscrit·es (leurs noms seulement, chacun
// ouvre le fil relais), la jauge, l'après-activité, les documents (dans
// l'Espace formateur), la rentabilité avant le jour J ou mon décompte à partir
// du jour J, les avis anonymes, et l'e-mail groupé avec son historique.

const focus = "focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune";
const cardClass = "rounded-2xl border border-encre/10 bg-white";
const serif = "font-[family-name:var(--font-display)] font-medium text-encre";
const buttonClass = `inline-flex min-h-11 items-center rounded-full bg-encre px-4 text-sm font-semibold text-white no-underline hover:bg-encre-douce ${focus}`;
// Follow-up links after a session: several per card, so the design-system secondary, not the ink primary.
const continuationLinkClass = `inline-flex min-h-11 items-center rounded-full bg-white px-4 text-sm font-bold text-encre ring-1 ring-inset ring-encre/14 no-underline hover:ring-prune/40 focus-visible:outline-2 focus-visible:outline-prune`;
const fieldClass = `mt-1.5 block min-h-11 w-full rounded-lg border border-filet-champ bg-white px-3 py-2 text-sm text-encre ${focus}`;

export function ExperienceSession() {
  const { id } = useParams();
  const query = useSessionExperience(id);
  const title = useRef<HTMLHeadingElement>(null);
  const s = query.data;
  const refusal = query.error instanceof ApiError ? query.error : null;
  useFocusToArrival(s ? `experience-${id}` : refusal?.status === 403 ? "reserve" : query.isError ? "erreur" : null, title);

  if (refusal?.status === 404 && refusal.code !== "no_member" && !s) return <NotFound />;

  const back = (
    <Breadcrumb
      items={[
        { libelle: "Accueil", to: "/" },
        { libelle: "Semisto Experience", to: "/member/experience" },
        { libelle: s?.name ?? "Activité" },
      ]}
    />
  );

  if (!s)
    return (
      <div className="hb-page mx-auto flex max-w-5xl flex-col gap-4 pb-10">
        {back}
        <h1 ref={title} tabIndex={-1} className={`m-0 text-3xl focus:outline-none ${serif}`}>
          Activité
        </h1>
        {refusal?.status === 404 ? (
          <p className={`m-0 p-5 text-encre-douce ${cardClass}`}>Ton compte n'a pas de fiche membre : l'Espace Membre n'a rien à te montrer.</p>
        ) : refusal?.status === 403 ? (
          <p className={`m-0 p-5 text-encre-douce ${cardClass}`} data-testid="experience-reserve">
            Semisto Experience est réservé aux membres de l'association.
          </p>
        ) : initialFailure(query) ? (
          <Failure quoi="cette activité" query={query} testId="experience-session-echec" />
        ) : (
          <p role="status" className="m-0 text-texte-discret">
            Chargement de l'activité…
          </p>
        )}
      </div>
    );

  return (
    <div className="hb-page mx-auto flex max-w-5xl flex-col gap-5 pb-10" data-testid="experience-session">
      {back}
      <header className="flex items-start gap-3">
        <span aria-hidden="true" className="flex h-12 w-12 flex-none items-center justify-center rounded-xl bg-[#B01A19]/10 text-[#B01A19]">
          <MemberIcon name="sprout" size={24} />
        </span>
        <div className="min-w-0">
          <h1 ref={title} tabIndex={-1} className={`m-0 text-3xl [overflow-wrap:anywhere] focus:outline-none ${serif}`}>
            {s.name}
          </h1>
          <p className="m-0 mt-1 text-sm text-texte-discret">{s.subtitle}</p>
        </div>
      </header>
      {s.cancelled_notice && (
        <p className={`m-0 p-5 text-sm text-[#B01A19] ${cardClass}`} data-testid="experience-annulee">
          {s.cancelled_notice}
        </p>
      )}
      <div className="grid items-start gap-5 lg:grid-cols-[1fr_20rem]">
        <Registrants s={s} />
        <div className="flex flex-col gap-5">
          <section className={`${cardClass} p-6`} aria-labelledby="experience-apres" data-testid="experience-apres">
            <h2 id="experience-apres" className={`m-0 text-xl ${serif}`}>
              {s.after.title}
            </h2>
            <p className="m-0 mt-2 text-sm text-texte-discret">{s.after.body}</p>
            <ul className="m-0 mt-4 flex list-none flex-wrap gap-2 p-0">
              {s.after.links.map((l) => (
                <li key={l.key}>
                  {l.href.startsWith("/app/") ? (
                    <Link to={l.href.replace(/^\/app/, "")} className={continuationLinkClass}>
                      {l.label}
                    </Link>
                  ) : (
                    <a href={l.href} className={continuationLinkClass}>
                      {l.label}
                    </a>
                  )}
                </li>
              ))}
            </ul>
          </section>
          <section className={`${cardClass} p-6`} aria-labelledby="experience-documents" data-testid="experience-documents">
            <h2 id="experience-documents" className={`m-0 text-xl ${serif}`}>
              {s.documents.title}
            </h2>
            <p className="m-0 mt-2 text-sm text-texte-discret">{s.documents.body}</p>
            <Link to={s.documents.href.replace(/^\/app/, "")} className={`mt-4 ${buttonClass}`}>
              {s.documents.label}
            </Link>
          </section>
        </div>
      </div>
      {s.profitability && <Profitability p={s.profitability} />}
      {s.statement && <Countdown d={s.statement} />}
      {s.feedbacks && <Review f={s.feedbacks} />}
      <GroupEmail s={s} />
    </div>
  );
}

function Registrants({ s }: { s: SessionExperience }) {
  const r = s.registrants;
  return (
    <section className={`${cardClass} p-6`} aria-labelledby="experience-inscrits" data-testid="experience-inscrits">
      <div className="flex flex-wrap items-baseline justify-between gap-2">
        <h2 id="experience-inscrits" className={`m-0 text-xl ${serif}`}>
          {r.title}
        </h2>
        <span className="text-sm text-texte-discret" data-testid="experience-jauge">
          {r.gauge}
        </span>
      </div>
      {r.below_min && (
        <p className="m-0 mt-2 text-sm text-[#B01A19]" data-testid="experience-sous-minimum">
          {r.below_min}
        </p>
      )}
      {r.people.length > 0 ? (
        <ul className="m-0 mt-4 list-none p-0 text-sm text-encre-douce">
          {r.people.map((p) => (
            <li key={p.relay_id} className="border-b border-encre/7 last:border-0" data-testid="experience-inscrit">
              <Link to={p.href.replace(/^\/app/, "")} className={`group flex min-h-11 items-center justify-between gap-3 py-2 no-underline ${focus}`}>
                <span className="min-w-0">
                  <span className="font-medium text-encre [overflow-wrap:anywhere] group-hover:text-[#B01A19]">{p.name}</span>
                  {p.messages && <span className="text-texte-discret"> · {p.messages}</span>}
                  {p.replied && <span className="text-[#B01A19]"> · {p.replied}</span>}
                </span>
                <span className="flex-none text-xs font-semibold text-[#B01A19]">
                  {p.write}
                  <span className="sr-only"> à {p.name}</span>
                </span>
              </Link>
            </li>
          ))}
        </ul>
      ) : (
        <p className="m-0 mt-4 text-sm text-texte-discret">{r.none}</p>
      )}
      <p className="m-0 mt-4 text-xs text-texte-discret">{r.privacy}</p>
    </section>
  );
}

function Profitability({ p }: { p: NonNullable<SessionExperience["profitability"]> }) {
  return (
    <section className={`${cardClass} p-6`} aria-labelledby="experience-rentabilite" data-testid="experience-rentabilite">
      <h2 id="experience-rentabilite" className={`m-0 text-xl ${serif}`}>
        {p.title}
      </h2>
      <p className="m-0 mt-1 text-sm text-texte-discret">{p.hint}</p>
      <div tabIndex={0} role="region" aria-label="Tableau de rentabilité, défilable" className={`mt-4 overflow-x-auto rounded-lg ${focus}`}>
        <table className="w-full text-sm">
          <thead>
            <tr className="text-left text-xs uppercase tracking-[0.1em] text-texte-discret">
              <td className="py-2 pr-3" />
              <th scope="col" className="py-2 pr-3 text-right font-semibold">
                {p.headers.revenue}
              </th>
              <th scope="col" className="py-2 pr-3 text-right font-semibold">
                {p.headers.costs}
              </th>
              <th scope="col" className="py-2 text-right font-semibold">
                {p.headers.share}
              </th>
            </tr>
          </thead>
          <tbody>
            {p.rows.map((r) => (
              <tr
                key={r.key}
                className={`border-t border-encre/7 ${r.key === "now" ? "font-semibold text-encre" : ""}`}
                data-testid={`rentabilite-${r.key}`}
              >
                <th scope="row" className="py-2.5 pr-3 text-left font-[inherit] text-encre-douce">
                  {r.label}
                </th>
                <td className="py-2.5 pr-3 text-right tabular-nums whitespace-nowrap">{r.revenue}</td>
                <td className="py-2.5 pr-3 text-right tabular-nums whitespace-nowrap">{r.costs}</td>
                <td className="py-2.5 text-right tabular-nums whitespace-nowrap text-[#2D6A4F]">{r.share}</td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>
      <p className="m-0 mt-3 text-xs text-texte-discret">{p.note}</p>
    </section>
  );
}

function Countdown({ d }: { d: NonNullable<SessionExperience["statement"]> }) {
  return (
    <section className={`${cardClass} p-6`} aria-labelledby="experience-decompte" data-testid="experience-decompte">
      <div className="flex flex-wrap items-baseline justify-between gap-2">
        <h2 id="experience-decompte" className={`m-0 text-xl ${serif}`}>
          {d.title}
        </h2>
        <span className="text-sm text-texte-discret">{d.status}</span>
      </div>
      {d.figures ? (
        <>
          <dl className="m-0 mt-3 rounded-xl border border-encre/10 text-sm">
            {d.figures.map((f) => (
              <div
                key={f.key}
                className={`flex items-baseline justify-between gap-4 border-b border-encre/7 px-4 py-2.5 last:border-0 ${
                  f.key === "invoice" ? "bg-fond-vide/60 font-semibold" : f.key === "net" ? "font-semibold text-encre" : ""
                }`}
                data-testid={`decompte-${f.key}`}
              >
                <dt className="text-encre-douce">{f.label}</dt>
                <dd className="m-0 tabular-nums text-encre">{f.amount}</dd>
              </div>
            ))}
          </dl>
          {d.footnote && <p className="m-0 mt-2 text-xs text-texte-discret">{d.footnote}</p>}
          {d.invoice && (
            <div className="mt-4 rounded-xl bg-fond-vide/60 p-4 text-sm text-encre-douce" data-testid={`decompte-facture-${d.invoice.key}`}>
              <p className="m-0 font-semibold text-encre">{d.invoice.title}</p>
              {d.invoice.lines.map((l) => (
                <p key={l} className="m-0 mt-1 whitespace-pre-line">
                  {l}
                </p>
              ))}
              {d.invoice.hint && <p className="m-0 mt-2 text-xs text-texte-discret">{d.invoice.hint}</p>}
            </div>
          )}
        </>
      ) : (
        <p className="m-0 mt-2 text-sm text-texte-discret">{d.no_rule}</p>
      )}
    </section>
  );
}

function Review({ f }: { f: NonNullable<SessionExperience["feedbacks"]> }) {
  return (
    <section className={`${cardClass} p-6`} aria-labelledby="experience-avis" data-testid="experience-avis">
      <div className="flex flex-wrap items-baseline justify-between gap-2">
        <h2 id="experience-avis" className={`m-0 text-xl ${serif}`}>
          {f.title}
        </h2>
        <span className="text-sm text-texte-discret">{f.summary}</span>
      </div>
      <ul className="m-0 mt-4 list-none p-0 text-sm">
        {f.items.map((a) => (
          <li key={a.id} className="border-b border-encre/7 py-2.5 last:border-0" data-testid="experience-un-avis">
            <span aria-hidden="true">
              <span className="text-[#B01A19]">{"★".repeat(a.rating)}</span>
              <span className="text-filet-champ">{"★".repeat(Math.max(f.max - a.rating, 0))}</span>
            </span>
            <span className="sr-only">
              {a.rating} sur {f.max}
            </span>
            {a.comment && <p className="m-0 mt-1 whitespace-pre-line text-encre-douce">{a.comment}</p>}
          </li>
        ))}
      </ul>
      <p className="m-0 mt-3 text-xs text-texte-discret">{f.privacy}</p>
    </section>
  );
}

function messageOf(err: unknown) {
  const e = err instanceof ApiError ? (err.details.error as { message?: unknown; fields?: unknown } | undefined) : undefined;
  return {
    message: typeof e?.message === "string" ? e.message : "L'e-mail n'est pas parti : réessaie dans un instant.",
    fields: Array.isArray(e?.fields) ? (e.fields as string[]) : [],
  };
}

// « Écrire aux inscrits » : l'objet et le message, puis une confirmation dans
// la page (la v1 demandait `turbo_confirm`) ; l'envoi rend la session relue.
function GroupEmail({ s }: { s: SessionExperience }) {
  const id = useParams().id;
  const e = s.email;
  const uid = useId();
  const object = useRef<HTMLInputElement>(null);
  const message = useRef<HTMLTextAreaElement>(null);
  const sendButton = useRef<HTMLButtonElement>(null);
  const [topic, setTopic] = useState("");
  const [body, setBody] = useState("");
  const [confirm, setConfirm] = useState(false);
  const [invalid, setInvalid] = useState<string[]>([]);
  const [error, setError, nError] = useAlertText();
  const [announcement, announce] = useAnnouncer();
  const write = useWriteToRegistrants(id);

  const refuse = (text: string, fields: string[]) => {
    setInvalid(fields);
    setError(text);
    (fields.includes("subject") ? object : fields.includes("body") ? message : sendButton).current?.focus();
  };

  const request = (ev: FormEvent) => {
    ev.preventDefault();
    if (write.isPending) return;
    const empty = [!topic.trim() && "subject", !body.trim() && "body"].filter(Boolean) as string[];
    if (empty.length) return refuse(empty[0] === "subject" ? "Écris un objet." : "Écris un message.", empty);
    setInvalid([]);
    setError(null);
    setConfirm(true);
  };

  const send = async () => {
    try {
      const r = await write.mutateAsync({ subject: topic.trim(), body: body.trim() });
      setConfirm(false);
      setTopic("");
      setBody("");
      announce(r.notice);
      sendButton.current?.focus();
    } catch (err) {
      setConfirm(false);
      const { message: text, fields: fields } = messageOf(err);
      refuse(text, fields);
    }
  };

  // Le message d'erreur parle d'UN champ (le premier refusé) : lui seul le porte en description.
  const described = (field: string) => (invalid[0] === field && error ? `${uid}-erreur` : undefined);

  return (
    <section className={`${cardClass} p-6`} aria-labelledby="experience-email" data-testid="experience-email">
      <h2 id="experience-email" className={`m-0 text-xl ${serif}`}>
        {e.title}
      </h2>
      <p className="m-0 mt-1 text-sm text-texte-discret">{e.hint}</p>
      <form className="mt-4 flex flex-col gap-3" onSubmit={request} noValidate>
        <div>
          <label htmlFor={`${uid}-objet`} className="text-sm font-medium text-encre-douce">
            {e.subject_label}
          </label>
          <input
            ref={object}
            id={`${uid}-objet`}
            value={topic}
            onChange={(v) => setTopic(v.target.value)}
            maxLength={160}
            required
            aria-invalid={invalid.includes("subject") || undefined}
            aria-describedby={described("subject")}
            className={fieldClass}
          />
        </div>
        <div>
          <label htmlFor={`${uid}-message`} className="text-sm font-medium text-encre-douce">
            {e.body_label}
          </label>
          <textarea
            ref={message}
            id={`${uid}-message`}
            value={body}
            onChange={(v) => setBody(v.target.value)}
            rows={7}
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
          <button
            ref={sendButton}
            type="submit"
            disabled={!e.can_send}
            aria-disabled={write.isPending || undefined}
            aria-expanded={confirm}
            className={`${buttonClass} disabled:cursor-not-allowed disabled:opacity-50`}
          >
            {e.send_label}
          </button>
          {confirm && (
            <ConfirmationOnline
              texte={e.confirm}
              libelle={e.send_label}
              envoi={write.isPending}
              onConfirm={() => void send()}
              onCancel={() => {
                setConfirm(false);
                sendButton.current?.focus();
              }}
              testId="experience-email-confirmation"
            />
          )}
        </div>
      </form>
      <p role="status" className="sr-only" data-testid="experience-annonce">
        {announcement}
      </p>
      {e.history.length > 0 && (
        <>
          <h3 className="m-0 mt-6 text-xs font-semibold uppercase tracking-[0.13em] text-texte-discret">{e.history_title}</h3>
          <ul className="m-0 mt-2 list-none p-0 text-sm" data-testid="experience-historique">
            {e.history.map((b) => (
              <li key={b.id} className="border-b border-encre/7 py-1 last:border-0">
                <details>
                  <summary className={`flex min-h-11 cursor-pointer items-center ${focus}`}>
                    <span>
                      <span className="font-medium text-encre">{b.subject}</span>
                      <span className="text-texte-discret"> · {b.meta}</span>
                    </span>
                  </summary>
                  <p className="m-0 mt-1 mb-2 whitespace-pre-line text-encre-douce">{b.body}</p>
                </details>
              </li>
            ))}
          </ul>
        </>
      )}
    </section>
  );
}
