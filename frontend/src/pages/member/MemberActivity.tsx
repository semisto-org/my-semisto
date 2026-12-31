import { useEffect, useRef, type ReactNode } from "react";
import { useParams, useNavigate } from "react-router";
import { ApiError } from "../../api/client";
import { useActivityRecord, type ActivityDocument, type InfosPractices, type TimelineSession } from "../../api/memberActivities";
import { RichText } from "../../components/RichText";
import { useScrollToHash } from "../../lib/scrollToHash";
import { Failure, initialFailure } from "../../ui/Failure";
import { Breadcrumb } from "../../ui/Navigation";
import { NotFound } from "../NotFound";
import { useFocusToArrival } from "../project/arrivalAnnouncement";
import { ActivityProgram } from "./ActivityProgram";
import { SessionReview } from "./SessionReview";
import { Carpool } from "./Carpool";
import { TrainerAlbum, DocumentUpload, TrainerActions, DocumentRemoval } from "./TrainerActions";
import { MemberIcon } from "./memberIcons";
import "../../styles/herbarium.css";
import appleTree from "../../../../app/assets/images/my_semisto/pommier.webp";

// La fiche d'une activité dans l'Espace Membre v2, d'après l'écran My Semisto
// (my_semisto/academy/show.html.erb et ses partiels) : l'en-tête et la
// progression, mon inscription, la session vedette et ses infos pratiques, la
// frise « Toutes les sessions », les documents, le covoiturage, le
// trombinoscope partagé. Côté membre on dit « activité », jamais « formation ».
// Un formateur qui lit la fiche sans y être inscrit y dépose et retire des
// documents et pose l'album de chaque session (`trainer_tools`).

const focus = "focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune";
const cardClass = "rounded-2xl border border-encre/10 bg-white";
const serif = "font-[family-name:var(--font-display)] font-medium text-encre";
const labelClass = "m-0 text-xs font-semibold uppercase tracking-wide text-texte-discret";

const TINTS: Record<string, string> = {
  settled: "bg-tuile-pousse text-ton-succes ring-ton-succes/20",
  covered: "bg-tuile-pousse text-ton-succes ring-ton-succes/20",
  partial: "bg-tuile-ble text-ton-attention ring-ton-attention/20",
  unpaid: "bg-tuile-rose text-ton-erreur ring-ton-erreur/15",
  refund_due: "bg-tuile-rose text-ton-erreur ring-ton-erreur/15",
};

const PILLS: Record<TimelineSession["pill"]["key"], string> = {
  cancelled: "bg-encre/7 text-encre-douce",
  past: "bg-encre/7 text-encre-douce",
  next: "bg-tuile-lavande text-prune ring-1 ring-inset ring-prune/30",
  upcoming: "bg-tuile-lavande text-prune",
};

export function MemberActivity() {
  const { id } = useParams();
  const query = useActivityRecord(id);
  const title = useRef<HTMLHeadingElement>(null);
  const navigate = useNavigate();
  const f = query.data;
  const refusal = query.error instanceof ApiError ? query.error : null;
  // Comme la v1, une activité que j'anime sans y être inscrit·e s'ouvre dans l'Espace formateur.
  useEffect(() => {
    // L'Espace formateur est un écran React : on y va sans recharger, sans laisser cette page dans l'historique.
    if (f?.trainer_space) navigate(f.trainer_space.replace(/^\/app/, ""), { replace: true });
  }, [f?.trainer_space, navigate]);
  useFocusToArrival(f && !f.trainer_space ? `activite-${id}` : refusal?.status === 403 ? "reserve" : query.isError ? "erreur" : null, title);
  // The member home opens « #covoiturage » and « #documents » (#377): after the title's focus, the anchor wins.
  useScrollToHash(Boolean(f && !f.trainer_space));

  if (refusal?.status === 404 && refusal.code !== "no_member" && !f) return <NotFound />;

  const back = (
    <Breadcrumb
      items={[
        { libelle: "Accueil", to: "/" },
        { libelle: "Mes activités", to: "/member/activities" },
        { libelle: f?.name ?? "Activité" },
      ]}
    />
  );

  if (!f || f.trainer_space)
    return (
      <div className="hb-page mx-auto flex max-w-5xl flex-col gap-4 pb-10">
        {back}
        <h1 ref={title} tabIndex={-1} className={`m-0 text-[clamp(1.75rem,5vw,2.5rem)] leading-tight focus:outline-none ${serif}`}>
          Activité
        </h1>
        {f?.trainer_space ? (
          <p role="status" className="m-0 text-texte-discret" data-testid="activite-formateur">
            Ouverture de ton Espace formateur…
          </p>
        ) : refusal?.status === 404 ? (
          <p className={`m-0 p-5 text-encre-douce ${cardClass}`}>Ton compte n'a pas de fiche membre : l'Espace Membre n'a rien à te montrer.</p>
        ) : refusal?.status === 403 ? (
          <p className={`m-0 p-5 text-encre-douce ${cardClass}`} data-testid="activite-reserve">
            Les activités sont réservées aux membres de l'association.
          </p>
        ) : initialFailure(query) ? (
          <Failure quoi="cette activité" query={query} testId="activite-echec" />
        ) : (
          <p role="status" className="m-0 text-texte-discret">
            Chargement de l'activité…
          </p>
        )}
      </div>
    );

  const v = f.featured;
  return (
    <TrainerActions activityId={f.id} outils={f.trainer_tools} cle={["my-activity", id]}>
      <div className="hb-page mx-auto flex max-w-5xl flex-col gap-5 pb-10" data-testid="fiche-activite">
        {back}
        <section className="mp-hero !mt-0" data-testid="activite-entete">
          <div className="mp-hero__text">
            <p className="mh-eyebrow">{f.eyebrow}</p>
            <h1 ref={title} tabIndex={-1} className="mp-hero__title [overflow-wrap:anywhere] focus:outline-none">
              {f.name}
            </h1>
            {(f.album_url || f.progress) && (
              <div className="mp-hero__actions">
                {f.album_url && (
                  <a href={f.album_url} target="_blank" rel="noopener" className="mh-btn-ghost link-plain" data-testid="activite-album">
                    <MemberIcon name="images" />
                    Album photos de l'activité<span className="sr-only"> (nouvel onglet)</span>
                  </a>
                )}
                {f.progress && (
                  <div className="w-full max-w-sm basis-full" data-testid="activite-progression">
                    <div className="flex items-center justify-between text-xs font-medium text-texte-discret">
                      <span>{f.progress.label}</span>
                      <span>{f.progress.percent} %</span>
                    </div>
                    <div
                      className="mt-1.5 h-2 w-full overflow-hidden rounded-full bg-encre/10"
                      role="progressbar"
                      aria-label={f.progress.label}
                      aria-valuemin={0}
                      aria-valuemax={100}
                      aria-valuenow={f.progress.percent}
                    >
                      <div className="h-full rounded-full bg-encre" style={{ width: `${f.progress.percent}%` }} />
                    </div>
                  </div>
                )}
              </div>
            )}
          </div>
          <img src={appleTree} alt="" className="mp-hero__pic" width={210} height={262} />
        </section>

        {f.registration && (
          <section className={`${cardClass} p-6`} aria-labelledby="activite-inscription" data-testid="activite-inscription">
            <h2 id="activite-inscription" className={`m-0 text-lg ${serif}`}>
              Mon inscription
            </h2>
            <div className="mt-3 flex flex-wrap items-center gap-3">
              <span
                className={`rounded-full px-2.5 py-1 text-xs font-semibold ring-1 ring-inset ${TINTS[f.registration.state] ?? "bg-encre/7 text-encre-douce ring-encre/10"}`}
                data-testid="activite-paiement"
              >
                {f.registration.label}
              </span>
              {f.registration.amounts && <span className="text-sm tabular-nums text-texte-discret">{f.registration.amounts}</span>}
            </div>
          </section>
        )}

        {v && (
          <>
            <section
              className={`${cardClass} overflow-hidden p-6`}
              aria-labelledby="activite-vedette"
              data-testid="activite-vedette"
            >
              <div className="flex flex-wrap items-center justify-between gap-2">
                <p
                  className="m-0 inline-flex items-center gap-1.5 text-xs font-semibold uppercase tracking-[0.13em]"
                  style={{ color: v.state === "past" ? "#5B5781" : "#2D6A4F" }}
                >
                  <MemberIcon name="calendar_clock" size={15} />
                  {v.eyebrow}
                </p>
                {v.countdown && (
                  <span className="rounded-full bg-tuile-lavande px-3 py-1 text-xs font-semibold text-prune" data-testid="activite-compte-a-rebours">
                    {v.countdown}
                  </span>
                )}
              </div>
              <h2 id="activite-vedette" className={`m-0 mt-2 text-xl [overflow-wrap:anywhere] ${serif}`}>
                {v.heading}
              </h2>
              {v.dates && <p className="m-0 mt-1 text-sm font-medium text-encre-douce">{v.dates}</p>}
              {v.appointment && <p className="m-0 mt-0.5 text-sm text-texte-discret">{v.appointment}</p>}
              {v.notes_html && <RichText html={v.notes_html} level={3} className="mt-3 text-sm text-encre-douce" />}
              <Album url={v.album_url} />
              <TrainerAlbum sessionId={v.id} valeur={v.album_input} />
              <DocumentsSession documents={v.documents} />
              <SessionReview activityId={f.id} sessionId={v.id} review={v.feedback} />
            </section>
            {v.practical && (
              <section className={`${cardClass} p-6`} aria-labelledby="activite-pratique" data-testid="activite-pratique">
                <h2 id="activite-pratique" className={`m-0 text-lg ${serif}`}>
                  Infos pratiques
                </h2>
                <div className="mt-4">
                  <Practice p={v.practical} niveau={3} />
                </div>
              </section>
            )}
          </>
        )}

        <ActivityProgram program={f.program} />

        {f.sessions.length > 0 && (
          <section aria-labelledby="activite-frise" data-testid="activite-frise">
            <h2 id="activite-frise" className="m-0 text-sm font-semibold uppercase tracking-[0.13em] text-texte-discret">
              Toutes les sessions <span className="text-texte-discret">({f.sessions.length})</span>
            </h2>
            <ul className="m-0 mt-4 flex list-none flex-col gap-2.5 p-0">
              {f.sessions.map((s) => (
                <li key={s.id}>
                  <Row s={s} activityId={f.id} />
                </li>
              ))}
            </ul>
          </section>
        )}

        <section id="documents" aria-labelledby="activite-documents-titre" className="flex scroll-mt-6 flex-col gap-4" data-testid="activite-documents">
          {/* Le titre de la section : « Ajouter un document » (h3) se range dessous. */}
          <h2 id="activite-documents-titre" className="sr-only">
            Documents
          </h2>
          {f.general_documents.length > 0 && (
            <details className={`${cardClass} overflow-hidden`} data-testid="activite-documents-generaux">
              <summary className={`flex min-h-11 cursor-pointer items-center gap-2.5 p-4 text-sm font-semibold text-encre-douce ${focus}`}>
                Documents généraux ({f.general_documents.length})
              </summary>
              <ul className="m-0 flex list-none flex-col gap-2 border-t border-encre/7 p-4">
                {f.general_documents.map((d) => (
                  <Document key={d.id} d={d} />
                ))}
              </ul>
            </details>
          )}
          {f.documents_empty && (
            <p
              className="m-0 rounded-vide bg-fond-vide px-5 py-6 text-center text-secondaire text-texte-discret"
              data-testid="activite-sans-documents"
            >
              Aucun document disponible pour le moment.
            </p>
          )}
          <DocumentUpload />
        </section>

        {f.carpooling && <Carpool activityId={f.id} c={f.carpooling} />}

        {f.participants && (
          <section aria-labelledby="activite-participants" data-testid="activite-participants">
            <h2 id="activite-participants" className="m-0 text-sm font-semibold uppercase tracking-[0.13em] text-texte-discret">
              {f.participants.length === 1 ? "Participant" : "Participants"} ({f.participants.length})
            </h2>
            <ul className={`m-0 mt-4 flex list-none flex-col p-0 ${cardClass}`}>
              {f.participants.map((p, i) => (
                <li
                  key={i}
                  className="flex flex-wrap items-center gap-x-6 border-b border-encre/7 px-4 py-1 text-sm last:border-0"
                  data-testid="activite-participant"
                >
                  <span className="inline-flex min-h-11 min-w-40 items-center font-medium text-encre">{p.name}</span>
                  {p.email ? (
                    <a href={`mailto:${p.email}`} className={`inline-flex min-h-11 items-center text-prune underline [overflow-wrap:anywhere] ${focus}`}>
                      {p.email}
                    </a>
                  ) : (
                    <span className="inline-flex min-h-11 items-center text-texte-discret">Email non renseigné</span>
                  )}
                  {p.phone ? (
                    <a href={`tel:${p.phone}`} className={`inline-flex min-h-11 items-center text-prune underline ${focus}`}>
                      {p.phone}
                    </a>
                  ) : (
                    <span className="inline-flex min-h-11 items-center text-texte-discret">Téléphone non renseigné</span>
                  )}
                </li>
              ))}
            </ul>
          </section>
        )}

        <p className="m-0 flex flex-wrap gap-2">
          <a href={f.whatsapp_url} target="_blank" rel="noopener" className="mh-btn-ghost link-plain" data-testid="activite-whatsapp">
            <MemberIcon name="message_circle" className="text-[#25D366]" />
            Une question ?<span className="sr-only"> (WhatsApp, nouvel onglet)</span>
          </a>
        </p>
      </div>
    </TrainerActions>
  );
}

function Row({ s, activityId }: { s: TimelineSession; activityId: number }) {
  return (
    <details className={`${cardClass} overflow-hidden`} data-testid="activite-session">
      <summary className={`flex min-h-11 cursor-pointer items-center gap-3 p-4 ${focus}`}>
        <span
          aria-hidden="true"
          className="flex h-8 w-8 flex-none items-center justify-center rounded-full bg-[#5B5781]/10 text-sm font-semibold text-[#5B5781]"
        >
          {s.index}
        </span>
        <span className="min-w-0 flex-1">
          {/* Le sujet est un titre sous « Toutes les sessions » : les notes de la ligne descendent en dessous. */}
          <h3 className={`m-0 text-base font-medium [overflow-wrap:anywhere] ${s.state === "cancelled" ? "text-texte-discret line-through" : "text-encre"}`}>
            {/* « Session N » se dit déjà quand le sujet manque (le libellé de repli du serveur). */}
            {s.topic !== `Session ${s.index}` && <span className="sr-only">Session {s.index} : </span>}
            {s.topic}
          </h3>
          <span className="block text-xs text-texte-discret">{s.dates}</span>
        </span>
        <span className={`flex-none rounded-full px-2.5 py-1 text-xs font-medium ${PILLS[s.pill.key]}`}>{s.pill.label}</span>
      </summary>
      <div className="flex flex-col gap-4 border-t border-encre/7 p-4">
        {s.notes_html && <RichText html={s.notes_html} level={4} className="text-sm text-encre-douce" />}
        {s.practical && <Practice p={s.practical} niveau={4} />}
        <Album url={s.album_url} />
        <TrainerAlbum sessionId={s.id} valeur={s.album_input} />
        <DocumentsSession documents={s.documents} />
        <SessionReview activityId={activityId} sessionId={s.id} review={s.feedback} />
      </div>
    </details>
  );
}

// `niveau` : le niveau des titres écrits dans les repas et l'hébergement,
// sous la section qui les porte (h2 « Infos pratiques », ou h3 d'une session).
function Practice({ p, niveau: level }: { p: InfosPractices; niveau: number }) {
  const block = (title: string, content: ReactNode) => (
    <div>
      <p className={labelClass}>{title}</p>
      <div className="mt-1.5 text-sm text-encre-douce">{content}</div>
    </div>
  );
  return (
    <div className="grid gap-4 sm:grid-cols-2" data-testid="infos-pratiques">
      {p.locations.length > 0 &&
        block(
          "Où ça se passe",
          <ul className="m-0 flex list-none flex-col gap-1 p-0">
            {p.locations.map((l, i) => (
              <li key={i}>
                <span className="font-semibold text-encre">{l.name}</span>
                {l.address && `, ${l.address}`}
              </li>
            ))}
          </ul>,
        )}
      {p.day_program_html && block("Déroulé de la journée", <RichText html={p.day_program_html} level={level} />)}
      {p.meals_html && block("Repas", <RichText html={p.meals_html} level={level} />)}
      {p.accommodation_html && block("Hébergement", <RichText html={p.accommodation_html} level={level} />)}
      {p.packing.length > 0 &&
        block(
          "Dans ton sac",
          <ul className="m-0 list-disc pl-5">
            {p.packing.map((x, i) => (
              <li key={i}>{x}</li>
            ))}
          </ul>,
        )}
    </div>
  );
}

function Album({ url }: { url: string | null }) {
  if (!url) return null;
  return (
    <a
      href={url}
      target="_blank"
      rel="noopener"
      className={`mt-4 inline-flex min-h-11 items-center gap-1.5 text-sm font-medium text-prune underline ${focus}`}
      data-testid="session-album"
    >
      <MemberIcon name="images" />
      Album photo de la session<span className="sr-only"> (nouvel onglet)</span>
    </a>
  );
}

function DocumentsSession({ documents }: { documents: ActivityDocument[] }) {
  if (documents.length === 0) return null;
  return (
    <div className="mt-4" data-testid="session-documents">
      <p className={labelClass}>Documents de la session</p>
      <ul className="m-0 mt-2 flex list-none flex-col gap-2 p-0">
        {documents.map((d) => (
          <Document key={d.id} d={d} />
        ))}
      </ul>
    </div>
  );
}

export function Document({ d }: { d: ActivityDocument }) {
  return (
    <li className="flex flex-wrap items-center gap-3 rounded-lg border border-encre/7 bg-white px-3 py-2.5" data-testid="document">
      <span className="flex h-9 w-9 flex-none items-center justify-center rounded-lg bg-[#5B5781]/10 text-[#5B5781]">
        <MemberIcon name="file_text" size={18} />
      </span>
      <span className="min-w-0 flex-1">
        <span className="block text-sm font-medium text-encre [overflow-wrap:anywhere]">{d.name}</span>
        {d.meta && <span className="block text-xs text-texte-discret">{d.meta}</span>}
      </span>
      {d.date && <span className="hidden flex-none text-xs text-texte-discret sm:block">{d.date}</span>}
      {d.download_url && (
        <a
          href={d.download_url}
          aria-label={`Télécharger ${d.name}`}
          className={`inline-flex min-h-11 flex-none items-center text-sm font-semibold text-prune underline ${focus}`}
        >
          Télécharger
        </a>
      )}
      <DocumentRemoval documentId={d.id} nom={d.name} />
    </li>
  );
}
