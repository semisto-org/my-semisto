import { useEffect, useRef, useState } from "react";
import { Link, useSearchParams } from "react-router";
import { ApiError } from "../../api/client";
import { useHeroOfTheMonth, useVoteHero, type HeroCandidate, type HeroOfTheMonth as Data } from "../../api/heroAndWelcome";
import { useAlertText, useAnnouncer } from "../../lib/announce";
import { initialFailure } from "../../ui/Failure";
import { Breadcrumb } from "../../ui/Navigation";
import { NotFound } from "../NotFound";
import { useFocusToArrival } from "../project/arrivalAnnouncement";
import { Face } from "./MemberMission";
import { Failure, NBSP, card as cardClass, focus, messageOf, lightPill as lightPillClass, memberRefusal, serif } from "./Missions";
import "../../styles/memberSpace.css";

// Le Hero du mois (v2), d'après la v1 /my/missions/hero-du-mois
// (`my_semisto/heroes_together/hero_month`) : du 1er au 7, chaque membre vote
// pour une personne qui a semé le mois écoulé (une voix, changeable, pas pour
// soi) ; dès le 8, le résultat. Le hub se choisit dans l'adresse (`?hub_id=`).
// Personne ne voit pour qui un autre a voté : seule ma voix est dite.

export function HeroOfTheMonth() {
  const [params] = useSearchParams();
  const hubId = params.get("hub_id") ?? "";
  const query = useHeroOfTheMonth(hubId);
  const h1 = useRef<HTMLHeadingElement>(null);
  useFocusToArrival(query.data ? "hero-du-mois" : initialFailure(query) ? "hero-du-mois-echec" : null, h1);
  const code = query.error instanceof ApiError ? query.error.code : null;
  if (query.error instanceof ApiError && query.error.status === 404 && !query.data) return <NotFound />;
  const d = query.data;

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
          {d.open ? <Vote d={d} hubId={hubId} /> : <Result d={d} />}
        </>
      ) : initialFailure(query) ? (
        (memberRefusal(code) ?? <Failure quoi="le Hero du mois" reread={() => query.refetch()} inProgress={query.isFetching} attempt={query.errorUpdateCount} />)
      ) : (
        <p role="status" className="m-0 text-texte-discret">
          Chargement…
        </p>
      )}
    </div>
  );
}

function Vote({ d, hubId }: { d: Data; hubId: string }) {
  const vote = useVoteHero(d.hub.id, hubId);
  const [message, announce] = useAnnouncer();
  const [alert, setAlert, alertKey] = useAlertText();
  const [inProgress, setInProgress] = useState<number | null>(null);
  const voice = useRef<HTMLSpanElement>(null);
  const buttons = useRef<Map<number, HTMLButtonElement>>(new Map());
  // Après un vote réussi, le bouton devient « Ta voix » : le focus le suit.
  // La voix relue peut arriver après le rendu du succès : le focus attend l'élément.
  // Elle retient la ligne votée : changer sa voix déplace le focus sur la nouvelle.
  const waiting = useRef<number | null>(null);
  const [toFollow, setToFollow] = useState(0);
  const idVote = d.candidates.find((c) => c.voted)?.id ?? null;
  useEffect(() => {
    if (waiting.current !== null && idVote === waiting.current && voice.current) {
      voice.current.focus();
      waiting.current = null;
    }
  }, [toFollow, idVote]);

  const choose = (c: HeroCandidate) => {
    if (vote.isPending) return;
    setAlert(null);
    setInProgress(c.id);
    vote.mutate(c.id, {
      onSuccess: (r) => {
        setInProgress(null);
        announce(r.notice);
        waiting.current = c.id;
        setToFollow((n) => n + 1);
      },
      onError: (e) => {
        setInProgress(null);
        setAlert(messageOf(e, "Ta voix n'a pas pu être enregistrée. Réessaie."));
        buttons.current.get(c.id)?.focus();
      },
    });
  };

  if (d.no_candidates) {
    return (
      <p className={`${cardClass} m-0 p-5 text-sm text-texte-discret`} data-testid="hero-month-no-candidates">
        {d.no_candidates}
      </p>
    );
  }
  return (
    <>
      {alert && (
        <p key={alertKey} role="alert" className="m-0 text-sm font-semibold text-alerte" data-testid="hero-month-alerte">
          {alert}
        </p>
      )}
      <p role="status" className={message ? "m-0 rounded-xl bg-tuile-lavande px-4 py-3 text-sm text-encre" : "sr-only"} data-testid="hero-month-message">
        {message}
      </p>
      <ul className="m-0 grid list-none gap-3 p-0 sm:grid-cols-2" aria-label="Les candidat·es" data-testid="hero-month-candidates">
        {d.candidates.map((c) => (
          <li key={c.id} className={`${cardClass} flex items-center gap-3 p-4`} data-testid="hero-month-candidate">
            <Face p={c} size={44} />
            <p className="m-0 min-w-0 flex-1 break-words font-semibold text-encre">{c.name}</p>
            {c.you ? (
              <span className="text-xs text-texte-discret">C'est toi{NBSP}!</span>
            ) : c.voted ? (
              <span ref={voice} tabIndex={-1} className="rounded-full bg-encre px-3 py-1 text-xs font-semibold text-white focus:outline-none focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune" data-testid="hero-month-my-vote">
                Ta voix
              </span>
            ) : d.can_vote ? (
              <button
                type="button"
                ref={(el) => {
                  if (el) buttons.current.set(c.id, el);
                  else buttons.current.delete(c.id);
                }}
                aria-label={`Voter pour ${c.name}`}
                aria-disabled={vote.isPending || undefined}
                onClick={() => choose(c)}
                className={`${lightPillClass} aria-disabled:opacity-60`}
                data-testid="hero-month-vote"
              >
                {inProgress === c.id ? "Enregistrement…" : "Voter"}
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

function Result({ d }: { d: Data }) {
  return (
    <section className={`${cardClass} p-6 text-center`} aria-label="Le résultat" data-testid="hero-month-result">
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
