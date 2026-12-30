import { useRef } from "react";
import { Link, useParams } from "react-router";
import { ApiError } from "../../api/client";
import { trainerActivityKey, useTrainerActivity, type TrainerActivity as Data } from "../../api/trainerSpace";
import { Failure, initialFailure } from "../../ui/Failure";
import { Breadcrumb } from "../../ui/Navigation";
import { NotFound } from "../NotFound";
import { useFocusToArrival } from "../project/arrivalAnnouncement";
import { ActivityProgram } from "./ActivityProgram";
import { TrainerAlbum, DocumentUpload, TrainerActions } from "./TrainerActions";
import { MemberIcon } from "./memberIcons";
import { Document } from "./MemberActivity";
import "../../styles/herbarium.css";

// Une activité dans l'Espace formateur v2, d'après l'écran My Semisto
// (my_semisto/trainer/show) : l'en-tête, les infos générales (dates par
// séance et leur album, lieux, participant·es confirmé·es) et les documents
// destinés aux participant·es, avec le dépôt, le retrait et l'album
// (`TrainerActions`, les mêmes gestes que la fiche).

const focus = "focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune";
const cardClass = "rounded-2xl border border-encre/10 bg-white";
const serif = "font-[family-name:var(--font-display)] font-medium text-encre";
const labelClass = "m-0 flex items-center gap-1.5 text-xs font-semibold uppercase tracking-wide text-texte-discret";

export function TrainerActivity() {
  const { id } = useParams();
  const query = useTrainerActivity(id);
  const title = useRef<HTMLHeadingElement>(null);
  const a = query.data;
  const refusal = query.error instanceof ApiError ? query.error : null;
  useFocusToArrival(a ? `formateur-${id}` : refusal?.status === 403 ? "reserve" : query.isError ? "erreur" : null, title);

  if (refusal?.status === 404 && refusal.code !== "no_member" && !a) return <NotFound />;

  const back = (
    <Breadcrumb
      items={[
        { libelle: "Accueil", to: "/" },
        { libelle: "Espace formateur", to: "/member/trainer" },
        { libelle: a?.name ?? "Activité" },
      ]}
    />
  );

  if (!a)
    return (
      <div className="hb-page mx-auto flex max-w-5xl flex-col gap-4 pb-10">
        {back}
        <h1 ref={title} tabIndex={-1} className={`m-0 text-[clamp(1.75rem,5vw,2.5rem)] leading-tight focus:outline-none ${serif}`}>
          Activité
        </h1>
        {refusal?.status === 404 ? (
          <p className={`m-0 p-5 text-encre-douce ${cardClass}`}>Ton compte n'a pas de fiche membre : l'Espace Membre n'a rien à te montrer.</p>
        ) : refusal?.status === 403 ? (
          <p className={`m-0 p-5 text-encre-douce ${cardClass}`} data-testid="formateur-reserve">
            L'Espace formateur est réservé aux membres de l'association.
          </p>
        ) : initialFailure(query) ? (
          <Failure quoi="cette activité" query={query} testId="formateur-activite-echec" />
        ) : (
          <p role="status" className="m-0 text-texte-discret">
            Chargement de l'activité…
          </p>
        )}
      </div>
    );

  return (
    <TrainerActions activityId={a.id} outils={a.trainer_tools} cle={trainerActivityKey(id)}>
      <div className="hb-page mx-auto flex max-w-5xl flex-col gap-5 pb-10" data-testid="formateur-activite">
        {back}
        <Header a={a} titre={title} />
        <Infos a={a} />
        <ActivityProgram program={a.program} />
        <Documents a={a} />
      </div>
    </TrainerActions>
  );
}

function Header({ a, titre: title }: { a: Data; titre: React.RefObject<HTMLHeadingElement | null> }) {
  return (
    <section className={`${cardClass} overflow-hidden`} data-testid="formateur-activite-entete">
      <div aria-hidden="true" className="h-1.5 w-full bg-[linear-gradient(90deg,#2D6A4F,#EF9B0D,#B01A19)]" />
      <div className="flex flex-wrap items-start justify-between gap-4 p-6">
        <div className="flex min-w-0 items-start gap-4">
          <span aria-hidden="true" className="flex h-12 w-12 flex-none items-center justify-center rounded-xl bg-[#B01A19]/10 text-[#B01A19]">
            <MemberIcon name="graduation_cap" size={24} />
          </span>
          <div className="min-w-0">
            <h1 ref={title} tabIndex={-1} className={`m-0 text-2xl [overflow-wrap:anywhere] focus:outline-none ${serif}`}>
              {a.name}
            </h1>
            {a.type && <p className="m-0 mt-0.5 text-xs font-semibold uppercase tracking-[0.13em] text-texte-discret">{a.type}</p>}
          </div>
        </div>
        <span className="inline-flex flex-none items-center gap-1.5 rounded-full bg-encre/7 px-2.5 py-1 text-xs font-medium text-encre-douce">
          <span aria-hidden="true" className="h-1.5 w-1.5 rounded-full" style={{ background: a.status.color }} />
          {a.status.label}
        </span>
      </div>
      {a.experience_href && (
        <div className="border-t border-encre/7 px-6 py-1">
          <Link
            to={a.experience_href.replace(/^\/app/, "")}
            className={`inline-flex min-h-11 items-center gap-1.5 text-sm font-semibold text-[#B01A19] underline ${focus}`}
            data-testid="formateur-experience"
          >
            Suivre ma session Semisto Experience
          </Link>
        </div>
      )}
    </section>
  );
}

function Infos({ a }: { a: Data }) {
  return (
    <section className={`${cardClass} p-6`} aria-labelledby="formateur-infos" data-testid="formateur-infos">
      <h2 id="formateur-infos" className={`m-0 text-lg ${serif}`}>
        Infos générales
      </h2>
      <div className="mt-4 grid gap-6 md:grid-cols-[3fr_2fr_2fr]">
        <div>
          <h3 className={labelClass}>
            <MemberIcon name="calendar" size={14} />
            Dates
          </h3>
          {a.dates ? (
            <p className="m-0 mt-2 text-sm text-encre-douce" data-testid="formateur-dates">
              {a.dates}
            </p>
          ) : (
            <ul className="m-0 mt-2 flex list-none flex-col gap-1.5 p-0 text-sm text-encre-douce" data-testid="formateur-dates">
              {a.sessions.map((s) => (
                <li key={s.id}>
                  <span className={s.cancelled ? "text-texte-discret line-through" : undefined}>
                    {s.cancelled && <span className="sr-only">Annulée : </span>}
                    {s.line}
                    {s.title && <span className="text-texte-discret"> · {s.title}</span>}
                  </span>
                  {s.album_url && (
                    <a
                      href={s.album_url}
                      target="_blank"
                      rel="noopener"
                      className={`flex min-h-11 items-center gap-1.5 text-sm font-medium text-[#2D6A4F] underline ${focus}`}
                    >
                      <MemberIcon name="images" />
                      Album photo<span className="sr-only"> de la séance du {s.line} (nouvel onglet)</span>
                    </a>
                  )}
                  <TrainerAlbum sessionId={s.id} valeur={s.album_input} />
                </li>
              ))}
            </ul>
          )}
        </div>
        <div>
          <h3 className={labelClass}>
            <MemberIcon name="map_pin" size={14} />
            Lieux
          </h3>
          <ul className="m-0 mt-2 flex list-none flex-col gap-1.5 p-0 text-sm text-encre-douce" data-testid="formateur-lieux">
            {a.places.length > 0 ? a.places.map((p) => <li key={p}>{p}</li>) : <li className="text-texte-discret">Lieu à définir</li>}
          </ul>
        </div>
        <div>
          <h3 className={labelClass}>
            <MemberIcon name="users" size={14} />
            Participant·es
          </h3>
          <p className="m-0 mt-2 text-sm font-semibold text-encre" data-testid="formateur-confirmes">
            {a.seats.confirmed}
            {a.seats.capacity && <span className="font-normal text-texte-discret"> {a.seats.capacity}</span>}
          </p>
          <p className="m-0 mt-1 text-xs text-texte-discret">{a.seats.hint}</p>
          {a.seats.awaiting && <p className="m-0 mt-1 text-xs text-texte-discret">{a.seats.awaiting}</p>}
        </div>
      </div>
    </section>
  );
}

function Documents({ a }: { a: Data }) {
  return (
    <section aria-labelledby="formateur-documents" className="flex flex-col gap-4" data-testid="formateur-documents">
      <div>
        <h2 id="formateur-documents" className="m-0 text-sm font-semibold uppercase tracking-[0.13em] text-encre-douce">
          Documents pour les participant·es
        </h2>
        <p className="m-0 mt-1 text-xs text-texte-discret">Les participant·es les retrouvent sur la page de l'activité, dans « Mes activités ».</p>
      </div>
      {a.general_documents.length > 0 && (
        <ul className="m-0 flex list-none flex-col gap-2 p-0" aria-label="Documents généraux" data-testid="formateur-documents-generaux">
          {a.general_documents.map((d) => (
            <Document key={d.id} d={d} />
          ))}
        </ul>
      )}
      {a.session_documents.map((g) => (
        <div key={g.session_id}>
          <h3 className="m-0 text-xs font-semibold text-texte-discret">{g.label}</h3>
          <ul className="m-0 mt-2 flex list-none flex-col gap-2 p-0">
            {g.documents.map((d) => (
              <Document key={d.id} d={d} />
            ))}
          </ul>
        </div>
      ))}
      {a.documents_empty && (
        <p
          className="m-0 rounded-vide bg-fond-vide px-5 py-6 text-center text-secondaire text-texte-discret"
          data-testid="formateur-sans-documents"
        >
          Aucun document disponible pour le moment.
        </p>
      )}
      <DocumentUpload />
      {a.cannot_upload && (
        <p className="m-0 text-sm text-texte-discret" data-testid="formateur-sans-depot">
          {a.cannot_upload}
        </p>
      )}
    </section>
  );
}
