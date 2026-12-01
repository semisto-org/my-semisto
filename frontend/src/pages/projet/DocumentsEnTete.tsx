import type { ReactNode, RefObject } from "react";
import { Link } from "react-router";
import type { OutilProjet } from "../../api/documents";
import { ouvrirProjet, ouvrirRecording } from "../../lib/v1";

// L'en-tête de l'onglet Documents : retour aux projets, nom du projet, et les
// onglets du projet. Messages et Tâches ne sont pas encore en React : ils
// s'ouvrent dans la v1 (la porte /ouvrir pose le hub du projet).

const onglet =
  "inline-flex min-h-11 items-center border-b-2 px-3 text-[15px] font-bold no-underline focus-visible:outline-2 focus-visible:outline-brand-600";

export function DocumentsEnTete({
  projetId,
  nom,
  outils,
  lectureSeule,
  titre,
  children,
}: {
  projetId: number;
  nom: string | null;
  outils: OutilProjet[];
  lectureSeule: boolean;
  titre: RefObject<HTMLHeadingElement | null>;
  children?: ReactNode;
}) {
  const racine = (kind: string) => outils.find((o) => o.kind === kind && o.enabled && o.root_recording_id)?.root_recording_id ?? null;
  const messages = racine("message_board");
  const taches = racine("todoset");

  return (
    <header className="flex flex-col gap-3">
      <Link
        to="/projets"
        className="inline-flex min-h-11 items-center gap-1 self-start text-sm font-bold text-brand-700 no-underline hover:underline focus-visible:outline-2 focus-visible:outline-brand-600"
      >
        <span aria-hidden="true">←</span>Projets
      </Link>
      <div className="flex flex-wrap items-center gap-3">
        <h1
          ref={titre}
          tabIndex={-1}
          className="m-0 min-w-0 text-[clamp(1.75rem,5vw,2.5rem)] font-black leading-tight text-brand-600 [overflow-wrap:anywhere] focus:outline-none"
        >
          {nom ?? "Projet"}
        </h1>
        {lectureSeule && <span className="rounded-full bg-humus-100 px-2 py-0.5 text-xs font-bold text-humus-700">Lecture seule</span>}
        {children}
      </div>
      <nav aria-label="Outils du projet" className="-mx-1 flex flex-wrap gap-1 border-b border-loam-900/10">
        <a href={messages ? ouvrirRecording(messages) : ouvrirProjet(projetId)} className={`${onglet} border-transparent text-loam-600 hover:text-brand-800`}>
          Messages
        </a>
        <a href={taches ? ouvrirRecording(taches) : ouvrirProjet(projetId)} className={`${onglet} border-transparent text-loam-600 hover:text-brand-800`}>
          Tâches
        </a>
        <span aria-current="page" className={`${onglet} border-brand-600 text-brand-800`}>
          Documents
        </span>
      </nav>
    </header>
  );
}
