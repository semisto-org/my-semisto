import { useEffect, useRef, type ReactNode } from "react";
import type { FicheFusion } from "../../api/contactsFusion";
import { bouton, focus, Lien } from "../academy/annuaire/Cadre";

// Les pièces communes aux écrans Doublons et Fusionner (C3).

const jour = (iso: string) => new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "long", year: "numeric" }).format(new Date(`${iso}T12:00:00`));

// Ce qui permet de choisir entre deux fiches (v1 `contacto/merges/_fiche`) :
// les coordonnées, la date de création et ce que la fiche porte.
export function FicheResume({ fiche, lien = true }: { fiche: FicheFusion; lien?: boolean }) {
  const coordonnees = [fiche.email ?? "sans adresse", fiche.telephone, fiche.tva].filter(Boolean).join(" · ");
  return (
    <span className="flex min-w-0 flex-1 items-start gap-3">
      <span
        aria-hidden="true"
        className={`flex h-10 w-10 flex-none items-center justify-center rounded-xl text-xs font-bold text-white ${fiche.organisation ? "bg-humus-600" : "bg-brand-600"}`}
      >
        {fiche.initiales}
      </span>
      <span className="min-w-0 flex-1">
        {lien ? (
          <Lien url={fiche.url} className={`inline-flex min-h-11 max-w-full items-center font-bold [overflow-wrap:anywhere] text-loam-900 no-underline hover:underline ${focus}`} data-testid="fiche-nom">
            {fiche.nom}
          </Lien>
        ) : (
          <span className="block font-bold text-loam-900 [overflow-wrap:anywhere]" data-testid="fiche-nom">
            {fiche.nom}
          </span>
        )}
        <span className="block break-all text-sm text-loam-600">{coordonnees}</span>
        <span className="block text-xs text-loam-600" data-testid="fiche-porte">
          créée le {jour(fiche.cree_le)} · {fiche.porte.length > 0 ? fiche.porte.join(" · ") : "rien de rattaché"}
        </span>
      </span>
    </span>
  );
}

// La confirmation, DANS la page (pas une boîte du navigateur) : la fusion est
// définitive. Le focus arrive sur la question à l'ouverture ; « Annuler » le
// rend au bouton qui l'a ouverte (`onAnnuler` s'en charge).
export function Confirmation({
  titre,
  children,
  enCours,
  onConfirmer,
  onAnnuler,
  testId,
}: {
  titre: string;
  children: ReactNode;
  enCours: boolean;
  onConfirmer: () => void;
  onAnnuler: () => void;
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
          onAnnuler();
        }
      }}
      className="rounded-2xl border-2 border-danger-500/40 bg-danger-50 p-4" data-testid={testId}>
      <h3 id={`${testId}-titre`} ref={question} tabIndex={-1} className="m-0 text-base font-black text-danger-700 [overflow-wrap:anywhere] focus:outline-none">
        {titre}
      </h3>
      <div className="mt-1 text-sm text-loam-800 [overflow-wrap:anywhere]">{children}</div>
      <div className="mt-3 flex flex-wrap gap-2">
        <button
          type="button"
          aria-disabled={enCours}
          onClick={() => {
            if (!enCours) onConfirmer();
          }}
          className={`${bouton} bg-danger-700 text-white aria-disabled:opacity-60`}
          data-testid={`${testId}-oui`}
        >
          {enCours ? "Fusion…" : "Confirmer la fusion"}
        </button>
        <button type="button" onClick={onAnnuler} className={`${bouton} border border-loam-900/20 text-loam-900`} data-testid={`${testId}-non`}>
          Annuler
        </button>
      </div>
    </div>
  );
}

// L'en-tête des deux écrans, et le refus sans la lentille.
export function EnTete({ titre, sousTitre, titreRef, actions }: { titre: string; sousTitre?: string; titreRef: React.RefObject<HTMLHeadingElement | null>; actions?: ReactNode }) {
  return (
    <header className="flex flex-wrap items-end justify-between gap-4">
      <div className="min-w-0">
        <p className="m-0 text-xs font-bold uppercase tracking-wider text-brand-700">Contacts</p>
        <h1 ref={titreRef} tabIndex={-1} className="m-0 text-[clamp(2rem,6vw,2.9rem)] font-black leading-tight text-loam-900 focus:outline-none">
          {titre}
        </h1>
        {sousTitre && <p className="m-0 mt-1 text-loam-600">{sousTitre}</p>}
      </div>
      <div className="flex flex-wrap items-center gap-2">
        <Lien url="/app/contacts" className={`${bouton} border border-loam-900/20 text-loam-900`}>
          Contacts
        </Lien>
        {actions}
      </div>
    </header>
  );
}

export function Refus() {
  return (
    <div role="alert" className="rounded-[22px] bg-white p-6">
      <h2 className="m-0 text-xl font-black text-brand-800">Accès réservé</h2>
      <p className="mb-0 mt-2 text-loam-700">Les Contacts sont réservés aux personnes qui en ont l'accès dans ce hub. Demande-le à un·e admin du hub.</p>
    </div>
  );
}

export const messageErreur = (code: string | null, message: string | undefined) =>
  code === "merge_refused" || code === "nothing_to_merge"
    ? (message ?? "La fusion a été refusée.")
    : code === "not_found"
      ? "Une des fiches n'existe plus dans ce hub. Recharge la page."
      : "La fusion n'a pas abouti. Rien n'a changé : réessaie.";
