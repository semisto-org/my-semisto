import { useEffect, useId, useRef, useState } from "react";
import { Link } from "react-router";
import { ApiError } from "../../api/client";
import { useMaSemaine, useParcours, type Parcours } from "../../api/memberMissions";
import { useAlertText, useAnnouncer } from "../../lib/announce";
import { Echec, echecInitial } from "../../ui/Echec";
import { useFocusALArrivee } from "../projet/annonceDArrivee";
import { IconeMembre } from "./iconesMembre";

// « Mon parcours de Hero », d'après l'écran My Semisto
// (app/views/my_semisto/hero_journey/show.html.erb) : le niveau et la frise des
// niveaux, ce qui manque pour le suivant, le compteur des mois où l'on a semé,
// « Ma semaine », les mercis reçus, les badges, les écussons et les missions
// vécues. Page personnelle : rien n'en sort vers l'annuaire.

const carte = "min-w-0 rounded-2xl border border-loam-900/10 bg-white p-5";
const titreSection = "m-0 text-xl font-medium text-[var(--mh-prune-ink)] [font-family:var(--font-display)]";
const lien = "inline-flex min-h-11 items-center gap-1.5 text-sm font-medium text-loam-600 hover:text-brand-700 focus-visible:outline-2 focus-visible:outline-brand-600";

// Les icônes des badges, celles de la v1 (`missions.journey.badge_icons`).
const ICONES: Record<string, IconeMembre> = {
  semeur: "sprout",
  premier_pas: "hand",
  accomplie: "sparkles",
  relais: "arrow_right",
  conteur: "message_circle",
  idees: "leaf",
  pilier: "tree",
};

export function ParcoursHero() {
  const requete = useParcours();
  const titre = useRef<HTMLHeadingElement>(null);
  const d = requete.data;
  const echec = echecInitial(requete);
  useFocusALArrivee(d ? "parcours" : echec ? "echec" : null, titre);
  const refus = requete.error instanceof ApiError ? requete.error : null;

  return (
    <div className="mx-auto flex max-w-4xl flex-col gap-4 pb-10" data-testid="journey">
      <p className="m-0">
        <Link to="/member/missions" className={lien}>
          <span aria-hidden="true">‹</span> Toutes les missions
        </Link>
      </p>
      <header className="flex flex-col gap-1">
        <h1 ref={titre} tabIndex={-1} className="m-0 text-[clamp(2rem,6vw,2.9rem)] font-black leading-tight text-brand-600 focus:outline-none">
          Mon parcours de Hero
        </h1>
        <p className="m-0 text-loam-700">
          Ton niveau grandit avec le temps passé ensemble et les missions vécues, jamais avec le nombre d'heures. Tout est symbolique : c'est pour le plaisir.
        </p>
      </header>
      {d ? (
        <Contenu d={d} />
      ) : echec && refus?.code === "no_member" ? (
        <p className={`${carte} m-0 text-loam-700`}>Ton compte n'a pas de fiche membre : l'Espace Membre n'a rien à te montrer.</p>
      ) : echec && refus?.code === "not_a_member" ? (
        <p className={`${carte} m-0 text-loam-700`} data-testid="journey-reserve">
          Les Food Forest Heroes sont réservés aux membres de l'association.
        </p>
      ) : echec ? (
        <Echec quoi="ton parcours" requete={requete} testId="journey-echec" />
      ) : (
        <p role="status" className="m-0 text-loam-600">
          Chargement de ton parcours…
        </p>
      )}
    </div>
  );
}

function Contenu({ d }: { d: Parcours }) {
  return (
    <>
      <div className="grid gap-4 md:grid-cols-3">
        <section className={`${carte} md:col-span-2`} aria-labelledby="parcours-niveau" data-testid="journey-level">
          <h2 id="parcours-niveau" className="m-0 text-xs font-semibold uppercase tracking-wide text-loam-600">
            Mon niveau
          </h2>
          <p className="m-0 mt-1 text-3xl text-[var(--mh-prune-ink)] [font-family:var(--font-display)]" data-testid="journey-level-name">
            {d.niveau.nom}
          </p>
          <p className="m-0 mt-1 text-sm text-loam-700">{d.niveau.texte}</p>
          <ol className="m-0 mt-5 flex list-none items-start gap-1.5 p-0" aria-label="Les niveaux" data-testid="journey-levels">
            {d.niveaux.map((n) => (
              <li key={n.cle} className="min-w-0 flex-1" aria-current={n.cle === d.niveau.cle ? "step" : undefined}>
                <div aria-hidden="true" className={`h-2 rounded-full ${n.atteint ? "bg-brand-600" : "bg-loam-100"}`} />
                <p className={`m-0 mt-1 text-xs leading-tight [overflow-wrap:anywhere] ${n.atteint ? "font-semibold text-brand-700" : "text-loam-600"}`}>
                  {n.nom}
                  {n.atteint && <span className="sr-only"> (atteint)</span>}
                </p>
              </li>
            ))}
          </ol>
          {d.prochain && (
            <p className="m-0 mt-4 text-sm text-loam-700" data-testid="journey-next">
              {d.prochain}
            </p>
          )}
        </section>

        <section className={`${carte} flex flex-col justify-center text-center`} data-testid="journey-counter">
          <p className="m-0 text-5xl text-[var(--mh-prune-ink)] [font-family:var(--font-display)]">
            {d.compteur.nombre}
            <span className="sr-only"> {d.compteur.libelle}</span>
          </p>
          <p className="m-0 mt-1 text-sm text-loam-700" aria-hidden="true">
            {d.compteur.libelle}
          </p>
          <p className="m-0 mt-2 text-xs text-loam-600">{d.compteur.aide}</p>
        </section>
      </div>

      <MaSemaine semaine={d.semaine} />

      {d.mercis.lignes.length > 0 && (
        <section className="mt-4" aria-labelledby="parcours-mercis" data-testid="journey-thanks">
          <h2 id="parcours-mercis" className={titreSection}>
            Les mercis reçus <span className="text-loam-600">· {d.mercis.total}</span>
          </h2>
          <ul className="m-0 mt-3 flex list-none flex-col gap-2 p-0">
            {d.mercis.lignes.map((m, i) => (
              <li key={i} className={`${carte} px-4 py-3 text-sm text-loam-700`}>
                {m.texte}
                {m.note && <span className="block italic text-loam-600">« {m.note} »</span>}
              </li>
            ))}
          </ul>
        </section>
      )}

      <section className="mt-4" aria-labelledby="parcours-badges" data-testid="journey-badges">
        <h2 id="parcours-badges" className={titreSection}>
          Mes badges{" "}
          <span className="text-loam-600">
            · {d.badges.gagnes} / {d.badges.total}
          </span>
        </h2>
        <ul className="m-0 mt-3 grid list-none gap-3 p-0 sm:grid-cols-2 lg:grid-cols-3">
          {d.badges.liste.map((b) => (
            <li key={b.cle} className={`${carte} flex items-start gap-3 p-4`} data-testid="journey-badge" data-earned={b.gagne}>
              <span
                aria-hidden="true"
                className={`flex h-11 w-11 flex-none items-center justify-center rounded-full ${b.gagne ? "bg-brand-600 text-white" : "border border-dashed border-loam-300 text-loam-500"}`}
              >
                <IconeMembre name={ICONES[b.cle] ?? "sprout"} size={20} />
              </span>
              <div className="min-w-0">
                <p className={`m-0 text-sm font-semibold ${b.gagne ? "text-loam-800" : "text-loam-600"}`}>
                  {b.nom}
                  {!b.gagne && <span className="sr-only"> (pas encore gagné)</span>}
                </p>
                <p className="m-0 text-xs text-loam-600">{b.comment}</p>
                {b.le && <p className="m-0 mt-1 text-xs font-medium text-brand-700">{b.le}</p>}
              </div>
            </li>
          ))}
        </ul>
      </section>

      <section className="mt-4" aria-labelledby="parcours-ecussons" data-testid="journey-crests">
        <h2 id="parcours-ecussons" className={titreSection}>
          Mes écussons <span className="text-loam-600">· {d.ecussons.length}</span>
        </h2>
        {d.ecussons.length === 0 ? (
          <p className="m-0 mt-2 text-sm text-loam-600">Chaque mission vécue t'apporte son écusson, dès qu'il est créé.</p>
        ) : (
          <ul className="m-0 mt-3 flex list-none flex-wrap gap-4 p-0">
            {d.ecussons.map((e) => (
              <li key={e.mission_id} className="w-28 text-center" data-testid="journey-crest">
                <Link to={`/member/missions/${e.mission_id}`} className="block focus-visible:outline-2 focus-visible:outline-brand-600">
                  <img src={e.image} alt={e.alt} loading="lazy" width={96} height={96} className="mx-auto h-24 w-24 rounded-full object-cover shadow" />
                  <span className="mt-1 block text-xs text-loam-700 [overflow-wrap:anywhere]">{e.titre}</span>
                </Link>
              </li>
            ))}
          </ul>
        )}
      </section>

      <section className="mt-4" aria-labelledby="parcours-missions" data-testid="journey-missions">
        <h2 id="parcours-missions" className={titreSection}>
          Mes missions
        </h2>
        {d.missions.length === 0 ? (
          <p className="m-0 mt-2 text-sm text-loam-600">
            Pas encore de mission.{" "}
            <Link to="/member/missions" className="inline-flex min-h-11 items-center font-semibold text-brand-700 underline">
              Voir les missions à pourvoir
            </Link>
          </p>
        ) : (
          <ul className="m-0 mt-3 flex list-none flex-col gap-2 p-0">
            {d.missions.map((m) => (
              <li key={m.id} className={`${carte} flex flex-wrap items-center gap-x-3 gap-y-0.5 px-4 py-3`}>
                <Link
                  to={`/member/missions/${m.id}`}
                  className="inline-flex min-h-11 min-w-[12rem] flex-1 items-center font-semibold text-loam-800 [overflow-wrap:anywhere] hover:text-brand-700 focus-visible:outline-2 focus-visible:outline-brand-600"
                >
                  {m.titre}
                </Link>
                <span className="text-xs text-loam-600">{m.periode}</span>
              </li>
            ))}
          </ul>
        )}
      </section>

      <p className="m-0 mt-4 text-xs text-loam-600">{d.prive}</p>
    </>
  );
}

// « Ma semaine » : une intention privée et l'e-mail du lundi (v1 `missions/week`).
function MaSemaine({ semaine }: { semaine: Parcours["semaine"] }) {
  const id = useId();
  const enregistrer = useMaSemaine();
  const [intention, setIntention] = useState(semaine.intention ?? "");
  const [email, setEmail] = useState(semaine.email_du_lundi);
  const [annonce, annoncer] = useAnnouncer();
  const [alerte, setAlerte, cleAlerte] = useAlertText();
  const champ = useRef<HTMLTextAreaElement>(null);
  // Un refus : le champ est marqué, l'alerte le décrit, et il prend le focus une
  // fois l'alerte rendue (un effet, jamais une frame qui passerait avant le rendu).
  useEffect(() => {
    if (alerte) champ.current?.focus();
  }, [alerte, cleAlerte]);

  return (
    <section id="semaine" className={carte} aria-labelledby={`${id}-titre`} data-testid="journey-week">
      <h2 id={`${id}-titre`} className={titreSection}>
        Ma semaine
      </h2>
      <p id={`${id}-aide`} className="m-0 mt-1 text-sm text-loam-600">
        Une intention pour la semaine, rien que pour toi : ce que tu veux faire avancer. Personne d'autre ne la lit.
      </p>
      <form
        className="mt-3 flex flex-col gap-3"
        onSubmit={(e) => {
          e.preventDefault();
          if (enregistrer.isPending) return;
          setAlerte(null);
          enregistrer.mutate(
            { week_intention: intention, heroes_weekly_email: email },
            {
              onSuccess: (r) => annoncer(r.notice),
              onError: (err) => {
                const message = err instanceof ApiError ? (err.details as { error?: { message?: string } }).error?.message : undefined;
                setAlerte(message ?? "L'enregistrement n'a pas abouti. Réessaie.");
              },
            },
          );
        }}
      >
        {alerte && (
          <p key={cleAlerte} id={`${id}-alerte`} role="alert" className="m-0 rounded-xl bg-danger-50 px-4 py-3 text-sm font-semibold text-danger-700">
            {alerte}
          </p>
        )}
        <label htmlFor={`${id}-intention`} className="sr-only">
          Mon intention pour la semaine
        </label>
        <textarea
          ref={champ}
          id={`${id}-intention`}
          rows={2}
          maxLength={500}
          value={intention}
          aria-invalid={alerte ? true : undefined}
          aria-describedby={alerte ? `${id}-aide ${id}-alerte` : `${id}-aide`}
          placeholder="Ex. Trier les graines de courges et écrire les étiquettes."
          onChange={(e) => setIntention(e.target.value)}
          className="block w-full rounded-xl border border-loam-200 bg-white px-3 py-2 text-loam-900 focus-visible:outline-2 focus-visible:outline-brand-600"
          data-testid="journey-week-intention"
        />
        <div className="flex flex-wrap items-center gap-3">
          <label className="inline-flex min-h-11 items-center gap-2 text-sm text-loam-700">
            <input type="checkbox" checked={email} onChange={(e) => setEmail(e.target.checked)} className="h-5 w-5" data-testid="journey-weekly-email" />
            Recevoir l'e-mail du lundi (le fil de la semaine)
          </label>
          <button
            type="submit"
            aria-disabled={enregistrer.isPending || undefined}
            className="ml-auto inline-flex min-h-11 items-center rounded-full bg-brand-600 px-4 text-sm font-semibold text-white hover:bg-brand-700 focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-brand-600 aria-disabled:opacity-60"
            data-testid="journey-week-submit"
          >
            {enregistrer.isPending ? "Enregistrement…" : "Enregistrer"}
          </button>
        </div>
        <p role="status" className="m-0 text-sm font-semibold text-success-700" data-testid="journey-week-saved">
          {annonce}
        </p>
      </form>
    </section>
  );
}
