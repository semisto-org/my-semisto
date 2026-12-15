import { useRef } from "react";
import { Link } from "react-router";
import { ApiError } from "../../api/client";
import { useEspaceExperience, type CarteExperience, type EspaceExperience } from "../../api/memberExperience";
import { Echec, echecInitial } from "../../ui/Echec";
import { Breadcrumb } from "../../ui/Navigation";
import { useFocusALArrivee } from "../projet/annonceDArrivee";
import { IconeMembre } from "./iconesMembre";
import "../../styles/herbier.css";

// Semisto Experience v2, d'après l'écran My Semisto (my_semisto/experience/index) :
// mes activités retenues (à venir, passées), mes propositions en cours
// d'examen, et le lien pour proposer une activité sur une autre date.

const focus = "focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune";
const carte = "rounded-2xl border border-encre/10 bg-white";

export function Experience() {
  const requete = useEspaceExperience();
  const titre = useRef<HTMLHeadingElement>(null);
  const d = requete.data;
  const refus = requete.error instanceof ApiError ? requete.error : null;
  useFocusALArrivee(d ? "experience" : refus ? `refus-${refus.status}` : requete.isError ? "erreur" : null, titre);

  return (
    <div className="hb-page mx-auto flex max-w-5xl flex-col gap-8 pb-10" data-testid="experience">
      <Breadcrumb items={[{ libelle: "Accueil", to: "/" }, { libelle: "Semisto Experience" }]} />
      <header className="flex items-start gap-3">
        <span aria-hidden="true" className="flex h-12 w-12 flex-none items-center justify-center rounded-xl bg-[#B01A19]/10 text-[#B01A19]">
          <IconeMembre name="sprout" size={24} />
        </span>
        <div className="min-w-0">
          <h1 ref={titre} tabIndex={-1} className="m-0 font-[family-name:var(--font-display)] text-3xl font-medium text-encre focus:outline-none">
            Semisto Experience
          </h1>
          {d && <p className="m-0 mt-1 max-w-xl text-sm text-texte-discret">{d.subtitle}</p>}
        </div>
      </header>
      {d ? (
        <Contenu d={d} />
      ) : refus?.status === 404 && refus.code === "not_a_trainer" ? (
        <p className={`m-0 p-5 text-encre-douce ${carte}`} data-testid="experience-aucune">
          Tu n'es pas formateur·rice Semisto Experience : cet espace s'ouvre quand la coordination t'invite.{" "}
          <Link to="/member/activities" className={`inline-flex min-h-11 items-center font-semibold text-prune underline ${focus}`}>
            Mes activités
          </Link>
        </p>
      ) : refus?.status === 404 ? (
        <p className={`m-0 p-5 text-encre-douce ${carte}`}>Ton compte n'a pas de fiche membre : l'Espace Membre n'a rien à te montrer.</p>
      ) : refus?.status === 403 ? (
        <p className={`m-0 p-5 text-encre-douce ${carte}`} data-testid="experience-reserve">
          Semisto Experience est réservé aux membres de l'association.
        </p>
      ) : echecInitial(requete) ? (
        <Echec quoi="ton espace Semisto Experience" requete={requete} testId="experience-echec" />
      ) : (
        <p role="status" className="m-0 text-texte-discret">
          Chargement de ton espace Semisto Experience…
        </p>
      )}
    </div>
  );
}

function Contenu({ d }: { d: EspaceExperience }) {
  return (
    <>
      {d.sections.map((s) => (
        <section key={s.key} aria-labelledby={`experience-${s.key}`} data-testid={`experience-${s.key}`}>
          <h2
            id={`experience-${s.key}`}
            className={`m-0 text-sm font-semibold uppercase tracking-[0.13em] ${s.key === "upcoming" ? "text-[#2D6A4F]" : "text-prune"}`}
          >
            {s.label}
          </h2>
          <ul className="m-0 mt-4 grid list-none gap-4 p-0">
            {s.sessions.map((c) => (
              <li key={c.id}>
                <Carte c={c} />
              </li>
            ))}
          </ul>
        </section>
      ))}

      {d.pending.length > 0 && (
        <section aria-labelledby="experience-pending" data-testid="experience-pending">
          <h2 id="experience-pending" className="m-0 text-sm font-semibold uppercase tracking-[0.13em] text-[#8A5200]">
            {d.pending_label}
          </h2>
          <ul className={`m-0 mt-4 list-none p-0 ${carte}`}>
            {d.pending.map((p) => (
              <li key={p.id} className="flex flex-wrap items-center justify-between gap-2 border-b border-encre/7 px-5 py-3.5 text-sm last:border-0">
                <span className="font-medium text-encre [overflow-wrap:anywhere]">{p.title}</span>
                <span className="text-texte-discret">
                  {p.date} · {p.status}
                </span>
              </li>
            ))}
          </ul>
        </section>
      )}

      {d.empty && (
        <p
          className="m-0 rounded-2xl border border-dashed border-encre/20 bg-white/50 px-6 py-10 text-center text-sm text-texte-discret"
          data-testid="experience-vide"
        >
          {d.empty}
        </p>
      )}

      <ul className="m-0 flex list-none flex-col p-0" data-testid="experience-proposer">
        {d.propose.map((p) => (
          <li key={p.href}>
            <a href={p.href} className={`inline-flex min-h-11 items-center gap-2 text-sm font-semibold text-[#B01A19] underline ${focus}`}>
              {p.label}
            </a>
          </li>
        ))}
      </ul>
    </>
  );
}

function Carte({ c }: { c: CarteExperience }) {
  return (
    <Link
      to={c.href.replace(/^\/app/, "")}
      className={`group block p-5 no-underline transition hover:-translate-y-0.5 hover:border-prune/25 hover:shadow-lg ${carte} ${focus}`}
      data-testid="experience-carte"
    >
      <h3 className="m-0 font-[family-name:var(--font-display)] text-lg font-medium text-encre [overflow-wrap:anywhere] group-hover:text-[#B01A19]">
        {c.name}
        {c.cancelled && (
          <span className="ml-2 inline-block rounded-full bg-tuile-lavande px-2 py-0.5 align-middle font-sans text-xs font-semibold text-[#B01A19]">
            {c.cancelled}
          </span>
        )}
      </h3>
      <div className="mt-3 flex flex-wrap items-center gap-x-4 gap-y-1.5 text-sm text-texte-discret">
        <span className="inline-flex items-center gap-1.5">
          <IconeMembre name="calendar" size={15} className="text-texte-discret" />
          {c.date}
        </span>
        {c.place && (
          <span className="inline-flex items-center gap-1.5">
            <IconeMembre name="map_pin" size={15} className="text-texte-discret" />
            {c.place}
          </span>
        )}
        {c.registered && (
          <span className="inline-flex items-center gap-1.5" data-testid="experience-inscrits">
            <IconeMembre name="users" size={15} className="text-texte-discret" />
            {c.registered}
          </span>
        )}
      </div>
    </Link>
  );
}
