import { useEffect, useRef, useState, type FormEvent } from "react";
import { Link, useSearchParams } from "react-router";
import { ApiError } from "../../api/client";
import { usePointerRencontre, useQueteDuWelcomeDay, type MembreDeLaQuete } from "../../api/heroEtAccueil";
import { useAlertText, useAnnouncer } from "../../lib/announce";
import { echecInitial } from "../../ui/Echec";
import { Breadcrumb } from "../../ui/Navigation";
import { Introuvable } from "../Introuvable";
import { useFocusALArrivee } from "../projet/annonceDArrivee";
import { Visage } from "./MissionMembre";
import { Echec, carte, focus, messageDe, piluleFoncee, refusMembre, serif } from "./Missions";
import "../../styles/espace-membre.css";

// Welcome Day (v2), d'après la v1 /my/missions/welcome
// (`my_semisto/welcome_quest/index`) : les trois pas de chaque membre des hubs
// que j'administre (se présenter, lever la main, rencontrer l'équipe) et le
// geste « A rencontré l'équipe », pensé pour le téléphone, le jour même. Le
// badge Semeur tombe quand les trois pas sont faits. Réservé aux admins du hub.

export function QueteBienvenue() {
  const [params, setParams] = useSearchParams();
  const q = params.get("q") ?? "";
  const requete = useQueteDuWelcomeDay(q);
  const pointer = usePointerRencontre(q);
  const h1 = useRef<HTMLHeadingElement>(null);
  const champ = useRef<HTMLInputElement>(null);
  const [saisie, setSaisie] = useState(q);
  useEffect(() => setSaisie(q), [q]);
  const [message, annoncer] = useAnnouncer();
  const [alerte, setAlerte, cleAlerte] = useAlertText();
  const [enCours, setEnCours] = useState<number | null>(null);
  useFocusALArrivee(requete.data ? "welcome-day" : echecInitial(requete) ? "welcome-day-echec" : null, h1);
  const code = requete.error instanceof ApiError ? requete.error.code : null;
  const d = requete.data;

  const chercher = (ev: FormEvent) => {
    ev.preventDefault();
    const suivant = saisie.trim();
    setParams(suivant ? { q: suivant } : {}, { replace: true });
  };

  // Le bouton pressé disparaît avec le pas coché : le focus passe à la ligne
  // (un paragraphe focalisable), jamais à <body>.
  const lignes = useRef<Map<number, HTMLElement>>(new Map());
  const [aSuivre, setASuivre] = useState<{ id: number; n: number } | null>(null);
  useEffect(() => {
    if (aSuivre) lignes.current.get(aSuivre.id)?.focus();
  }, [aSuivre]);

  const rencontre = (m: MembreDeLaQuete) => {
    if (pointer.isPending) return;
    setAlerte(null);
    setEnCours(m.id);
    pointer.mutate(m.id, {
      onSuccess: (r) => {
        setEnCours(null);
        annoncer(r.notice);
        setASuivre((s) => ({ id: m.id, n: (s?.n ?? 0) + 1 }));
      },
      onError: (e) => {
        setEnCours(null);
        setAlerte(messageDe(e, "Ce pas n'a pas pu être coché. Réessaie."));
      },
    });
  };

  if (requete.error instanceof ApiError && requete.error.status === 404 && !requete.data) return <Introuvable />;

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
          <form role="search" onSubmit={chercher} className="flex gap-2">
            <label className="min-w-0 flex-1">
              <span className="sr-only">{d.search}</span>
              <input
                ref={champ}
                type="search"
                value={saisie}
                onChange={(e) => setSaisie(e.target.value)}
                placeholder={d.search}
                className="block min-h-11 w-full rounded-xl border border-filet-champ bg-white px-3 py-2 text-encre focus-visible:outline-2 focus-visible:outline-prune"
                data-testid="quest-search"
              />
            </label>
            <button type="submit" className={piluleFoncee}>
              Chercher
            </button>
          </form>
          {alerte && (
            <p key={cleAlerte} role="alert" className="m-0 text-sm font-semibold text-alerte" data-testid="welcome-day-alerte">
              {alerte}
            </p>
          )}
          <p role="status" className={message ? "m-0 rounded-xl bg-tuile-lavande px-4 py-3 text-sm text-encre" : "sr-only"} data-testid="welcome-day-message">
            {message}
          </p>
          {d.members.length === 0 ? (
            <p className={`${carte} m-0 p-5 text-sm text-texte-discret`} data-testid="quest-empty">
              {d.q ? "Aucun membre ne correspond à cette recherche." : "Aucun membre à accueillir pour le moment."}
            </p>
          ) : (
            <ul className="m-0 flex list-none flex-col gap-2 p-0" aria-label="Les membres" data-testid="quest-members">
              {d.members.map((m) => (
                <li key={m.id} className={`${carte} flex flex-wrap items-center gap-3 px-4 py-3`} data-testid="quest-member">
                  <Visage p={m} size={44} />
                  <div className="min-w-32 flex-1">
                    <p
                      ref={(el) => {
                        if (el) lignes.current.set(m.id, el);
                        else lignes.current.delete(m.id);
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
                      onClick={() => rencontre(m)}
                      className={`${piluleFoncee} aria-disabled:opacity-60`}
                      data-testid="quest-met"
                    >
                      {enCours === m.id ? "Enregistrement…" : d.met_button}
                    </button>
                  ) : null}
                </li>
              ))}
            </ul>
          )}
        </>
      ) : echecInitial(requete) ? (
        (refusMembre(code) ?? <Echec quoi="la quête du Welcome Day" relire={() => requete.refetch()} enCours={requete.isFetching} essai={requete.errorUpdateCount} />)
      ) : (
        <p role="status" className="m-0 text-texte-discret">
          Chargement…
        </p>
      )}
    </div>
  );
}
