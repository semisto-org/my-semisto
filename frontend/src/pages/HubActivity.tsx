import { useEffect, useMemo, useRef, useState } from "react";
import { useSearchParams } from "react-router";
import { useHubActivity, type HubActivity as Data } from "../api/hubActivity";
import { useAnnouncer } from "../lib/announce";
import { Failure, initialFailure } from "../ui/Failure";
import { SearchableList, type Option } from "../ui/SearchableList";
import { Breadcrumb } from "../ui/Navigation";
import { DayThread, reattach } from "./project/activityFeed";

// Le fil d'activité du hub, d'après l'écran v1 « Activité » (activity#feed et
// #page) : tout ce qui bouge dans les projets que je peux lire, jour par jour,
// rangé par projet. Trois filtres, comme en v1 : « Voir [tous les projets] par
// [tout le monde] » et « Filtrer… » (titre de l'élément, nom du projet, nom de
// la personne). Ils vivent dans l'URL, donc un lien se partage. « Voir plus »
// ramène la tranche suivante par curseur. Lecture seulement : le fil ne montre
// à chacun que ce qu'il peut lire (un projet sur invitation dont on n'est pas
// membre n'y passe jamais, ni dans le fil ni dans les choix du filtre).

const fieldClass =
  "min-h-11 w-full rounded-lg border border-filet-champ bg-white px-3 text-[15px] focus-visible:outline-2 focus-visible:outline-prune";

export function HubActivity() {
  const [params, setParams] = useSearchParams();
  const project = params.get("project_id") ?? "";
  const person = params.get("person_id") ?? "";
  const q = params.get("q") ?? "";
  const query = useHubActivity({ projet: project, personne: person, q });
  const title = useRef<HTMLHeadingElement>(null);
  const [announcement, announce] = useAnnouncer();

  // Le texte se tape librement ; l'URL (donc la requête) le suit après une
  // courte pause, pour ne pas interroger le serveur à chaque lettre.
  const [input, setInput] = useState(q);
  useEffect(() => setInput((s) => (s.trim() === q.trim() ? s : q)), [q]);
  useEffect(() => {
    if (input.trim() === q.trim()) return;
    const t = window.setTimeout(() => settle("q", input.trim() || null), 350);
    return () => window.clearTimeout(t);
   
  }, [input]);

  const settle = (key: string, value: string | null) => {
    setParams(
      (prev) => {
        const next = new URLSearchParams(prev);
        if (value) next.set(key, value);
        else next.delete(key);
        return next;
      },
      { replace: true },
    );
  };

  const pages = query.data?.pages ?? [];
  const first: Data | undefined = pages[0];
  // Les choix des filtres viennent de la première tranche ; pendant qu'un
  // filtre recharge, on garde ceux d'avant pour que la liste ne disparaisse pas.
  const choice = useRef<{ projets: Option[]; personnes: Option[] }>({
    projets: [{ valeur: "", libelle: "Tous les projets" }],
    personnes: [{ valeur: "", libelle: "Tout le monde" }],
  });
  if (first) {
    choice.current = {
      projets: [{ valeur: "", libelle: "Tous les projets" }, ...first.projets.map((p) => ({ valeur: String(p.id), libelle: p.name }))],
      personnes: [{ valeur: "", libelle: "Tout le monde" }, ...first.personnes.map((p) => ({ valeur: String(p.id), libelle: p.name }))],
    };
  }
  const days = useMemo(() => reattach(pages.flatMap((p) => p.jours)), [pages]);
  const essentialLink = (() => {
    const continuation = new URLSearchParams();
    if (project) continuation.set("project_id", project);
    if (person) continuation.set("person_id", person);
    const queryUrl = continuation.toString();
    return queryUrl ? `/activity?${queryUrl}` : "/activity";
  })();
  const filter = project !== "" || person !== "" || q.trim() !== "";

  // Le résultat d'un filtre se dit à voix haute.
  const seen = useRef<string | null>(null);
  useEffect(() => {
    if (!first || query.isFetching) return;
    const key = `${project}|${person}|${q}`;
    if (seen.current === null) {
      seen.current = key;
      return;
    }
    if (seen.current === key) return;
    seen.current = key;
    announce(days.length === 0 ? "Aucune activité pour ces filtres." : `${days.length} journée${days.length > 1 ? "s" : ""} d'activité affichée${days.length > 1 ? "s" : ""}.`);
  }, [first, query.isFetching, project, person, q, days.length, announce]);

  const clear = () => {
    setInput("");
    setParams(new URLSearchParams(), { replace: true });
    title.current?.focus();
  };

  return (
    <div className="flex max-w-[1120px] flex-col gap-6 pb-10">
      <Breadcrumb items={[{ libelle: "Essentiel", to: essentialLink }, { libelle: "Fil d'activité" }]} />
      <header className="flex flex-col gap-3">
        <h1
          ref={title}
          tabIndex={-1}
          className="m-0 text-[clamp(2rem,6vw,2.9rem)] font-black leading-tight text-encre focus:outline-none"
        >
          Activité
        </h1>
        <p className="m-0 text-sm text-texte-discret">Tout ce qui bouge dans les projets du hub que tu peux lire, jour par jour.</p>
        <form role="search" aria-label="Filtrer l'activité" onSubmit={(e) => e.preventDefault()} className="flex flex-wrap items-end gap-3">
          <div className="flex min-w-52 flex-1 flex-col gap-1 sm:max-w-xs">
            <SearchableList
              etiquette="Projet"
              visibleLabel="text-sm font-bold text-encre-douce"
              options={choice.current.projets}
              valeur={project}
              onChoose={(v) => settle("project_id", v || null)}
              testId="activite-projet"
            />
          </div>
          <div className="flex min-w-52 flex-1 flex-col gap-1 sm:max-w-xs">
            <SearchableList
              etiquette="Personne"
              visibleLabel="text-sm font-bold text-encre-douce"
              options={choice.current.personnes}
              valeur={person}
              onChoose={(v) => settle("person_id", v || null)}
              testId="activite-personne"
            />
          </div>
          <div className="flex min-w-52 flex-1 flex-col gap-1 sm:max-w-xs">
            <label htmlFor="activite-texte" className="text-sm font-bold text-encre-douce">
              Filtrer…
            </label>
            <input
              id="activite-texte"
              type="search"
              value={input}
              onChange={(e) => setInput(e.target.value)}
              placeholder="Un titre, un projet, une personne"
              aria-describedby="activite-texte-aide"
              className={fieldClass}
            />
          </div>
          {filter && (
            <button
              type="button"
              onClick={clear}
              className="inline-flex min-h-11 items-center rounded-lg px-3 text-[15px] font-bold text-prune underline focus-visible:outline-2 focus-visible:outline-prune"
            >
              Effacer les filtres
            </button>
          )}
        </form>
        <p id="activite-texte-aide" className="m-0 text-xs text-texte-discret">
          Le filtre cherche dans les titres, les noms de projet et les personnes, pas dans le corps des messages (pour cela, la recherche).
        </p>
      </header>

      {initialFailure(query) && !first ? (
        <Failure quoi="l'activité" query={query} testId="activite-echec" />
      ) : query.isPending ? (
        <p role="status" className="text-texte-discret">
          Chargement de l'activité…
        </p>
      ) : (
        <DayThread
          etiquette="Activité du hub"
          vide={
            filter
              ? { titre: "Aucune activité pour ces filtres", texte: "Essaie un autre projet, une autre personne, ou efface les filtres." }
              : { titre: "Rien n'a encore bougé ici", texte: "Dès que quelqu'un écrira un message, cochera une tâche ou déposera un fichier dans un projet, le fil le racontera ici, jour par jour." }
          }
          jours={days}
          suite={query.hasNextPage}
          inProgress={query.isFetchingNextPage}
          echec={query.isFetchNextPageError}
          seeMore={() => query.fetchNextPage().then((r) => (r.isFetchNextPageError ? null : reattach((r.data?.pages ?? []).flatMap((p) => p.jours)).length))}
        />
      )}
      <p role="status" className="sr-only">
        {announcement}
      </p>
    </div>
  );
}
