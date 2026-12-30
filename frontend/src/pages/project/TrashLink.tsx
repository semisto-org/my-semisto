import { Link } from "react-router";

// État « introuvable » d'un élément du projet : il est peut-être à la corbeille (ou son
// outil est éteint). On propose un retour utile dans l'app, jamais la v1.
export function TrashLink({ projetId: projectId, classe }: { projetId: number; classe: string }) {
  return (
    <p className="m-0 text-encre-douce">
      Un élément supprimé se retrouve dans{" "}
      <Link to={`/projects/${projectId}/trash`} className={classe}>
        la corbeille du projet
      </Link>
      .
    </p>
  );
}
