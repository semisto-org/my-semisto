import { useEffect, useRef } from "react";
import { useSearchParams } from "react-router";
import { useHubEssentials } from "../api/essentials";
import { useAnnouncer } from "../lib/announce";
import { Failure, initialFailure } from "../ui/Failure";
import { SearchableList, type Option } from "../ui/SearchableList";
import { Breadcrumb } from "../ui/Navigation";
import { EssentialContent } from "./essentials/EssentialContent";

// « L'essentiel » du hub, d'après l'écran v1 « Activité » (activity#index) :
// ce qui compte d'une période (7, 14 ou 30 jours) pour quelqu'un qui revient de
// vacances, dans les projets du hub que je peux lire. Deux filtres, comme en v1 :
// « Voir [tous les projets] par [tout le monde] », et la période. Ils vivent
// dans l'URL, donc un lien se partage. Lecture seulement. Le fil complet est
// derrière « Voir tout le fil ».

const ALL = { valeur: "", libelle: "Tous les projets" };
const EVERYONE = { valeur: "", libelle: "Tout le monde" };

export function Essentials() {
  const [params, setParams] = useSearchParams();
  const period = params.get("period") ?? "";
  const project = params.get("project_id") ?? "";
  const person = params.get("person_id") ?? "";
  const query = useHubEssentials({ periode: period, projet: project, personne: person });
  const data = query.data;
  const title = useRef<HTMLHeadingElement>(null);
  const [announcement, announce] = useAnnouncer();

  const settle = (key: string, value: string | null) =>
    setParams(
      (prev) => {
        const next = new URLSearchParams(prev);
        if (value) next.set(key, value);
        else next.delete(key);
        return next;
      },
      { replace: true },
    );

  // Les choix des filtres : ceux du serveur (projets que je lis, membres du hub).
  const projects: Option[] = [ALL, ...(data?.projets ?? []).map((p) => ({ valeur: String(p.id), libelle: p.name }))];
  const people: Option[] = [EVERYONE, ...(data?.personnes ?? []).map((p) => ({ valeur: String(p.id), libelle: p.name }))];
  const filter = project !== "" || person !== "";

  // Le résultat d'un changement de période ou de filtre se dit à voix haute.
  const seen = useRef<string | null>(null);
  useEffect(() => {
    if (!data || query.isFetching) return;
    const key = `${period}|${project}|${person}`;
    if (seen.current === null) {
      seen.current = key;
      return;
    }
    if (seen.current === key) return;
    seen.current = key;
    announce(
      data.vide
        ? `Rien de marquant sur ${data.periode} jours.`
        : `${data.periode} jours : ${data.compteurs.messages} messages, ${data.compteurs.evenements} événements, ${data.compteurs.taches} tâches terminées, ${data.compteurs.heures_label} prestées.`,
    );
  }, [data, query.isFetching, period, project, person, announce]);

  const keep = (extra: Record<string, string>) => {
    const q = new URLSearchParams(extra);
    if (project) q.set("project_id", project);
    if (person) q.set("person_id", person);
    const s = q.toString();
    return s ? `?${s}` : "";
  };

  const clear = () => {
    setParams(period ? new URLSearchParams({ period: period }) : new URLSearchParams(), { replace: true });
    title.current?.focus();
  };

  return (
    <div className="flex max-w-[1120px] flex-col gap-6 pb-10">
      <Breadcrumb items={[{ libelle: "Essentiel" }]} />
      <header className="flex flex-col gap-3">
        <h1 ref={title} tabIndex={-1} className="m-0 text-[clamp(2rem,6vw,2.9rem)] font-black leading-tight text-encre focus:outline-none">
          Activité
        </h1>
        <p className="m-0 text-sm text-texte-discret">L'essentiel de la période : ce qui a été publié, ce qui a eu lieu, ce qui est terminé, les heures prestées.</p>
        <form role="search" aria-label="Filtrer l'essentiel" onSubmit={(e) => e.preventDefault()} className="flex flex-wrap items-end gap-3">
          <div className="flex min-w-52 flex-1 flex-col gap-1 sm:max-w-xs">
            <SearchableList
              etiquette="Projet"
              visibleLabel="text-sm font-bold text-encre-douce"
              options={projects}
              valeur={project}
              onChoose={(v) => settle("project_id", v || null)}
              testId="essentiel-projet"
            />
          </div>
          <div className="flex min-w-52 flex-1 flex-col gap-1 sm:max-w-xs">
            <SearchableList
              etiquette="Personne"
              visibleLabel="text-sm font-bold text-encre-douce"
              options={people}
              valeur={person}
              onChoose={(v) => settle("person_id", v || null)}
              testId="essentiel-personne"
            />
          </div>
          {filter && (
            <button
              type="button"
              onClick={clear}
              className="inline-flex min-h-11 items-center rounded-lg px-3 text-[15px] font-bold text-prune underline focus-visible:outline-2 focus-visible:outline-prune"
            >
              Retirer les filtres
            </button>
          )}
        </form>
      </header>

      {initialFailure(query) ? (
        <Failure quoi="l'essentiel" query={query} testId="essentiel-echec" />
      ) : !data ? (
        <p role="status" className="text-texte-discret">
          Chargement de l'essentiel…
        </p>
      ) : (
        <EssentialContent
          data={data}
          withProjects
          periodLink={(days) => keep({ period: String(days) })}
          threadLink={`/activity/feed${keep({})}`}
        />
      )}
      <p role="status" className="sr-only">
        {announcement}
      </p>
    </div>
  );
}
