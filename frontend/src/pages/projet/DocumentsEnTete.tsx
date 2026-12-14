import type { ReactNode, RefObject } from "react";
import { Link, useParams } from "react-router";
import { Breadcrumb } from "../../ui/Navigation";
import type { OutilProjet } from "../../api/documents";

// L'en-tête de l'onglet Documents : retour aux projets, nom du projet, ses
// pastilles d'état et les onglets du projet : « Accueil du projet », puis
// Messages et Tâches (leurs onglets React), qui prennent le nom de l'outil
// (renommable en v1) et n'existent que si le projet a l'outil.

const onglet =
  "-mb-px inline-flex min-h-11 items-center border-b-[3px] px-0 text-corps font-bold no-underline [overflow-wrap:anywhere] focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune";

const pastille = "rounded-full px-2.5 py-0.5 text-pastille font-bold";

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
      <Breadcrumb items={[{ libelle: "Projets", to: "/projets" }, ...(nom ? [{ libelle: nom, to: `/projets/${id}` }] : [])]} />
      <div className="flex flex-wrap items-center gap-3">
        <h1
          ref={titre}
          tabIndex={-1}
          className="m-0 min-w-0 text-[clamp(2rem,6vw,2.75rem)] font-black leading-[1.08] tracking-[-.02em] text-encre [overflow-wrap:anywhere] focus:outline-none"
        >
          {nom ?? "Projet"}
        </h1>
        {lectureSeule && <span className={`${pastille} bg-tuile-ble text-ton-attention`}>Lecture seule</span>}
        {archive && <span className={`${pastille} bg-tuile-lavande text-encre-douce`}>Archivé</span>}
        {children}
      </div>
      <nav aria-label="Outils du projet" className="mt-2 flex flex-wrap items-end gap-x-7 border-b border-encre/12">
        <Link to={`/projets/${id}`} className={`${onglet} border-transparent text-texte-discret hover:text-encre`}>
          Accueil du projet
        </Link>
        <Link to={`/projets/${id}/activite`} className={`${onglet} border-transparent text-texte-discret hover:text-encre`}>
          Activité
        </Link>
        {v1.map((o) => (
          <Link key={o.id} to={`/projets/${id}/${o.kind === "todoset" ? "taches" : "messages"}`} className={`${onglet} border-transparent text-texte-discret hover:text-encre`}>
            {o.name || (o.kind === "todoset" ? "Tâches" : "Messages")}
          </Link>
        ))}
        <span aria-current="page" className={`${onglet} border-prune text-encre`}>
          {nomDocuments}
        </span>
      </nav>
    </header>
  );
}
