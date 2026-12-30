import type { ReactNode, RefObject } from "react";
import { ProjectTabs } from "./ProjectTabs";
import { useParams } from "react-router";
import { Breadcrumb } from "../../ui/Navigation";
import type { ProjectTool } from "../../api/documents";

// L'en-tête de l'onglet Documents : retour aux projets, nom du projet, ses
// pastilles d'état et les onglets du projet : « Accueil du projet », puis
// Messages et Tâches (leurs onglets React), qui prennent le nom de l'outil
// (renommable en v1) et n'existent que si le projet a l'outil.


const badgeClass = "rounded-full px-2.5 py-0.5 text-pastille font-bold";

export function HeaderDocuments({
  nom: displayName,
  outils: tools,
  documentName,
  singleReading,
  archive,
  titre: title,
  children,
}: {
  nom: string | null;
  outils: ProjectTool[];
  documentName: string;
  singleReading: boolean;
  archive: boolean;
  titre: RefObject<HTMLHeadingElement | null>;
  children?: ReactNode;
}) {
  const { id = "" } = useParams();
  const name = (kind: string, defaultValue: string) => {
    const o = tools.find((x) => x.kind === kind && x.enabled && x.root_recording_id);
    return o ? o.name || defaultValue : false;
  };

  return (
    <header className="flex flex-col gap-3">
      <Breadcrumb items={[{ libelle: "Projets", to: "/projects" }, ...(displayName ? [{ libelle: displayName, to: `/projects/${id}` }] : [])]} />
      <div className="flex flex-wrap items-center gap-3">
        <h1
          ref={title}
          tabIndex={-1}
          className="m-0 min-w-0 text-[clamp(2rem,6vw,2.75rem)] font-black leading-[1.08] tracking-[-.02em] text-encre [overflow-wrap:anywhere] focus:outline-none"
        >
          {displayName ?? "Projet"}
        </h1>
        {singleReading && <span className={`${badgeClass} bg-tuile-ble text-ton-attention`}>Lecture seule</span>}
        {archive && <span className={`${badgeClass} bg-encre/7 text-encre-douce`}>Archivé</span>}
        {children}
      </div>
      <ProjectTabs
        projetId={Number(id)}
        courant="documents"
        known={{ messages: name("message_board", "Messages"), taches: name("todoset", "Tâches"), documents: documentName }}
      />
    </header>
  );
}
