import { useEffect, useRef } from "react";
import { Link, useNavigate } from "react-router";
import { ApiError } from "../../api/client";
import { useMesActivites, type CarteActivite, type SectionActivites } from "../../api/memberActivities";
import { Echec, echecInitial } from "../../ui/Echec";
import { Breadcrumb } from "../../ui/Navigation";
import { IconeMembre, type IconeMembre as NomIcone } from "./iconesMembre";
import { useFocusALArrivee } from "../projet/annonceDArrivee";
import "../../styles/herbier.css";
import pommier from "../../../../app/assets/images/my_semisto/pommier.webp";

// « Mes activités » de l'Espace Membre v2, d'après l'écran My Semisto
// (my_semisto/academy/index.html.erb et `_activity_card`) : les activités
// Academy du membre, tous hubs, rangées En cours, À venir, Passées. Côté membre
// on dit « activité », jamais « formation ». Chaque carte ouvre la fiche v2.

const focus = "focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune";

export function MemberActivities() {
  const requete = useMesActivites();
  const titre = useRef<HTMLHeadingElement>(null);
  const navigate = useNavigate();
  const d = requete.data;
  const refus = requete.error instanceof ApiError ? requete.error : null;
  // Comme la v1, un formateur sans inscription part sur son Espace formateur.
  useEffect(() => {
    // L'Espace formateur est un écran React : on y va sans recharger, sans laisser cette page dans l'historique.
    if (d?.trainer_space) navigate(d.trainer_space.replace(/^\/app/, ""), { replace: true });
  }, [d?.trainer_space, navigate]);
  useFocusALArrivee(
    d && !d.trainer_space ? "activites" : refus?.status === 404 ? "sans-fiche" : refus?.status === 403 ? "reserve" : requete.isError ? "erreur" : null,
    titre,
  );

  const entete = (
    <section className="mp-hero" data-testid="activites-entete">
      <div className="mp-hero__text">
        <Breadcrumb items={[{ libelle: "Accueil", to: "/" }, { libelle: "Mes activités" }]} />
        <p className="mh-eyebrow">Semisto Academy</p>
        <h1 ref={titre} tabIndex={-1} className="mp-hero__title focus:outline-none">
          Mes activités
        </h1>
        <p className="mp-hero__lead">Des ressources mises à ta disposition par l'équipe et les participants</p>
        {d && !d.trainer_space && (
          <div className="mp-hero__actions">
            <Link to="/member/herbarium" className="mh-btn-ghost link-plain" data-testid="activites-herbier">
              <IconeMembre name="sprout" />
              Mon herbier
            </Link>
            <a href={d.whatsapp_url} target="_blank" rel="noopener" className="mh-btn-ghost link-plain" data-testid="activites-whatsapp">
              <IconeMembre name="message_circle" className="text-[#25D366]" />
              Une question ?<span className="sr-only"> (WhatsApp, nouvel onglet)</span>
            </a>
          </div>
        )}
      </div>
      <img src={pommier} alt="" className="mp-hero__pic" width={210} height={262} />
    </section>
  );

  if (!d)
    return (
      <div className="hb-page mx-auto max-w-5xl pb-10">
        {entete}
        <div className="mh-section">
          {refus?.status === 404 ? (
            <p className="m-0 rounded-2xl border border-encre/10 bg-white p-5 text-encre-douce">
              Ton compte n'a pas de fiche membre : l'Espace Membre n'a rien à te montrer.
            </p>
          ) : refus?.status === 403 ? (
            <p className="m-0 rounded-2xl border border-encre/10 bg-white p-5 text-encre-douce" data-testid="activites-reserve">
              Les activités sont réservées aux membres de l'association.{" "}
              <a
                href="/my/designs"
                className={`mt-3 inline-flex min-h-11 items-center rounded-full px-4 text-sm font-bold text-encre-douce no-underline ring-1 ring-inset ring-encre/15 hover:text-encre hover:ring-prune ${focus}`}
              >
                Voir mes designs
              </a>
            </p>
          ) : echecInitial(requete) ? (
            <Echec quoi="tes activités" requete={requete} testId="activites-echec" />
          ) : (
            <p role="status" className="m-0 text-texte-discret">
              Chargement de tes activités…
            </p>
          )}
        </div>
      </div>
    );

  return (
    <div className="hb-page mx-auto max-w-5xl pb-10" data-testid="mes-activites">
      {entete}
      {d.trainer_space ? (
        <p role="status" className="mh-section m-0 text-texte-discret" data-testid="activites-formateur">
          Ouverture de ton Espace formateur…
        </p>
      ) : d.sections.length === 0 ? (
        <div className="mh-section">
          <div className="rounded-2xl border border-dashed border-encre/20 bg-white/50 px-6 py-16 text-center" data-testid="activites-vide">
            <span className="mx-auto mb-4 flex h-14 w-14 items-center justify-center rounded-2xl bg-[#B01A19]/10 text-[#B01A19]">
              <IconeMembre name="graduation_cap" size={28} />
            </span>
            <p className="m-0 font-[family-name:var(--font-display)] text-lg text-encre">Aucune activité pour le moment</p>
            <p className="m-0 mt-1 text-sm text-texte-discret">Tes activités Academy apparaîtront ici.</p>
          </div>
        </div>
      ) : (
        d.sections.map((s) => <Section key={s.key} s={s} />)
      )}
    </div>
  );
}

function Section({ s }: { s: SectionActivites }) {
  const id = `activites-${s.key}`;
  return (
    <section className="mh-section" aria-labelledby={id} data-testid={`activites-section-${s.key}`}>
      <h2 id={id} className="m-0 flex items-center gap-2.5 text-sm font-semibold uppercase tracking-[0.13em]">
        {/* La couleur de la section reste sur sa pastille : le libellé garde un contraste lisible. */}
        <span aria-hidden="true" className="relative flex h-2.5 w-2.5">
          {s.key === "ongoing" && (
            <span className="absolute inline-flex h-full w-full rounded-full opacity-60 motion-safe:animate-ping" style={{ background: s.color }} />
          )}
          <span className="relative inline-flex h-2.5 w-2.5 rounded-full" style={{ background: s.color }} />
        </span>
        <span className="text-encre-douce">{s.label}</span>
        <span className="text-texte-discret">({s.activities.length})</span>
      </h2>
      <ul className="m-0 mt-4 grid list-none gap-4 p-0">
        {s.activities.map((a) => (
          <li key={a.id}>
            <Carte a={a} />
          </li>
        ))}
      </ul>
    </section>
  );
}

function Carte({ a }: { a: CarteActivite }) {
  return (
    <Link
      to={`/member/activities/${a.id}`}
      className={`group block rounded-2xl border border-encre/10 bg-white p-5 no-underline transition hover:-translate-y-0.5 hover:border-prune/25 hover:shadow-lg ${focus}`}
      data-testid="activite-carte"
    >
      <div className="flex items-start justify-between gap-3">
        <div className="min-w-0">
          <h3 className="m-0 font-[family-name:var(--font-display)] text-lg font-medium text-encre [overflow-wrap:anywhere] group-hover:text-[#B01A19]">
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
        <Meta icone="calendar">{a.dates}</Meta>
        {a.sessions && <Meta icone="clock">{a.sessions}</Meta>}
        {a.documents && (
          <Meta icone="file_text" testId="activite-documents">
            {a.documents}
          </Meta>
        )}
        {a.album && (
          <Meta icone="images" testId="activite-album">
            Photos
          </Meta>
        )}
        <span className="ml-auto text-encre transition-transform group-hover:translate-x-0.5">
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
