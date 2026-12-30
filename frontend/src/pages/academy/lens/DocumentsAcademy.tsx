import { useEffect, useRef } from "react";
import { useParams } from "react-router";
import { useDocumentsAcademy, useTrainerFolder, type DocumentsAcademy as Data } from "../../../api/academyLens";
import { Documents } from "../../project/Documents";
import { button as buttonClass, card as cardClass, ChromeLens, AppLink } from "./Chrome";

// Academy › Documents, d'après l'écran v1 `/academio/documents` : le coffre Docs
// et fichiers du projet « maison » du pôle Academy, sous le chrome d'Academy.
// Ce n'est pas une copie : c'est l'onglet Documents du projet v2, monté ici
// (mêmes dossiers, tris, filtre, « + Nouveau » v1), ses dossiers restant dans
// la lentille (`/academy/documents/:dossierId`), et les gestes qui quittent la
// liste (nouveau document, fichiers, lien cloud, dossier) y reviennent
// (`?return_to=academy`). Sans projet, sans coffre ou sans accès, la page dit
// lequel, comme la v1. Comme la v1, quelqu'un qui peut écrire dans le projet
// fait naître le dossier « Espace formateur » en ouvrant l'onglet : le coffre
// ne s'affiche qu'une fois ce dossier là (un échec ne le retient pas).

export function DocumentsAcademy() {
  const { folderId } = useParams();
  return (
    <ChromeLens<Data>
      onglet="documents"
      fil={[{ libelle: "Documents" }]}
      query={useDocumentsAcademy}
      load="Chargement des documents…"
      echec="Impossible de charger les documents."
      actions={(d) =>
        d.projet && d.racine_id ? (
          <AppLink url={`/app/projects/${d.projet.id}/documents${folderId ? `/${folderId}` : ""}`} className={`${buttonClass} border border-encre/20 text-encre`}>
            Ouvrir dans le projet
          </AppLink>
        ) : null
      }
    >
      {(d) =>
        d.absence || !d.projet ? (
          <div className={`${cardClass} p-6`}>
            <h2 className="m-0 text-xl font-black text-encre [overflow-wrap:anywhere]">{d.absence?.titre}</h2>
            {d.absence && <p className="mb-0 mt-2 text-encre-douce">{d.absence.texte}</p>}
          </div>
        ) : (
          <PoleVault d={d} projetId={d.projet.id} />
        )
      }
    </ChromeLens>
  );
}

function PoleVault({ d, projetId: projectId }: { d: Data; projetId: number }) {
  const create = useTrainerFolder();
  const launched = useRef(false);
  const toCreate = d.peut_ecrire && d.racine_id !== null && d.dossier_formateurs_id === null;
  useEffect(() => {
    if (!toCreate || launched.current) return;
    launched.current = true;
    create.mutate();
  }, [toCreate, create]);

  if (toCreate && !create.isError && !create.isSuccess) {
    return (
      <p role="status" className="m-0 text-encre-douce">
        Chargement des documents…
      </p>
    );
  }
  return (
    <Documents
      projetId={projectId}
      base="/academy/documents"
      enTete={null}
      avis={(id) =>
        id === d.dossier_formateurs_id ? (
          <p className="m-0 rounded-lg border border-encre/10 bg-fond-vide px-4 py-3 text-sm text-encre-douce">{d.avis_formateurs}</p>
        ) : null
      }
    />
  );
}
