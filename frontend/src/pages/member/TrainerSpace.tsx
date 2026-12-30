import { useRef } from "react";
import { Link } from "react-router";
import { ApiError } from "../../api/client";
import { useTrainerSpace, type TrainerCard, type TrainerSpace as Data, type TrainerResource } from "../../api/trainerSpace";
import { Failure, initialFailure } from "../../ui/Failure";
import { useFocusToArrival } from "../project/arrivalAnnouncement";
import { MemberIcon, type MemberIcon as IconName } from "./memberIcons";

// L'Espace formateur v2, d'après l'écran My Semisto (my_semisto/trainer/index) :
// les ressources que l'équipe Academy partage (modèle PowerPoint, logos…), par
// hub et par sous-dossier, puis les activités que j'anime, à venir et passées.
// En-tête aligné sur Accueil membre / DESIGN.md (plus de bandeau mp-hero).
// Root of the trainer space: no breadcrumb. « Accueil › Espace formateur » only
// repeats the page. Deeper pages (an activity) keep the trail.

const focus = "focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune";
const COLORS = ["#2D6A4F", "#5B5781", "#B01A19", "#B86E00"];
const eyebrowClass = "m-0 mb-2.5 text-sur-titre font-black uppercase tracking-[.12em] text-pole-academy-texte";
const h1TitleClass =
  "m-0 text-h1-mobile font-black leading-[1.1] text-encre focus:outline-none md:text-h1 md:leading-[1.08] md:tracking-[-.02em]";

export function TrainerSpace() {
  const query = useTrainerSpace();
  const title = useRef<HTMLHeadingElement>(null);
  const d = query.data;
  const refusal = query.error instanceof ApiError ? query.error : null;
  useFocusToArrival(d ? "formateur" : refusal ? `refus-${refusal.status}` : query.isError ? "erreur" : null, title);

  return (
    <div className="mx-auto flex max-w-5xl flex-col gap-sections pb-10" data-testid="espace-formateur">
      <header data-testid="formateur-entete">
        <p className={eyebrowClass}>Semisto Academy</p>
        <h1 ref={title} tabIndex={-1} className={h1TitleClass}>
          Espace formateur
        </h1>
      </header>
      {d ? (
        <Content d={d} />
      ) : refusal?.status === 404 && refusal.code === "not_a_trainer" ? (
        <p className="m-0 rounded-2xl border border-encre/10 bg-white p-5 text-encre-douce" data-testid="formateur-aucune">
          Tu n'animes aucune activité Academy : l'Espace formateur s'ouvre quand l'équipe t'en confie une.{" "}
          <Link to="/member/activities" className={`inline-flex min-h-11 items-center font-semibold text-prune underline ${focus}`}>
            Mes activités
          </Link>
        </p>
      ) : refusal?.status === 404 ? (
        <p className="m-0 rounded-2xl border border-encre/10 bg-white p-5 text-encre-douce">
          Ton compte n'a pas de fiche membre : l'Espace Membre n'a rien à te montrer.
        </p>
      ) : refusal?.status === 403 ? (
        <p className="m-0 rounded-2xl border border-encre/10 bg-white p-5 text-encre-douce" data-testid="formateur-reserve">
          L'Espace formateur est réservé aux membres de l'association.
        </p>
      ) : initialFailure(query) ? (
        <Failure quoi="ton Espace formateur" query={query} testId="formateur-echec" />
      ) : (
        <p role="status" className="m-0 text-texte-discret">
          Chargement de ton Espace formateur…
        </p>
      )}
    </div>
  );
}

function Content({ d }: { d: Data }) {
  return (
    <>
      <section aria-labelledby="formateur-ressources" data-testid="formateur-ressources">
        <h2 id="formateur-ressources" className="m-0 text-sm font-semibold uppercase tracking-[0.13em] text-encre-douce">
          Ressources
        </h2>
        {d.resources.length === 0 ? (
          <p
            className="m-0 mt-4 rounded-vide bg-fond-vide px-5 py-6 text-center text-secondaire text-texte-discret"
            data-testid="formateur-ressources-vide"
          >
            L'équipe Academy n'a encore rien partagé ici.
          </p>
        ) : (
          d.resources.map((r) => (
            <div key={r.hub}>
              {d.several_hubs && <h3 className="m-0 mt-4 text-xs font-semibold uppercase tracking-wide text-texte-discret">{r.hub}</h3>}
              {r.folders
                .filter((f) => f.items.some((item) => item.href))
                .map((f, i) => (
                  <div key={f.title ?? `racine-${i}`}>
                    {f.title &&
                      (d.several_hubs ? (
                        <h4 className="m-0 mt-4 text-xs font-semibold text-texte-discret">{f.title}</h4>
                      ) : (
                        <h3 className="m-0 mt-4 text-xs font-semibold text-texte-discret">{f.title}</h3>
                      ))}
                    <ul className="m-0 mt-2 grid list-none gap-2 p-0 sm:grid-cols-2">
                      {f.items
                        .filter((item) => item.href)
                        .map((item, j) => (
                          <li key={item.id}>
                            <Resource r={item} couleur={COLORS[j % COLORS.length]!} />
                          </li>
                        ))}
                    </ul>
                  </div>
                ))}
            </div>
          ))
        )}
      </section>

      {d.sections.map((s) => (
        <section key={s.key} aria-labelledby={`formateur-${s.key}`} data-testid={`formateur-section-${s.key}`}>
          <h2 id={`formateur-${s.key}`} className="m-0 flex items-center gap-2 text-sm font-semibold uppercase tracking-[0.13em]">
            <span className={s.key === "upcoming" ? "text-[#2D6A4F]" : "text-prune"}>{s.label}</span>
            <span className="text-texte-discret">{s.count}</span>
          </h2>
          <ul className="m-0 mt-4 grid list-none gap-4 p-0">
            {s.activities.map((a) => (
              <li key={a.id}>
                <Card a={a} />
              </li>
            ))}
          </ul>
        </section>
      ))}
      {d.sections.length === 0 && (
        <p
          className="m-0 rounded-vide bg-fond-vide px-5 py-6 text-center text-secondaire text-texte-discret"
          data-testid="formateur-vide"
        >
          Aucune activité pour l'instant.
        </p>
      )}
    </>
  );
}

function Resource({ r, couleur: color }: { r: TrainerResource; couleur: string }) {
  const file = r.kind === "file";
  return (
    <a
      href={r.href ?? undefined}
      target={file ? undefined : "_blank"}
      rel={file ? undefined : "noopener"}
      className={`group flex min-h-11 items-center gap-3 rounded-lg border border-encre/10 bg-white px-3 py-2.5 no-underline transition hover:border-[#B01A19]/30 ${focus}`}
      data-testid="formateur-ressource"
    >
      <span aria-hidden="true" className="flex h-9 w-9 flex-none items-center justify-center rounded-lg" style={{ background: `${color}15`, color: color }}>
        <MemberIcon name={file ? "file_text" : "external_link"} size={18} />
      </span>
      <span className="min-w-0 flex-1 text-sm font-medium text-encre [overflow-wrap:anywhere]">{r.name}</span>
      <span className="flex-none text-texte-discret group-hover:text-[#B01A19]">
        <MemberIcon name={file ? "download" : "arrow_right"} />
        <span className="sr-only">{file ? " (télécharger)" : " (nouvel onglet)"}</span>
      </span>
    </a>
  );
}

function Card({ a }: { a: TrainerCard }) {
  return (
    <Link
      to={a.href.replace(/^\/app/, "")}
      className={`group block rounded-2xl border border-encre/10 bg-white p-5 no-underline transition hover:-translate-y-0.5 hover:border-prune/25 hover:shadow-lg ${focus}`}
      data-testid="formateur-carte"
    >
      <div className="flex items-start justify-between gap-3">
        <div className="min-w-0">
          <h3 className="m-0 text-h3-carte font-black text-encre [overflow-wrap:anywhere] group-hover:text-pole-academy-texte">
            {a.name}
          </h3>
          {a.type && <p className="m-0 mt-0.5 text-xs font-medium uppercase tracking-wide text-texte-discret">{a.type}</p>}
        </div>
        <span className="inline-flex flex-none items-center gap-1.5 rounded-full bg-encre/7 px-2.5 py-1 text-xs font-medium text-encre-douce">
          <span aria-hidden="true" className="h-1.5 w-1.5 rounded-full" style={{ background: a.status.color }} />
          {a.status.label}
        </span>
      </div>
      <div className="mt-4 flex flex-wrap items-center gap-x-4 gap-y-1.5 text-sm text-texte-discret">
        <Meta icon="calendar">{a.dates}</Meta>
        {a.sessions && <Meta icon="clock">{a.sessions}</Meta>}
        {a.place && <Meta icon="map_pin">{a.place}</Meta>}
        <Meta icon="users" testId="formateur-confirmes">
          {a.confirmed}
        </Meta>
        <span aria-hidden="true" className="ml-auto text-encre transition-transform group-hover:translate-x-0.5">
          <MemberIcon name="arrow_right" />
        </span>
      </div>
    </Link>
  );
}

function Meta({ icon, testId, children }: { icon: IconName; testId?: string; children: string }) {
  return (
    <span className="inline-flex items-center gap-1.5" data-testid={testId}>
      <MemberIcon name={icon} size={15} className="text-texte-discret" />
      {children}
    </span>
  );
}
