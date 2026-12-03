import { useEffect, useMemo, useRef, useState, type ReactNode } from "react";
import { Link } from "react-router";
import { ApiError } from "../../api/client";
import { focus } from "../academy/CadreAcademy";

// Shared bits of the meeting screens: the breadcrumb, the load states and the
// dates read from the API.

export function Breadcrumb({ steps, current }: { steps: { label: string; to: string }[]; current: string }) {
  return (
    <nav aria-label="Fil d'Ariane" className="text-sm text-loam-600">
      <ol className="m-0 flex list-none flex-wrap items-center gap-x-2 p-0">
        {steps.map((s) => (
          <li key={s.to} className="flex min-w-0 items-center gap-x-2">
            <Link to={s.to} className={`inline-flex min-h-11 items-center break-words font-bold text-brand-700 underline ${focus}`}>
              {s.label}
            </Link>
            <span aria-hidden="true">›</span>
          </li>
        ))}
        <li aria-current="page" className="min-w-0 break-words">
          {current}
        </li>
      </ol>
    </nav>
  );
}

type Query = { isPending: boolean; fetchStatus: string; error: unknown; data?: unknown; refetch: () => unknown };

export function LoadState({ query, what, children }: { query: Query; what: string; children: ReactNode }) {
  const pending = query.isPending && query.fetchStatus !== "idle";
  const error = query.error;
  const retry = () => void query.refetch();
  if (pending)
    return (
      <p role="status" className="m-0 text-loam-500">
        Chargement…
      </p>
    );
  const status = (error as { status?: number } | null)?.status;
  if (status === 404 || status === 403) return <p className="m-0 text-loam-700">{what} est introuvable, ou tu n'y as pas accès.</p>;
  if (error)
    return (
      <div role="alert" className="flex flex-wrap items-center gap-3">
        <p className="m-0">Impossible de charger la page.</p>
        <button type="button" onClick={retry} className={`inline-flex min-h-11 items-center rounded-full bg-brand-600 px-4 font-bold text-white ${focus}`}>
          Réessayer
        </button>
      </div>
    );
  if (query.data === undefined) return <p className="m-0 text-loam-700">{what} est introuvable, ou tu n'y as pas accès.</p>;
  return <>{children}</>;
}

const longDate = new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "long", year: "numeric", timeZone: "Europe/Brussels" });

export const dateLabel = (iso: string | null) => (iso ? longDate.format(new Date(iso)) : null);

// Gesture feedback for the whole page. Announcements clear the live region and
// fill it on the next tick, so the same sentence twice is read twice. A refusal
// is an alert keyed by a counter (a repeat is a new node, read again) that
// takes the focus once rendered.
export type Feedback = { announce: (text: string) => void; fail: (error: unknown) => void; clear: () => void };

export function useFeedback() {
  const [said, setSaid] = useState("");
  const [alert, setAlert] = useState<{ text: string; n: number } | null>(null);
  const timer = useRef<number | undefined>(undefined);
  const alertRef = useRef<HTMLParagraphElement>(null);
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
      clear: () => setAlert(null),
    }),
    [],
  );
  const regions = (
    <>
      <p role="status" className="sr-only" data-testid="meeting-announce">
        {said}
      </p>
      {alert && (
        <p key={alert.n} ref={alertRef} role="alert" tabIndex={-1} className="m-0 rounded-xl bg-danger-50 px-4 py-3 font-bold text-danger-700 outline-none" data-testid="meeting-alert">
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
      return "Tu ne fais que lire ce projet : la réunion ne se change pas d'ici.";
    case "meeting_state":
      return "La réunion a changé d'état entre-temps : la page vient d'être relue.";
    case "not_a_meeting":
      return "Cet événement n'est plus en mode réunion.";
    case "pause_not_coverable":
      return "Une pause ne se marque pas traitée.";
    case "not_found":
      return "Ce point n'existe plus : la page vient d'être relue.";
    case "invalid":
      return "Ce point n'a pas pu être enregistré : vérifie le titre, la durée et le porteur.";
    default:
      return "Le geste n'a pas pu aboutir. Réessaie dans un instant.";
  }
}
