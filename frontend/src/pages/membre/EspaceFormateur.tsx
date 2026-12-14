import { useRef } from "react";
import { Link } from "react-router";
import { ApiError } from "../../api/client";
import { useEspaceFormateur, type CarteFormateur, type EspaceFormateur as Donnees, type RessourceFormateur } from "../../api/trainerSpace";
import { Echec, echecInitial } from "../../ui/Echec";
import { useFocusALArrivee } from "../projet/annonceDArrivee";
import { IconeMembre, type IconeMembre as NomIcone } from "./iconesMembre";
import "../../styles/herbier.css";
import pommier from "../../../../app/assets/images/my_semisto/pommier.webp";

// L'Espace formateur v2, d'après l'écran My Semisto (my_semisto/trainer/index) :
// les ressources que l'équipe Academy partage (modèle PowerPoint, logos…), par
// hub et par sous-dossier, puis les activités que j'anime, à venir et passées.

const focus = "focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune";
const COULEURS = ["#2D6A4F", "#5B5781", "#B01A19", "#B86E00"];

export function EspaceFormateur() {
  const requete = useEspaceFormateur();
  const titre = useRef<HTMLHeadingElement>(null);
  const d = requete.data;
  const refus = requete.error instanceof ApiError ? requete.error : null;
  useFocusALArrivee(d ? "formateur" : refus ? `refus-${refus.status}` : requete.isError ? "erreur" : null, titre);

  return (
    <div className="hb-page mx-auto max-w-5xl pb-10" data-testid="espace-formateur">
      <section className="mp-hero" data-testid="formateur-entete">
        <div className="mp-hero__text">
          <p className="mh-eyebrow">Semisto Academy</p>
          <h1 ref={titre} tabIndex={-1} className="mp-hero__title focus:outline-none">
            Espace formateur
          </h1>
        </div>
        <img src={pommier} alt="" className="mp-hero__pic" width={210} height={262} />
      </section>
      {d ? (
        <Contenu d={d} />
      ) : (
        <div className="mh-section">
          {refus?.status === 404 && refus.code === "not_a_trainer" ? (
            <p className="m-0 rounded-2xl border border-encre/10 bg-white p-5 text-encre-douce" data-testid="formateur-aucune">
              Tu n'animes aucune activité Academy : l'Espace formateur s'ouvre quand l'équipe t'en confie une.{" "}
              <Link to="/member/activities" className={`inline-flex min-h-11 items-center font-semibold text-prune underline ${focus}`}>
                Mes activités
              </Link>
            </p>
          ) : refus?.status === 404 ? (
            <p className="m-0 rounded-2xl border border-encre/10 bg-white p-5 text-encre-douce">
              Ton compte n'a pas de fiche membre : l'Espace Membre n'a rien à te montrer.
            </p>
          ) : refus?.status === 403 ? (
            <p className="m-0 rounded-2xl border border-encre/10 bg-white p-5 text-encre-douce" data-testid="formateur-reserve">
              L'Espace formateur est réservé aux membres de l'association.
            </p>
          ) : echecInitial(requete) ? (
            <Echec quoi="ton Espace formateur" requete={requete} testId="formateur-echec" />
          ) : (
            <p role="status" className="m-0 text-texte-discret">
              Chargement de ton Espace formateur…
            </p>
          )}
        </div>
      )}
    </div>
  );
}

function Contenu({ d }: { d: Donnees }) {
  return (
    <>
      <section className="mh-section" aria-labelledby="formateur-ressources" data-testid="formateur-ressources">
        <h2 id="formateur-ressources" className="m-0 text-sm font-semibold uppercase tracking-[0.13em] text-encre-douce">
          Ressources
        </h2>
        {d.resources.length === 0 ? (
          <p
            className="m-0 mt-4 rounded-2xl border border-dashed border-encre/20 bg-white/50 px-6 py-6 text-center text-sm text-texte-discret"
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
                            <Ressource r={item} couleur={COULEURS[j % COULEURS.length]!} />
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
        <section key={s.key} className="mh-section" aria-labelledby={`formateur-${s.key}`} data-testid={`formateur-section-${s.key}`}>
          <h2 id={`formateur-${s.key}`} className="m-0 flex items-center gap-2 text-sm font-semibold uppercase tracking-[0.13em]">
            <span className={s.key === "upcoming" ? "text-[#2D6A4F]" : "text-prune"}>{s.label}</span>
            <span className="text-texte-discret">{s.count}</span>
          </h2>
          <ul className="m-0 mt-4 grid list-none gap-4 p-0">
            {s.activities.map((a) => (
              <li key={a.id}>
                <Carte a={a} />
              </li>
            ))}
          </ul>
        </section>
      ))}
      {d.sections.length === 0 && (
        <p
          className="mh-section m-0 rounded-2xl border border-dashed border-encre/20 bg-white/50 px-6 py-10 text-center text-sm text-texte-discret"
          data-testid="formateur-vide"
        >
          Aucune activité pour l'instant.
        </p>
      )}
    </>
  );
}

function Ressource({ r, couleur }: { r: RessourceFormateur; couleur: string }) {
  const fichier = r.kind === "file";
  return (
    <a
      href={r.href ?? undefined}
      target={fichier ? undefined : "_blank"}
      rel={fichier ? undefined : "noopener"}
      className={`group flex min-h-11 items-center gap-3 rounded-lg border border-encre/10 bg-white px-3 py-2.5 no-underline transition hover:border-[#B01A19]/30 ${focus}`}
      data-testid="formateur-ressource"
    >
      <span aria-hidden="true" className="flex h-9 w-9 flex-none items-center justify-center rounded-lg" style={{ background: `${couleur}15`, color: couleur }}>
        <IconeMembre name={fichier ? "file_text" : "external_link"} size={18} />
      </span>
      <span className="min-w-0 flex-1 text-sm font-medium text-encre [overflow-wrap:anywhere]">{r.name}</span>
      <span className="flex-none text-texte-discret group-hover:text-[#B01A19]">
        <IconeMembre name={fichier ? "download" : "arrow_right"} />
        <span className="sr-only">{fichier ? " (télécharger)" : " (nouvel onglet)"}</span>
      </span>
    </a>
  );
}

function Carte({ a }: { a: CarteFormateur }) {
  return (
    <Link
      to={a.href.replace(/^\/app/, "")}
      className={`group block rounded-2xl border border-encre/10 bg-white p-5 no-underline transition hover:-translate-y-0.5 hover:border-brand-600/25 hover:shadow-lg ${focus}`}
      data-testid="formateur-carte"
    >
      <div className="flex items-start justify-between gap-3">
        <div className="min-w-0">
          <h3 className="m-0 font-[family-name:var(--font-display)] text-lg font-medium text-encre [overflow-wrap:anywhere] group-hover:text-[#B01A19]">
            {a.name}
          </h3>
          {a.type && <p className="m-0 mt-0.5 text-xs font-medium uppercase tracking-wide text-texte-discret">{a.type}</p>}
        </div>
        <span className="inline-flex flex-none items-center gap-1.5 rounded-full bg-loam-100/70 px-2.5 py-1 text-xs font-medium text-encre-douce">
          <span aria-hidden="true" className="h-1.5 w-1.5 rounded-full" style={{ background: a.status.color }} />
          {a.status.label}
        </span>
      </div>
      <div className="mt-4 flex flex-wrap items-center gap-x-4 gap-y-1.5 text-sm text-texte-discret">
        <Meta icone="calendar">{a.dates}</Meta>
        {a.sessions && <Meta icone="clock">{a.sessions}</Meta>}
        {a.place && <Meta icone="map_pin">{a.place}</Meta>}
        <Meta icone="users" testId="formateur-confirmes">
          {a.confirmed}
        </Meta>
        <span aria-hidden="true" className="ml-auto text-encre transition-transform group-hover:translate-x-0.5">
          <IconeMembre name="arrow_right" />
        </span>
      </div>
    </Link>
  );
}

function Meta({ icone, testId, children }: { icone: NomIcone; testId?: string; children: string }) {
  return (
    <span className="inline-flex items-center gap-1.5" data-testid={testId}>
      <IconeMembre name={icone} size={15} className="text-texte-discret" />
      {children}
    </span>
  );
}
