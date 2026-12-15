import { useEffect, useRef, useState } from "react";
import { Link, useSearchParams } from "react-router";
import { ApiError } from "../../api/client";
import { useHeroDuMois, useVoterHero, type CandidatHero, type HeroDuMois as Donnees } from "../../api/heroEtAccueil";
import { useAlertText, useAnnouncer } from "../../lib/announce";
import { echecInitial } from "../../ui/Echec";
import { Breadcrumb } from "../../ui/Navigation";
import { Introuvable } from "../Introuvable";
import { useFocusALArrivee } from "../projet/annonceDArrivee";
import { Visage } from "./MissionMembre";
import { Echec, NBSP, carte, focus, messageDe, piluleClaire, refusMembre, serif } from "./Missions";
import "../../styles/espace-membre.css";

// Le Hero du mois (v2), d'après la v1 /my/missions/hero-du-mois
// (`my_semisto/heroes_together/hero_month`) : du 1er au 7, chaque membre vote
// pour une personne qui a semé le mois écoulé (une voix, changeable, pas pour
// soi) ; dès le 8, le résultat. Le hub se choisit dans l'adresse (`?hub_id=`).
// Personne ne voit pour qui un autre a voté : seule ma voix est dite.

export function HeroDuMois() {
  const [params] = useSearchParams();
  const hubId = params.get("hub_id") ?? "";
  const requete = useHeroDuMois(hubId);
  const h1 = useRef<HTMLHeadingElement>(null);
  useFocusALArrivee(requete.data ? "hero-du-mois" : echecInitial(requete) ? "hero-du-mois-echec" : null, h1);
  const code = requete.error instanceof ApiError ? requete.error.code : null;
  if (requete.error instanceof ApiError && requete.error.status === 404 && !requete.data) return <Introuvable />;
  const d = requete.data;

  return (
    <div className="mx-auto flex min-w-0 max-w-3xl flex-col gap-5 pb-10" data-testid="hero-du-mois">
      <Breadcrumb
        items={[
          { libelle: "Accueil", to: "/" },
          { libelle: "Missions", to: "/member/missions" },
          { libelle: d?.title ?? "Le Hero du mois" },
        ]}
      />
      <header className="flex flex-col gap-1">
        <h1 ref={h1} tabIndex={-1} className={`m-0 text-[clamp(1.9rem,5vw,2.5rem)] leading-tight focus:outline-none ${serif}`}>
          {d?.title ?? "Le Hero du mois"}
        </h1>
        {d && <p className="m-0 text-encre-douce">{d.intro}</p>}
      </header>
      {d ? (
        <>
          {d.hubs.length > 1 && (
            <nav aria-label="Choisir le hub" className="flex flex-wrap gap-2">
              {d.hubs.map((h) => (
                <Link
                  key={h.id}
                  to={`/member/missions/hero-month?hub_id=${h.id}`}
                  aria-current={h.id === d.hub.id ? "page" : undefined}
                  className={`inline-flex min-h-11 items-center rounded-full border px-4 text-sm ${focus} ${h.id === d.hub.id ? "border-encre bg-encre text-white" : "border-encre/10 text-encre-douce hover:border-prune"}`}
                >
                  {h.name}
                </Link>
              ))}
            </nav>
          )}
          {d.open ? <Vote d={d} hubId={hubId} /> : <Resultat d={d} />}
        </>
      ) : echecInitial(requete) ? (
        (refusMembre(code) ?? <Echec quoi="le Hero du mois" relire={() => requete.refetch()} enCours={requete.isFetching} essai={requete.errorUpdateCount} />)
      ) : (
        <p role="status" className="m-0 text-texte-discret">
          Chargement…
        </p>
      )}
    </div>
  );
}

function Vote({ d, hubId }: { d: Donnees; hubId: string }) {
  const voter = useVoterHero(d.hub.id, hubId);
  const [message, annoncer] = useAnnouncer();
  const [alerte, setAlerte, cleAlerte] = useAlertText();
  const [enCours, setEnCours] = useState<number | null>(null);
  const voix = useRef<HTMLSpanElement>(null);
  const boutons = useRef<Map<number, HTMLButtonElement>>(new Map());
  // Après un vote réussi, le bouton devient « Ta voix » : le focus le suit.
  // La voix relue peut arriver après le rendu du succès : le focus attend l'élément.
  // Elle retient la ligne votée : changer sa voix déplace le focus sur la nouvelle.
  const attente = useRef<number | null>(null);
  const [aSuivre, setASuivre] = useState(0);
  const idVote = d.candidates.find((c) => c.voted)?.id ?? null;
  useEffect(() => {
    if (attente.current !== null && idVote === attente.current && voix.current) {
      voix.current.focus();
      attente.current = null;
    }
  }, [aSuivre, idVote]);

  const choisir = (c: CandidatHero) => {
    if (voter.isPending) return;
    setAlerte(null);
    setEnCours(c.id);
    voter.mutate(c.id, {
      onSuccess: (r) => {
        setEnCours(null);
        annoncer(r.notice);
        attente.current = c.id;
        setASuivre((n) => n + 1);
      },
      onError: (e) => {
        setEnCours(null);
        setAlerte(messageDe(e, "Ta voix n'a pas pu être enregistrée. Réessaie."));
        boutons.current.get(c.id)?.focus();
      },
    });
  };

  if (d.no_candidates) {
    return (
      <p className={`${carte} m-0 p-5 text-sm text-texte-discret`} data-testid="hero-month-no-candidates">
        {d.no_candidates}
      </p>
    );
  }
  return (
    <>
      {alerte && (
        <p key={cleAlerte} role="alert" className="m-0 text-sm font-semibold text-alerte" data-testid="hero-month-alerte">
          {alerte}
        </p>
      )}
      <p role="status" className={message ? "m-0 rounded-xl bg-tuile-lavande px-4 py-3 text-sm text-encre" : "sr-only"} data-testid="hero-month-message">
        {message}
      </p>
      <ul className="m-0 grid list-none gap-3 p-0 sm:grid-cols-2" aria-label="Les candidat·es" data-testid="hero-month-candidates">
        {d.candidates.map((c) => (
          <li key={c.id} className={`${carte} flex items-center gap-3 p-4`} data-testid="hero-month-candidate">
            <Visage p={c} size={44} />
            <p className="m-0 min-w-0 flex-1 break-words font-semibold text-encre">{c.name}</p>
            {c.you ? (
              <span className="text-xs text-texte-discret">C'est toi{NBSP}!</span>
            ) : c.voted ? (
              <span ref={voix} tabIndex={-1} className="rounded-full bg-encre px-3 py-1 text-xs font-semibold text-white focus:outline-none focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune" data-testid="hero-month-my-vote">
                Ta voix
              </span>
            ) : d.can_vote ? (
              <button
                type="button"
                ref={(el) => {
                  if (el) boutons.current.set(c.id, el);
                  else boutons.current.delete(c.id);
                }}
                aria-label={`Voter pour ${c.name}`}
                aria-disabled={voter.isPending || undefined}
                onClick={() => choisir(c)}
                className={`${piluleClaire} aria-disabled:opacity-60`}
                data-testid="hero-month-vote"
              >
                {enCours === c.id ? "Enregistrement…" : "Voter"}
              </button>
            ) : null}
          </li>
        ))}
      </ul>
      <p className="m-0 text-xs text-texte-discret">{d.rules}</p>
      {!d.can_vote && (
        <p className="m-0 text-sm text-encre-douce" data-testid="hero-month-lecture-seule">
          Tu consultes ce compte sans voter à sa place.
        </p>
      )}
    </>
  );
}

function Resultat({ d }: { d: Donnees }) {
  return (
    <section className={`${carte} p-6 text-center`} aria-label="Le résultat" data-testid="hero-month-result">
      {d.winners.length > 0 ? (
        <>
          <p className={`m-0 text-3xl ${serif}`} data-testid="hero-month-winner">
            {d.winners.join(", ")}
          </p>
          <p className="m-0 mt-2 text-sm text-encre-douce">{d.winner_hint}</p>
        </>
      ) : (
        <p className="m-0 text-sm text-texte-discret">{d.no_winner}</p>
      )}
      <p className="m-0 mt-3 text-xs text-texte-discret">{d.next_vote}</p>
    </section>
  );
}
