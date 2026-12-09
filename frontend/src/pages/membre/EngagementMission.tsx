import { useRef, useState } from "react";
import { Link, useParams } from "react-router";
import { ApiError } from "../../api/client";
import { useAccepterEngagement, useEngagement } from "../../api/missionCoordination";
import { refusCarnet } from "../../api/notebooks";
import { useAlertText } from "../../lib/announce";
import { echecInitial } from "../../ui/Echec";
import { Introuvable } from "../Introuvable";
import { useFocusALArrivee } from "../projet/annonceDArrivee";
import { carte, pilulePleine } from "./carnetsCommun";
import { Echec, refusMembre } from "./Missions";

// Mon engagement (v1 /my/missions/:id/engagement) : la note d'organisation
// (loi du 3 juillet 2005 sur les droits des volontaires), puis la case à cocher
// qui fait de moi un Hero. Lisible en prise d'identité ; accepter, non.

export function EngagementMission() {
  const { id = "" } = useParams();
  const requete = useEngagement(id);
  const h1 = useRef<HTMLHeadingElement>(null);
  useFocusALArrivee(requete.data ? `engagement-${id}` : echecInitial(requete) ? `engagement-${id}-echec` : null, h1);
  const code = requete.error instanceof ApiError ? requete.error.code : null;
  if (requete.error instanceof ApiError && requete.error.status === 404 && code !== "no_member" && !requete.data) return <Introuvable />;
  const e = requete.data;

  return (
    <div className="mx-auto flex min-w-0 max-w-2xl flex-col gap-4 pb-10" data-testid="mission-engagement">
      <Link to={`/member/missions/${id}`} className="inline-flex min-h-11 items-center gap-1.5 text-sm font-medium text-loam-600 hover:text-brand-700 focus-visible:outline-2 focus-visible:outline-brand-600">
        <span aria-hidden="true">‹</span> {e ? e.mission.title : "Retour à la mission"}
      </Link>
      <header className="flex flex-col gap-1">
        <h1 ref={h1} tabIndex={-1} className="m-0 text-[clamp(1.9rem,5vw,2.5rem)] font-black leading-tight text-brand-600 focus:outline-none">
          {e?.title ?? "Mon engagement"}
        </h1>
        {e && <p className="m-0 text-loam-700">{e.intro}</p>}
      </header>
      {e ? (
        <>
          <article className={`${carte} flex flex-col gap-4 text-sm leading-relaxed text-loam-700`} data-testid="mission-note">
            <h2 className="m-0 text-xl font-bold text-brand-800">{e.note_title}</h2>
            {e.note.map((n) => (
              <div key={n.title}>
                <p className="m-0 font-semibold text-loam-900">{n.title}</p>
                <p className="m-0 mt-0.5">{n.text}</p>
              </div>
            ))}
          </article>
          {e.state === "pending" ? <Accepter id={id} tick={e.tick} /> : <p className="m-0 rounded-xl bg-brand-50 px-4 py-3 text-sm text-brand-800" data-testid="mission-engagement-done">{e.accepted}</p>}
        </>
      ) : echecInitial(requete) ? (
        (refusMembre(code) ?? <Echec quoi="la note d'engagement" relire={() => requete.refetch()} enCours={requete.isFetching} essai={requete.errorUpdateCount} />)
      ) : (
        <p role="status" className="m-0 text-loam-600">
          Chargement…
        </p>
      )}
    </div>
  );
}

function Accepter({ id, tick }: { id: string; tick: string }) {
  const accepter = useAccepterEngagement(id);
  const [coche, setCoche] = useState(false);
  const [alerte, setAlerte, cleAlerte] = useAlertText();
  const case_ = useRef<HTMLInputElement>(null);
  const bouton = useRef<HTMLButtonElement>(null);
  const [fait, setFait] = useState<string | null>(null);

  const envoyer = async () => {
    if (accepter.isPending) return;
    if (!coche) {
      setAlerte("Coche la case pour accepter ton engagement.");
      case_.current?.focus();
      return;
    }
    setAlerte(null);
    try {
      const r = await accepter.mutateAsync();
      setFait(r.notice);
    } catch (err) {
      setAlerte(refusCarnet(err, "Ton engagement n'a pas pu être enregistré. Réessaie.").message);
      bouton.current?.focus();
    }
  };

  if (fait) {
    return (
      <div className="flex flex-col gap-3">
        <p role="status" className="m-0 rounded-xl bg-brand-50 px-4 py-3 text-sm text-brand-800" data-testid="mission-engagement-done">
          {fait}
        </p>
        <Link to={`/member/missions/${id}`} className={`${pilulePleine} self-start`} autoFocus>
          Voir ma mission
        </Link>
      </div>
    );
  }
  return (
    <form
      noValidate
      className={`${carte} flex flex-col gap-4`}
      data-testid="mission-engagement-form"
      onSubmit={(ev) => {
        ev.preventDefault();
        void envoyer();
      }}
    >
      {alerte && (
        <p key={cleAlerte} role="alert" className="m-0 text-sm font-semibold text-danger-700">
          {alerte}
        </p>
      )}
      <label className="inline-flex min-h-11 items-start gap-2 text-sm text-loam-800">
        <input ref={case_} type="checkbox" className="mt-0.5 size-5" checked={coche} onChange={(ev) => setCoche(ev.target.checked)} aria-invalid={alerte && !coche ? true : undefined} data-testid="mission-engagement-box" />
        <span>{tick}</span>
      </label>
      <div>
        <button ref={bouton} type="submit" className={pilulePleine} aria-disabled={accepter.isPending || undefined} data-testid="mission-engagement-submit">
          {accepter.isPending ? "Enregistrement…" : "J'accepte et je deviens Hero"}
        </button>
      </div>
    </form>
  );
}
