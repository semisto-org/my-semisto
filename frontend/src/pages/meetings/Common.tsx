import { useCallback, useEffect, useMemo, useRef, useState, type ReactNode } from "react";
import { Link } from "react-router";
import { ApiError } from "../../api/client";
import { Breadcrumb as FilDAriane } from "../../ui/Navigation";
import { Skeleton } from "../../ui/Retours";
import { bouton, focus } from "../academy/CadreAcademy";

// Shared bits of the meeting screens: the breadcrumb, the load states and the
// dates read from the API.

/** Page-section h2: DESIGN.md h2 (19 / 900), same as Accueil. */
export const titreSection = "m-0 text-h2 font-black leading-tight text-encre";

/** Quiet empty line for in-page lists (not the full EmptyState block). */
export function EtatVide({ children }: { children: ReactNode }) {
  return <p className="m-0 text-sm text-texte-discret">{children}</p>;
}

/** Meeting-shaped API around the shared breadcrumb (`print:hidden` for paper minutes). */
export function Breadcrumb({ steps, current }: { steps: { label: string; to: string }[]; current: string }) {
  return (
    <FilDAriane
      className="print:hidden"
      items={[...steps.map((s) => ({ libelle: s.label, to: s.to })), { libelle: current }]}
    />
  );
}

type Query = { isPending: boolean; fetchStatus: string; error: unknown; data?: unknown; refetch: () => unknown };

export function LoadState({ query, what, children }: { query: Query; what: string; children: ReactNode }) {
  const pending = query.isPending && query.fetchStatus !== "idle";
  const error = query.error;
  const retry = () => void query.refetch();
  if (pending) return <Skeleton lignes={5} label={`Chargement de ${what.toLowerCase()}…`} />;
  const status = (error as { status?: number } | null)?.status;
  if (status === 404 || status === 403)
    return (
      <div className="mt-6 rounded-vide bg-fond-vide px-5 py-4" role="status">
        <p className="m-0 font-black text-encre">{what} est introuvable</p>
        <p className="m-0 mt-1 text-sm text-encre-douce">Soit la page n'existe plus, soit tu n'y as pas accès.</p>
      </div>
    );
  if (error)
    return (
      <div role="alert" className="mt-6 flex flex-wrap items-center gap-3 rounded-xl bg-tuile-rose px-4 py-3">
        <p className="m-0 font-bold text-ton-erreur">Impossible de charger la page.</p>
        <button type="button" onClick={retry} className={`inline-flex min-h-11 items-center rounded-full bg-encre px-4 font-bold text-white ${focus}`}>
          Réessayer
        </button>
      </div>
    );
  if (query.data === undefined)
    return (
      <div className="mt-6 rounded-vide bg-fond-vide px-5 py-4" role="status">
        <p className="m-0 font-black text-encre">{what} est introuvable</p>
        <p className="m-0 mt-1 text-sm text-encre-douce">Soit la page n'existe plus, soit tu n'y as pas accès.</p>
      </div>
    );
  return <>{children}</>;
}

const longDate = new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "long", year: "numeric", timeZone: "Europe/Brussels" });

export const dateLabel = (iso: string | null) => (iso ? longDate.format(new Date(iso)) : null);

// Gesture feedback for the whole page. Announcements clear the live region and
// fill it on the next tick, so the same sentence twice is read twice. A refusal
// is an alert keyed by a counter (a repeat is a new node, read again) that
// takes the focus once rendered.
// `refuse` takes a refusal already put into words by the screen that knows its context.
export type Feedback = {
  announce: (text: string) => void;
  fail: (error: unknown) => void;
  refuse: (text: string) => void;
  clear: () => void;
  /** Page-stable focus: survives layout remounts (e.g. start → running columns). */
  focus: (name: string) => void;
};

export function useFeedback() {
  const [said, setSaid] = useState("");
  const [alert, setAlert] = useState<{ text: string; n: number } | null>(null);
  const timer = useRef<number | undefined>(undefined);
  const alertRef = useRef<HTMLParagraphElement>(null);
  const focus = useRefocus();
  useEffect(() => () => window.clearTimeout(timer.current), []);
  useEffect(() => {
    if (alert) alertRef.current?.focus();
  }, [alert]);
  const feedback = useMemo<Feedback>(
    () => ({
      announce: (text) => {
        window.clearTimeout(timer.current);
        setAlert(null);
        setSaid("");
        timer.current = window.setTimeout(() => setSaid(text), 50);
      },
      fail: (error) => setAlert((x) => ({ text: refusal(error), n: (x?.n ?? 0) + 1 })),
      refuse: (text) => setAlert((x) => ({ text, n: (x?.n ?? 0) + 1 })),
      clear: () => setAlert(null),
      focus,
    }),
    [focus],
  );
  const regions = (
    <>
      <p role="status" className="sr-only" data-testid="meeting-announce">
        {said}
      </p>
      {alert && (
        <p key={alert.n} ref={alertRef} role="alert" tabIndex={-1} className="m-0 rounded-xl bg-tuile-rose px-4 py-3 font-bold text-ton-erreur outline-none" data-testid="meeting-alert">
          {alert.text}
        </p>
      )}
    </>
  );
  return { feedback, regions };
}

export function refusal(error: unknown): string {
  const code = error instanceof ApiError ? error.code : null;
  switch (code) {
    case "organizers_only":
      return "Seuls les organisateurs tiennent l'ordre du jour et l'état de la réunion.";
    case "read_only_project":
      return "Tu ne fais que lire ce projet : rien ne s'y change d'ici.";
    case "meeting_state":
      return "La réunion a changé d'état entre-temps : la page vient d'être relue.";
    case "not_a_meeting":
      return "Cet événement n'est plus en mode réunion.";
    case "not_shareable":
      return "Il n'y a pas encore de compte rendu à montrer : écris-le d'abord, puis obtiens le lien.";
    case "public_link_not_found":
      return "Ce lien public n'existe plus : la page vient d'être relue.";
    case "pause_not_coverable":
      return "Une pause ne se marque pas traitée.";
    case "not_found":
      return "Ce point n'existe plus : la page vient d'être relue.";
    case "invalid":
      return "Ce point n'a pas pu être enregistré : vérifie le titre, la durée et le porteur.";
    case "author_only":
      return "Chacun n'écrit que ses propres notes : celles-ci ne sont pas les tiennes.";
    case "project_off_limits":
      return "Ce projet n'accepte pas de tâche de ta part : choisis-en un autre.";
    case "already_promoted":
      return "Cette tâche existe déjà : la page vient d'être relue.";
    case "no_todolist":
      return "Ce projet n'a pas de liste de tâches : choisis-en un autre ou crée une liste.";
    case "no_todo":
      return "Cette action n'a pas encore de tâche : la page vient d'être relue.";
    case "name_missing":
      return "Donne un nom à la nouvelle liste.";
    case "target_project_not_found":
      return "Ce projet ne peut pas accueillir l'événement : choisis-en un autre dans la liste.";
    case "not_movable":
      return "Cet élément ne se déplace pas vers un autre projet.";
    case "meeting_running":
      return "La réunion est en cours : termine-la avant de quitter le mode réunion.";
    case "not_organizer":
      return "Seuls les organisateurs de la réunion pointent les heures du groupe.";
    case "time_tracking_disabled":
      return "Le suivi du temps est désactivé sur ce projet : rien ne peut être pointé ici.";
    case "meeting_link_exists":
      return "Cette réunion a déjà un lien de visio : la page vient d'être relue.";
    case "google_meet_unavailable":
      return "La visio Google n'est pas encore branchée. Colle ton lien dans le lieu en attendant.";
    case "meeting_wrong_state":
      return "La réunion n'est pas en cours : la page vient d'être relue.";
    case "pause_has_no_note":
      return "Une pause n'a pas de note.";
    case "title_missing":
      return "Écris le titre de la sous-tâche.";
    case "unsupported_file":
      return "Ce fichier n'est pas un document Word (.docx).";
    case "file_too_large":
      return "Ce document Word est trop gros.";
    case "unreadable_docx":
      return "Ce document Word est illisible : enregistre-le de nouveau en .docx puis réessaie.";
    case "empty_document":
      return "Ce document Word est vide.";
    case "param_missing":
      return "Choisis d'abord un document Word.";
    case "invalid_transcript":
      return "Ce n'est pas un transcript au format { speaker, text }.";
    case "transcript_processing":
      return "La transcription est en cours : attends qu'elle finisse avant de redéposer.";
    case "audio_missing":
      return "Choisis un fichier audio à déposer.";
    case "audio_too_large":
      return "Cet enregistrement est trop lourd (2 Go au plus) : compresse-le, ou dépose le transcript déjà fait.";
    case "audio_type_invalid":
      return "Ce fichier n'est pas un enregistrement audio ou vidéo.";
    case "no_audio":
      return "Il n'y a pas d'enregistrement à retranscrire.";
    case "not_a_participant":
      return "Cette personne ne fait pas partie du hub.";
    case "speaker_not_found":
      return "Cette voix n'appartient pas à ce transcript : la page vient d'être relue.";
    case "transcript_not_found":
      return "Ce transcript n'existe plus : la page vient d'être relue.";
    case "rate_limited":
      return "Trop de demandes d'affilée. Réessaie dans quelques minutes.";
    case "google_meet_error":
      return "Google n'a pas pu créer la salle de visio. Réessaie dans un instant, ou colle ton lien dans le lieu.";
    case "google_sync_disabled":
      return "La synchronisation Google Agenda est coupée pour ce hub : elle se rallume dans les réglages du hub.";
    case "google_not_configured":
      return "Google Agenda n'est pas encore branché sur ce serveur.";
    case "google_calendar_error":
      return "Google Agenda n'a pas répondu. Réessaie dans un instant.";
    default:
      return "Le geste n'a pas pu aboutir. Réessaie dans un instant.";
  }
}

// Puts the focus on the control named by its `data-focus` once it is rendered,
// then keeps it there while the page is reread: a control that React moves or
// remounts (a point that changes place, a button that comes back after the
// refetch) gets the focus back instead of leaving it on the body. The target is
// dropped as soon as the focus goes anywhere else once it has been reached.
const FOCUSABLE = "input, button, select, textarea, a[href], [tabindex]";

export function useRefocus() {
  const cible = useRef<{ name: string; force: boolean } | null>(null);
  const [, tick] = useState(0);
  useEffect(() => {
    const onFocus = (e: FocusEvent) => {
      const t = e.target as HTMLElement | null;
      // A target not yet reached stays: React itself gives the focus back to a
      // node it has just moved, which is not the person going elsewhere.
      if (cible.current && !cible.current.force && t?.dataset?.focus !== cible.current.name) cible.current = null;
    };
    document.addEventListener("focusin", onFocus);
    return () => document.removeEventListener("focusin", onFocus);
  }, []);
  useEffect(() => {
    const c = cible.current;
    if (!c) return;
    const marque = document.querySelector<HTMLElement>(`[data-focus="${c.name}"]`);
    if (!marque) return;
    // A mark on a wrapper (a searchable list) gives the focus to its field.
    const el = marque.matches(FOCUSABLE) ? marque : (marque.querySelector<HTMLElement>(FOCUSABLE) ?? marque);
    const actif = document.activeElement;
    const perdu = !actif || actif === document.body || !actif.isConnected;
    if (actif !== el && (c.force || perdu)) {
      c.force = false;
      el.focus();
    } else if (actif === el) c.force = false;
  });
  return useCallback((name: string) => {
    cible.current = { name, force: true };
    tick((x) => x + 1);
  }, []);
}

// The useful links of a meeting type (v1 `meeting_type_links/_section`): an
// internal link stays in the tab, an external one opens a new tab and says so.
export function UsefulLinks({ id, links }: { id: string; links: { id: number; label: string; url: string; internal: boolean }[] }) {
  if (links.length === 0) return null;
  return (
    <section aria-labelledby={id} data-testid="meeting-type-links">
      <h2 id={id} className={titreSection}>
        Liens utiles
      </h2>
      <ul className="m-0 mt-2 flex list-none flex-wrap gap-x-4 p-0">
        {links.map((l) => (
          <li key={l.id} className="min-w-0">
            <a
              href={l.url}
              {...(l.internal ? {} : { target: "_blank", rel: "noopener noreferrer" })}
              className={`inline-flex min-h-11 min-w-11 items-center break-all font-bold text-prune underline ${focus}`}
            >
              {l.label}
              {!l.internal && (
                <>
                  {" "}
                  <span className="sr-only">(s'ouvre dans un nouvel onglet)</span>
                </>
              )}
            </a>
          </li>
        ))}
      </ul>
    </section>
  );
}

// « Copier le lien » sans l'ouvrir, pour le coller ailleurs (v1
// `shared/_copy_icon_button` à côté de « Rejoindre »). L'issue s'annonce ; un
// navigateur qui refuse la copie le dit, sans bloquer le reste.
export function CopierLeLien({ url, quoi, feedback, testId, focusName }: { url: string; quoi: string; feedback: Feedback; testId: string; focusName?: string }) {
  const copier = async () => {
    try {
      await navigator.clipboard.writeText(url);
      feedback.announce(`Lien ${quoi} copié.`);
    } catch {
      feedback.refuse(`La copie n'a pas abouti : le lien ${quoi} est ${url}`);
    }
  };
  return (
    <button type="button" data-focus={focusName} aria-label={`Copier le lien ${quoi}`} onClick={() => void copier()} className={`${bouton} border border-encre/14 bg-white text-encre-douce`} data-testid={testId}>
      Copier le lien
    </button>
  );
}
