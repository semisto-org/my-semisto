import type { ReactNode, RefObject } from "react";
import { OngletsDuProjet } from "./OngletsDuProjet";
import { useParams } from "react-router";
import { Breadcrumb } from "../../ui/Navigation";
import type { OutilProjet } from "../../api/documents";

// L'en-tête de l'onglet Documents : retour aux projets, nom du projet, ses
// pastilles d'état et les onglets du projet : « Accueil du projet », puis
// Messages et Tâches (leurs onglets React), qui prennent le nom de l'outil
// (renommable en v1) et n'existent que si le projet a l'outil.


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
  const nommer = (kind: string, defaut: string) => {
    const o = outils.find((x) => x.kind === kind && x.enabled && x.root_recording_id);
    return o ? o.name || defaut : false;
  };

  return (
    <header className="flex flex-col gap-3">
      <Breadcrumb items={[{ libelle: "Projets", to: "/projects" }, ...(nom ? [{ libelle: nom, to: `/projects/${id}` }] : [])]} />
      <div className="flex flex-wrap items-center gap-3">
        <h1
          ref={titre}
          tabIndex={-1}
          className="m-0 min-w-0 text-[clamp(2rem,6vw,2.75rem)] font-black leading-[1.08] tracking-[-.02em] text-encre [overflow-wrap:anywhere] focus:outline-none"
        >
          {nom ?? "Projet"}
        </h1>
        {lectureSeule && <span className={`${pastille} bg-tuile-ble text-ton-attention`}>Lecture seule</span>}
        {archive && <span className={`${pastille} bg-encre/7 text-encre-douce`}>Archivé</span>}
        {children}
      </div>
      <OngletsDuProjet
        projetId={Number(id)}
        courant="documents"
        connus={{ messages: nommer("message_board", "Messages"), taches: nommer("todoset", "Tâches"), documents: nomDocuments }}
      />
    </header>
  );
}
