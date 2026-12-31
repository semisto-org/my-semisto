import { useEffect, useRef, type ReactNode } from "react";
import type { MergeRecord } from "../../api/contactsMerge";
import { button as buttonClass, focus, AppLink } from "../academy/directory/Layout";

// Les pièces communes aux écrans Doublons et Fusionner (C3).

const day = (iso: string) => new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "long", year: "numeric" }).format(new Date(`${iso}T12:00:00`));

// Ce qui permet de choisir entre deux fiches (v1 `contacto/merges/_fiche`) :
// les coordonnées, la date de création et ce que la fiche porte.
export function SummaryRecord({ record_sheet: record, link: link = true }: { record_sheet: MergeRecord; link?: boolean }) {
  const coordinates = [record.email ?? "sans adresse", record.phone, record.vat].filter(Boolean).join(" · ");
  return (
    <span className="flex min-w-0 flex-1 items-start gap-3">
      <span
        aria-hidden="true"
        className={`flex h-10 w-10 flex-none items-center justify-center rounded-xl text-xs font-bold text-white ${record.organisation ? "bg-prune" : "bg-encre"}`}
      >
        {record.initials}
      </span>
      <span className="min-w-0 flex-1">
        {link ? (
          <AppLink url={record.url} className={`inline-flex min-h-11 max-w-full items-center font-bold [overflow-wrap:anywhere] text-encre no-underline hover:underline ${focus}`} data-testid="fiche-nom">
            {record.name}
          </AppLink>
        ) : (
          <span className="block font-bold text-encre [overflow-wrap:anywhere]" data-testid="fiche-nom">
            {record.name}
          </span>
        )}
        <span className="block break-all text-sm text-texte-discret">{coordinates}</span>
        <span className="block text-xs text-texte-discret" data-testid="fiche-porte">
          créée le {day(record.created_on)} · {record.gate.length > 0 ? record.gate.join(" · ") : "rien de rattaché"}
        </span>
      </span>
    </span>
  );
}

// La confirmation, DANS la page (pas une boîte du navigateur) : la fusion est
// définitive. Le focus arrive sur la question à l'ouverture ; « Annuler » le
// rend au bouton qui l'a ouverte (`onCancel` s'en charge).
export function Confirmation({
  title: title,
  children,
  inProgress,
  onConfirm,
  onCancel,
  testId,
}: {
  title: string;
  children: ReactNode;
  inProgress: boolean;
  onConfirm: () => void;
  onCancel: () => void;
  testId: string;
}) {
  const question = useRef<HTMLHeadingElement>(null);
  useEffect(() => question.current?.focus(), []);
  return (
    <div
      role="group"
      aria-labelledby={`${testId}-titre`}
      onKeyDown={(e) => {
        // Échap annule, comme le bouton « Annuler ».
        if (e.key === "Escape") {
          e.preventDefault();
          onCancel();
        }
      }}
      className="rounded-2xl border-2 border-alerte/40 bg-tuile-rose p-4" data-testid={testId}>
      <h3 id={`${testId}-titre`} ref={question} tabIndex={-1} className="m-0 text-base font-black text-ton-erreur [overflow-wrap:anywhere] focus:outline-none">
        {title}
      </h3>
      <div className="mt-1 text-sm text-encre [overflow-wrap:anywhere]">{children}</div>
      <div className="mt-3 flex flex-wrap gap-2">
        <button
          type="button"
          aria-disabled={inProgress}
          onClick={() => {
            if (!inProgress) onConfirm();
          }}
          className={`${buttonClass} border-2 border-alerte bg-white text-alerte aria-disabled:opacity-60`}
          data-testid={`${testId}-oui`}
        >
          {inProgress ? "Fusion…" : "Confirmer la fusion"}
        </button>
        <button type="button" onClick={onCancel} className={`${buttonClass} border border-encre/20 text-encre`} data-testid={`${testId}-non`}>
          Annuler
        </button>
      </div>
    </div>
  );
}

// L'en-tête des deux écrans, et le refus sans la lentille.
export function Header({ title: title, subtitle, titleRef, actions }: { title: string; subtitle?: string; titleRef: React.RefObject<HTMLHeadingElement | null>; actions?: ReactNode }) {
  return (
    <header className="flex flex-wrap items-end justify-between gap-4">
      <div className="min-w-0">
        <h1 ref={titleRef} tabIndex={-1} className="m-0 text-[clamp(2rem,6vw,2.9rem)] font-black leading-tight text-encre focus:outline-none">
          {title}
        </h1>
        {subtitle && <p className="m-0 mt-1 text-texte-discret">{subtitle}</p>}
      </div>
      <div className="flex flex-wrap items-center gap-2">
        <AppLink url="/app/contacts" className={`${buttonClass} border border-encre/20 text-encre`}>
          Contacts
        </AppLink>
        {actions && <div data-page-actions="">{actions}</div>}
      </div>
    </header>
  );
}

export function Refusal() {
  return (
    <div role="alert" className="rounded-[22px] bg-white p-6">
      <h2 className="m-0 text-xl font-black text-encre">Accès réservé</h2>
      <p className="mb-0 mt-2 text-encre-douce">Les Contacts sont réservés aux personnes qui en ont l'accès dans ce hub. Demande-le à un·e admin du hub.</p>
    </div>
  );
}

export const errorMessage = (code: string | null, message: string | undefined) =>
  code === "merge_refused" || code === "nothing_to_merge"
    ? (message ?? "La fusion a été refusée.")
    : code === "not_found"
      ? "Une des fiches n'existe plus dans ce hub. Recharge la page."
      : "La fusion n'a pas abouti. Rien n'a changé : réessaie.";
