import { useParams } from "react-router";
import { useDocumentsAcademy, type DocumentsAcademy as Donnees } from "../../../api/academyLentille";
import { Documents } from "../../projet/Documents";
import { bouton, carte, ChromeLentille, Lien, Maillon } from "./Chrome";

// Academy › Documents, d'après l'écran v1 `/academio/documents` : le coffre Docs
// et fichiers du projet « maison » du pôle Academy, sous le chrome d'Academy.
// Ce n'est pas une copie : c'est l'onglet Documents du projet v2, monté ici
// (mêmes dossiers, tris, filtre, « + Nouveau » v1), ses dossiers restant dans
// la lentille (`/academy/documents/:dossierId`). Sans projet, sans coffre ou
// sans accès, la page dit lequel, comme la v1.

export function DocumentsAcademy() {
  const { dossierId } = useParams();
  return (
    <ChromeLentille<Donnees>
      onglet="documents"
      rubrique={<Maillon courant>Documents</Maillon>}
      requete={useDocumentsAcademy}
      charger="Chargement des documents…"
      echec="Impossible de charger les documents."
      actions={(d) =>
        d.projet && d.racine_id ? (
          <Lien url={`/app/projets/${d.projet.id}/documents${dossierId ? `/${dossierId}` : ""}`} className={`${bouton} border border-loam-900/20 text-loam-900`}>
            Ouvrir dans le projet
          </Lien>
        ) : null
      }
    >
      {(d) =>
        d.absence || !d.projet ? (
          <div className={`${carte} p-6`}>
            <h2 className="m-0 text-xl font-black text-brand-800 [overflow-wrap:anywhere]">{d.absence?.titre}</h2>
            {d.absence && <p className="mb-0 mt-2 text-loam-700">{d.absence.texte}</p>}
          </div>
        ) : (
          <Documents
            projetId={d.projet.id}
            base="/academy/documents"
            enTete={null}
            avis={(id) =>
              id === d.dossier_formateurs_id ? (
                <p className="m-0 rounded-lg border border-loam-200 bg-loam-50 px-4 py-3 text-sm text-loam-700">{d.avis_formateurs}</p>
              ) : null
            }
          />
        )
      }
    </ChromeLentille>
  );
}
