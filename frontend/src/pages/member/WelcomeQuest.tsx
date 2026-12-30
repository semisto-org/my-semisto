import { useEffect, useRef, useState, type FormEvent } from "react";
import { useSearchParams } from "react-router";
import { ApiError } from "../../api/client";
import { usePointerMeeting, useWelcomeDayQuest, type QuestMember } from "../../api/heroAndWelcome";
import { useAlertText, useAnnouncer } from "../../lib/announce";
import { initialFailure } from "../../ui/Failure";
import { Breadcrumb } from "../../ui/Navigation";
import { NotFound } from "../NotFound";
import { useFocusToArrival } from "../project/arrivalAnnouncement";
import { Face } from "./MemberMission";
import { Failure, card as cardClass, messageOf, darkPill as darkPillClass, memberRefusal, serif } from "./Missions";
import "../../styles/memberSpace.css";

// Welcome Day (v2), d'après la v1 /my/missions/welcome
// (`my_semisto/welcome_quest/index`) : les trois pas de chaque membre des hubs
// que j'administre (se présenter, lever la main, rencontrer l'équipe) et le
// geste « A rencontré l'équipe », pensé pour le téléphone, le jour même. Le
// badge Semeur tombe quand les trois pas sont faits. Réservé aux admins du hub.

export function WelcomeQuest() {
  const [params, setParams] = useSearchParams();
  const q = params.get("q") ?? "";
  const query = useWelcomeDayQuest(q);
  const pointer = usePointerMeeting(q);
  const h1 = useRef<HTMLHeadingElement>(null);
  const field = useRef<HTMLInputElement>(null);
  const [input, setInput] = useState(q);
  useEffect(() => setInput(q), [q]);
  const [message, announce] = useAnnouncer();
  const [alert, setAlert, alertKey] = useAlertText();
  const [inProgress, setInProgress] = useState<number | null>(null);
  useFocusToArrival(query.data ? "welcome-day" : initialFailure(query) ? "welcome-day-echec" : null, h1);
  const code = query.error instanceof ApiError ? query.error.code : null;
  const d = query.data;

  const search = (ev: FormEvent) => {
    ev.preventDefault();
    const next = input.trim();
    setParams(next ? { q: next } : {}, { replace: true });
  };

  // Le bouton pressé disparaît avec le pas coché : le focus passe à la ligne
  // (un paragraphe focalisable), jamais à <body>.
  const rows = useRef<Map<number, HTMLElement>>(new Map());
  const [toFollow, setToFollow] = useState<{ id: number; n: number } | null>(null);
  useEffect(() => {
    if (toFollow) rows.current.get(toFollow.id)?.focus();
  }, [toFollow]);

  const meeting = (m: QuestMember) => {
    if (pointer.isPending) return;
    setAlert(null);
    setInProgress(m.id);
    pointer.mutate(m.id, {
      onSuccess: (r) => {
        setInProgress(null);
        announce(r.notice);
        setToFollow((s) => ({ id: m.id, n: (s?.n ?? 0) + 1 }));
      },
      onError: (e) => {
        setInProgress(null);
        setAlert(messageOf(e, "Ce pas n'a pas pu être coché. Réessaie."));
      },
    });
  };

  if (query.error instanceof ApiError && query.error.status === 404 && !query.data) return <NotFound />;

  return (
    <div className="mx-auto flex min-w-0 max-w-3xl flex-col gap-5 pb-10" data-testid="welcome-day">
      <Breadcrumb
        items={[
          { libelle: "Accueil", to: "/" },
          { libelle: "Missions", to: "/member/missions" },
          { libelle: d?.title ?? "Welcome Day : la quête de Semeur" },
        ]}
      />
      <header className="flex flex-col gap-1">
        <h1 ref={h1} tabIndex={-1} className={`m-0 text-[clamp(1.9rem,5vw,2.5rem)] leading-tight focus:outline-none ${serif}`}>
          {d?.title ?? "Welcome Day : la quête de Semeur"}
        </h1>
        {d && <p className="m-0 text-encre-douce">{d.intro}</p>}
      </header>
      {d ? (
        <>
          <form role="search" onSubmit={search} className="flex gap-2">
            <label className="min-w-0 flex-1">
              <span className="sr-only">{d.search}</span>
              <input
                ref={field}
                type="search"
                value={input}
                onChange={(e) => setInput(e.target.value)}
                placeholder={d.search}
                className="block min-h-11 w-full rounded-xl border border-filet-champ bg-white px-3 py-2 text-encre focus-visible:outline-2 focus-visible:outline-prune"
                data-testid="quest-search"
              />
            </label>
            <button type="submit" className={darkPillClass}>
              Chercher
            </button>
          </form>
          {alert && (
            <p key={alertKey} role="alert" className="m-0 text-sm font-semibold text-alerte" data-testid="welcome-day-alerte">
              {alert}
            </p>
          )}
          <p role="status" className={message ? "m-0 rounded-xl bg-tuile-lavande px-4 py-3 text-sm text-encre" : "sr-only"} data-testid="welcome-day-message">
            {message}
          </p>
          {d.members.length === 0 ? (
            <p className={`${cardClass} m-0 p-5 text-sm text-texte-discret`} data-testid="quest-empty">
              {d.q ? "Aucun membre ne correspond à cette recherche." : "Aucun membre à accueillir pour le moment."}
            </p>
          ) : (
            <ul className="m-0 flex list-none flex-col gap-2 p-0" aria-label="Les membres" data-testid="quest-members">
              {d.members.map((m) => (
                <li key={m.id} className={`${cardClass} flex flex-wrap items-center gap-3 px-4 py-3`} data-testid="quest-member">
                  <Face p={m} size={44} />
                  <div className="min-w-32 flex-1">
                    <p
                      ref={(el) => {
                        if (el) rows.current.set(m.id, el);
                        else rows.current.delete(m.id);
                      }}
                      tabIndex={-1}
                      className="m-0 break-words text-sm font-semibold text-encre focus:outline-none focus-visible:outline-2 focus-visible:outline-prune"
                    >
                      {m.name}
                    </p>
                    <ul className="m-0 flex list-none flex-wrap gap-x-3 p-0 text-xs text-encre-douce" aria-label={`Les pas de ${m.name}`}>
                      {m.steps.map((s) => (
                        <li key={s.key} className={s.done ? "text-prune" : undefined} data-testid={`quest-step-${s.key}`}>
                          <span aria-hidden="true">{s.done ? "✓ " : "○ "}</span>
                          {s.label}
                          <span className="sr-only">{s.done ? " : fait" : " : pas encore"}</span>
                        </li>
                      ))}
                    </ul>
                  </div>
                  {m.complete ? (
                    <span className="rounded-full bg-tuile-lavande px-3 py-1 text-xs font-semibold text-prune" data-testid="quest-badge">
                      {d.badge_name}
                    </span>
                  ) : m.can_meet ? (
                    <button
                      type="button"
                      aria-label={`${d.met_button} : ${m.name}`}
                      aria-disabled={pointer.isPending || undefined}
                      onClick={() => meeting(m)}
                      className={`${darkPillClass} aria-disabled:opacity-60`}
                      data-testid="quest-met"
                    >
                      {inProgress === m.id ? "Enregistrement…" : d.met_button}
                    </button>
                  ) : null}
                </li>
              ))}
            </ul>
          )}
        </>
      ) : initialFailure(query) ? (
        (memberRefusal(code) ?? <Failure quoi="la quête du Welcome Day" reread={() => query.refetch()} inProgress={query.isFetching} attempt={query.errorUpdateCount} />)
      ) : (
        <p role="status" className="m-0 text-texte-discret">
          Chargement…
        </p>
      )}
    </div>
  );
}
