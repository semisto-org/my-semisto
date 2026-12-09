import { useEffect, useRef } from "react";
import { Link, useParams, useSearchParams } from "react-router";
import { ApiError } from "../../api/client";
import { useEssentielDUnProjet } from "../../api/essentiel";
import { useAnnouncer } from "../../lib/announce";
import { Echec, echecInitial } from "../../ui/Echec";
import { ContenuEssentiel } from "../essentiel/ContenuEssentiel";
import { EnTeteActivite } from "./Activite";

// L'onglet « Activité » d'un projet, d'après l'essentiel v1
// (projects/activity#show) : ce qui compte d'une période (7, 14 ou 30 jours),
// borné au projet. Le fil complet est derrière « Voir tout le fil »
// (`/projets/:id/activite/fil`). Lecture seulement.
export function EssentielDuProjet() {
  const { id } = useParams();
  const projetId = Number(id);
  const valide = Number.isInteger(projetId) && projetId > 0;
  const [params] = useSearchParams();
  const periode = params.get("period") ?? "";
  const requete = useEssentielDUnProjet(projetId, periode);
  const donnees = requete.data;
  const titre = useRef<HTMLHeadingElement>(null);
  const [annonce, annoncer] = useAnnouncer();

  const vu = useRef<string | null>(null);
  useEffect(() => {
    if (!donnees || requete.isFetching) return;
    if (vu.current === null) {
      vu.current = periode;
      return;
    }
    if (vu.current === periode) return;
    vu.current = periode;
    annoncer(
      donnees.vide
        ? `Rien de marquant sur ${donnees.periode} jours.`
        : `${donnees.periode} jours : ${donnees.compteurs.messages} messages, ${donnees.compteurs.evenements} événements, ${donnees.compteurs.taches} tâches terminées, ${donnees.compteurs.heures_label} prestées.`,
    );
  }, [donnees, requete.isFetching, periode, annoncer]);

  // 403 ou 404 : rien à réessayer, le projet est fermé ou n'existe pas.
  const introuvable = !valide || (!donnees && requete.error instanceof ApiError && [403, 404].includes(requete.error.status));
  const base = `/projets/${projetId}/activite`;

  return (
    <div className="flex max-w-[1120px] flex-col gap-6 pb-10">
      <EnTeteActivite premiere={donnees} titre={titre} />

      {introuvable ? (
        <p className="m-0 text-loam-700">
          Ce projet est introuvable, ou tu n'as pas accès à son activité.{" "}
          <Link to="/projets" className="font-bold text-brand-700 underline focus-visible:outline-2 focus-visible:outline-brand-600">
            Voir les projets
          </Link>
        </p>
      ) : echecInitial(requete) ? (
        <Echec quoi="l'essentiel" requete={requete} testId="essentiel-echec" />
      ) : !donnees ? (
        <p role="status" className="text-loam-500">
          Chargement de l'essentiel…
        </p>
      ) : (
        <ContenuEssentiel donnees={donnees} avecProjets={false} lienPeriode={(jours) => `${base}?period=${jours}`} lienFil={`${base}/fil`} />
      )}
      <p role="status" className="sr-only">
        {annonce}
      </p>
    </div>
  );
}
