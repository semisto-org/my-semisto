import { useEffect, useRef, useState } from "react";
import { Link, useParams } from "react-router";
import { ApiError } from "../../api/client";
import { useAcceptCommitment, useCommitment } from "../../api/missionCoordination";
import { notebookRefusal } from "../../api/notebooks";
import { useAlertText } from "../../lib/announce";
import { initialFailure } from "../../ui/Failure";
import { NotFound } from "../NotFound";
import { useFocusToArrival } from "../project/arrivalAnnouncement";
import { card as cardClass, fullPill as fullPillClass } from "./notebooksShared";
import { Failure, memberRefusal } from "./Missions";

// Mon engagement (v1 /my/missions/:id/engagement) : la note d'organisation
// (loi du 3 juillet 2005 sur les droits des volontaires), puis la case à cocher
// qui fait de moi un Hero. Lisible en prise d'identité ; accepter, non.

export function MissionCommitment() {
  const { id = "" } = useParams();
  const query = useCommitment(id);
  // Le « fait » vit ici : la relecture de l'engagement le passe à « active » et
  // démonterait le bloc (et son focus) si l'état restait dans `Accept`.
  const [done, setDone] = useState<string | null>(null);
  const h1 = useRef<HTMLHeadingElement>(null);
  useFocusToArrival(query.data ? `engagement-${id}` : initialFailure(query) ? `engagement-${id}-echec` : null, h1);
  const code = query.error instanceof ApiError ? query.error.code : null;
  if (query.error instanceof ApiError && query.error.status === 404 && code !== "no_member" && !query.data) return <NotFound />;
  const e = query.data;

  return (
    <div className="mx-auto flex min-w-0 max-w-2xl flex-col gap-4 pb-10" data-testid="mission-engagement">
      <Link to={`/member/missions/${id}`} className="inline-flex min-h-11 items-center gap-1.5 text-sm font-medium text-texte-discret hover:text-encre focus-visible:outline-2 focus-visible:outline-prune">
        <span aria-hidden="true">‹</span> {e ? e.mission.title : "Retour à la mission"}
      </Link>
      <header className="flex flex-col gap-1">
        <h1 ref={h1} tabIndex={-1} className="m-0 text-[clamp(1.9rem,5vw,2.5rem)] font-black leading-tight text-encre focus:outline-none">
          {e?.title ?? "Mon engagement"}
        </h1>
        {e && <p className="m-0 text-encre-douce">{e.intro}</p>}
      </header>
      {e ? (
        <>
          <article className={`${cardClass} flex flex-col gap-4 text-sm leading-relaxed text-encre-douce`} data-testid="mission-note">
            <h2 className="m-0 text-xl font-bold text-encre">{e.note_title}</h2>
            {e.note.map((n) => (
              <div key={n.title}>
                <p className="m-0 font-semibold text-encre">{n.title}</p>
                <p className="m-0 mt-0.5">{n.text}</p>
              </div>
            ))}
          </article>
          {done || e.state === "active" ? <Done id={id} texte={done ?? e.accepted} right={done !== null} /> : <Accept id={id} tick={e.tick} onDone={setDone} />}
        </>
      ) : initialFailure(query) ? (
        (memberRefusal(code) ?? <Failure quoi="la note d'engagement" reread={() => query.refetch()} inProgress={query.isFetching} attempt={query.errorUpdateCount} />)
      ) : (
        <p role="status" className="m-0 text-texte-discret">
          Chargement…
        </p>
      )}
    </div>
  );
}

function Done({ id, texte: text, right }: { id: string; texte: string | null; right: boolean }) {
  const link = useRef<HTMLAnchorElement>(null);
  // La relecture peut monter ce bloc avant que « fait » soit posé : le focus
  // suit donc le passage à « juste », pas seulement le montage.
  useEffect(() => {
    if (right) link.current?.focus();
  }, [right]);
  return (
    <div className="flex flex-col gap-3">
      <p role="status" className="m-0 rounded-xl bg-tuile-lavande px-4 py-3 text-sm text-encre" data-testid="mission-engagement-done">
        {text}
      </p>
      <Link to={`/member/missions/${id}`} ref={link} className={`${fullPillClass} self-start`}>
        Voir ma mission
      </Link>
    </div>
  );
}

function Accept({ id, tick, onDone }: { id: string; tick: string; onDone: (notice: string) => void }) {
  const accept = useAcceptCommitment(id);
  const [checkmark, setCheckmark] = useState(false);
  const [alert, setAlert, alertKey] = useAlertText();
  const checkbox_ = useRef<HTMLInputElement>(null);
  const button = useRef<HTMLButtonElement>(null);

  const send = async () => {
    if (accept.isPending) return;
    if (!checkmark) {
      setAlert("Coche la case pour accepter ton engagement.");
      checkbox_.current?.focus();
      return;
    }
    setAlert(null);
    try {
      const r = await accept.mutateAsync();
      onDone(r.notice);
    } catch (err) {
      setAlert(notebookRefusal(err, "Ton engagement n'a pas pu être enregistré. Réessaie.").message);
      button.current?.focus();
    }
  };

  return (
    <form
      noValidate
      className={`${cardClass} flex flex-col gap-4`}
      data-testid="mission-engagement-form"
      onSubmit={(ev) => {
        ev.preventDefault();
        void send();
      }}
    >
      {alert && (
        <p key={alertKey} id="engagement-alerte" role="alert" className="m-0 text-sm font-semibold text-alerte">
          {alert}
        </p>
      )}
      <label className="inline-flex min-h-11 items-start gap-2 text-sm text-encre">
        <input ref={checkbox_} type="checkbox" className="mt-0.5 size-5" checked={checkmark} onChange={(ev) => setCheckmark(ev.target.checked)} aria-invalid={alert && !checkmark ? true : undefined} aria-describedby={alert ? "engagement-alerte" : undefined} data-testid="mission-engagement-box" />
        <span>{tick}</span>
      </label>
      <div>
        <button ref={button} type="submit" className={fullPillClass} aria-disabled={accept.isPending || undefined} data-testid="mission-engagement-submit">
          {accept.isPending ? "Enregistrement…" : "J'accepte et je deviens Hero"}
        </button>
      </div>
    </form>
  );
}
