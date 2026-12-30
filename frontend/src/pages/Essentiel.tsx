import { useEffect, useRef } from "react";
import { useSearchParams } from "react-router";
import { useEssentielDuHub } from "../api/essentiel";
import { useAnnouncer } from "../lib/announce";
import { Echec, echecInitial } from "../ui/Echec";
import { ListeCherchable, type Option } from "../ui/ListeCherchable";
import { Breadcrumb } from "../ui/Navigation";
import { ContenuEssentiel } from "./essentiel/ContenuEssentiel";

// « L'essentiel » du hub, d'après l'écran v1 « Activité » (activity#index) :
// ce qui compte d'une période (7, 14 ou 30 jours) pour quelqu'un qui revient de
// vacances, dans les projets du hub que je peux lire. Deux filtres, comme en v1 :
// « Voir [tous les projets] par [tout le monde] », et la période. Ils vivent
// dans l'URL, donc un lien se partage. Lecture seulement. Le fil complet est
// derrière « Voir tout le fil ».

const TOUS = { valeur: "", libelle: "Tous les projets" };
const TOUT_LE_MONDE = { valeur: "", libelle: "Tout le monde" };

export function Essentiel() {
  const [params, setParams] = useSearchParams();
  const periode = params.get("period") ?? "";
  const projet = params.get("project_id") ?? "";
  const personne = params.get("person_id") ?? "";
  const requete = useEssentielDuHub({ periode, projet, personne });
  const donnees = requete.data;
  const titre = useRef<HTMLHeadingElement>(null);
  const [annonce, annoncer] = useAnnouncer();

  const regler = (cle: string, valeur: string | null) =>
    setParams(
      (prev) => {
        const suivant = new URLSearchParams(prev);
        if (valeur) suivant.set(cle, valeur);
        else suivant.delete(cle);
        return suivant;
      },
      { replace: true },
    );

  // Les choix des filtres : ceux du serveur (projets que je lis, membres du hub).
  const projets: Option[] = [TOUS, ...(donnees?.projets ?? []).map((p) => ({ valeur: String(p.id), libelle: p.name }))];
  const personnes: Option[] = [TOUT_LE_MONDE, ...(donnees?.personnes ?? []).map((p) => ({ valeur: String(p.id), libelle: p.name }))];
  const filtre = projet !== "" || personne !== "";

  // Le résultat d'un changement de période ou de filtre se dit à voix haute.
  const vu = useRef<string | null>(null);
  useEffect(() => {
    if (!donnees || requete.isFetching) return;
    const cle = `${periode}|${projet}|${personne}`;
    if (vu.current === null) {
      vu.current = cle;
      return;
    }
    if (vu.current === cle) return;
    vu.current = cle;
    annoncer(
      donnees.vide
        ? `Rien de marquant sur ${donnees.periode} jours.`
        : `${donnees.periode} jours : ${donnees.compteurs.messages} messages, ${donnees.compteurs.evenements} événements, ${donnees.compteurs.taches} tâches terminées, ${donnees.compteurs.heures_label} prestées.`,
    );
  }, [donnees, requete.isFetching, periode, projet, personne, annoncer]);

  const garder = (extra: Record<string, string>) => {
    const q = new URLSearchParams(extra);
    if (projet) q.set("project_id", projet);
    if (personne) q.set("person_id", personne);
    const s = q.toString();
    return s ? `?${s}` : "";
  };

  const effacer = () => {
    setParams(periode ? new URLSearchParams({ period: periode }) : new URLSearchParams(), { replace: true });
    titre.current?.focus();
  };

  return (
    <div className="flex max-w-[1120px] flex-col gap-6 pb-10">
      <Breadcrumb items={[{ libelle: "Essentiel" }]} />
      <header className="flex flex-col gap-3">
        <h1 ref={titre} tabIndex={-1} className="m-0 text-[clamp(2rem,6vw,2.9rem)] font-black leading-tight text-encre focus:outline-none">
          Activité
        </h1>
        <p className="m-0 text-sm text-texte-discret">L'essentiel de la période : ce qui a été publié, ce qui a eu lieu, ce qui est terminé, les heures prestées.</p>
        <form role="search" aria-label="Filtrer l'essentiel" onSubmit={(e) => e.preventDefault()} className="flex flex-wrap items-end gap-3">
          <div className="flex min-w-52 flex-1 flex-col gap-1 sm:max-w-xs">
            <ListeCherchable
              etiquette="Projet"
              etiquetteVisible="text-sm font-bold text-encre-douce"
              options={projets}
              valeur={projet}
              onChoisir={(v) => regler("project_id", v || null)}
              testId="essentiel-projet"
            />
          </div>
          <div className="flex min-w-52 flex-1 flex-col gap-1 sm:max-w-xs">
            <ListeCherchable
              etiquette="Personne"
              etiquetteVisible="text-sm font-bold text-encre-douce"
              options={personnes}
              valeur={personne}
              onChoisir={(v) => regler("person_id", v || null)}
              testId="essentiel-personne"
            />
          </div>
          {filtre && (
            <button
              type="button"
              onClick={effacer}
              className="inline-flex min-h-11 items-center rounded-lg px-3 text-[15px] font-bold text-prune underline focus-visible:outline-2 focus-visible:outline-prune"
            >
              Retirer les filtres
            </button>
          )}
        </form>
      </header>

      {echecInitial(requete) ? (
        <Echec quoi="l'essentiel" requete={requete} testId="essentiel-echec" />
      ) : !donnees ? (
        <p role="status" className="text-texte-discret">
          Chargement de l'essentiel…
        </p>
      ) : (
        <ContenuEssentiel
          donnees={donnees}
          avecProjets
          lienPeriode={(jours) => garder({ period: String(jours) })}
          lienFil={`/activity/feed${garder({})}`}
        />
      )}
      <p role="status" className="sr-only">
        {annonce}
      </p>
    </div>
  );
}
