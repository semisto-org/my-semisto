import type { ReactNode, RefObject } from "react";
import { Link, useParams } from "react-router";
import type { OutilProjet } from "../../api/documents";

// L'en-tête de l'onglet Documents : retour aux projets, nom du projet, ses
// pastilles d'état et les onglets du projet : « Accueil du projet », puis
// Messages et Tâches (leurs onglets React), qui prennent le nom de l'outil
// (renommable en v1) et n'existent que si le projet a l'outil.

const onglet =
  "inline-flex min-h-11 items-center border-b-2 px-3 text-[15px] font-bold no-underline [overflow-wrap:anywhere] focus-visible:outline-2 focus-visible:outline-brand-600";

const pastille = "rounded-full px-2 py-0.5 text-xs font-bold";

export function DocumentsEnTete({
  nom,
  outils,
  nomDocuments,
  lectureSeule,
  archive,
  titre,
  children,
}: {
  nom: string | null;
  outils: OutilProjet[];
  nomDocuments: string;
  lectureSeule: boolean;
  archive: boolean;
  titre: RefObject<HTMLHeadingElement | null>;
  children?: ReactNode;
}) {
  const { id = "" } = useParams();
  const outil = (kind: string) => outils.find((o) => o.kind === kind && o.enabled && o.root_recording_id) ?? null;
  const v1 = [outil("message_board"), outil("todoset")].filter((o): o is OutilProjet => o !== null);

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
        {lectureSeule && <span className={`${pastille} bg-humus-100 text-humus-700`}>Lecture seule</span>}
        {archive && <span className={`${pastille} bg-loam-100 text-loam-700`}>Archivé</span>}
        {children}
      </div>
      <nav aria-label="Outils du projet" className="-mx-1 flex flex-wrap gap-1 border-b border-loam-900/10">
        <Link to={`/projets/${id}`} className={`${onglet} border-transparent text-loam-600 hover:text-brand-800`}>
          Accueil du projet
        </Link>
        <Link to={`/projets/${id}/activite`} className={`${onglet} border-transparent text-loam-600 hover:text-brand-800`}>
          Activité
        </Link>
        {v1.map((o) => (
          <Link key={o.id} to={`/projets/${id}/${o.kind === "todoset" ? "taches" : "messages"}`} className={`${onglet} border-transparent text-loam-600 hover:text-brand-800`}>
            {o.name}
          </Link>
        ))}
        <span aria-current="page" className={`${onglet} border-brand-600 text-brand-800`}>
          {nomDocuments}
        </span>
      </nav>
    </header>
  );
}
