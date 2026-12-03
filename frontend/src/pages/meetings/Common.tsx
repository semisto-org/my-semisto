import type { ReactNode } from "react";
import { Link } from "react-router";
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
