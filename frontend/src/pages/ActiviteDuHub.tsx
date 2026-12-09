import { useEffect, useMemo, useRef, useState } from "react";
import { Link, useSearchParams } from "react-router";
import { useActiviteDuHub, type ActiviteDuHub as Donnees } from "../api/hubActivity";
import { useAnnouncer } from "../lib/announce";
import { Echec, echecInitial } from "../ui/Echec";
import { ListeCherchable, type Option } from "../ui/ListeCherchable";
import { FilDeJours, recoller } from "./projet/filActivite";

// Le fil d'activité du hub, d'après l'écran v1 « Activité » (activity#feed et
// #page) : tout ce qui bouge dans les projets que je peux lire, jour par jour,
// rangé par projet. Trois filtres, comme en v1 : « Voir [tous les projets] par
// [tout le monde] » et « Filtrer… » (titre de l'élément, nom du projet, nom de
// la personne). Ils vivent dans l'URL, donc un lien se partage. « Voir plus »
// ramène la tranche suivante par curseur. Lecture seulement : le fil ne montre
// à chacun que ce qu'il peut lire (un projet sur invitation dont on n'est pas
// membre n'y passe jamais, ni dans le fil ni dans les choix du filtre).

const champ =
  "min-h-11 w-full rounded-lg border border-loam-900/20 bg-white px-3 text-[15px] focus-visible:outline-2 focus-visible:outline-brand-600";

export function ActiviteDuHub() {
  const [params, setParams] = useSearchParams();
  const projet = params.get("project_id") ?? "";
  const personne = params.get("person_id") ?? "";
  const q = params.get("q") ?? "";
  const requete = useActiviteDuHub({ projet, personne, q });
  const titre = useRef<HTMLHeadingElement>(null);
  const [annonce, annoncer] = useAnnouncer();

  // Le texte se tape librement ; l'URL (donc la requête) le suit après une
  // courte pause, pour ne pas interroger le serveur à chaque lettre.
  const [saisie, setSaisie] = useState(q);
  useEffect(() => setSaisie((s) => (s.trim() === q.trim() ? s : q)), [q]);
  useEffect(() => {
    if (saisie.trim() === q.trim()) return;
    const t = window.setTimeout(() => regler("q", saisie.trim() || null), 350);
    return () => window.clearTimeout(t);
   
  }, [saisie]);

  const regler = (cle: string, valeur: string | null) => {
    setParams(
      (prev) => {
        const suivant = new URLSearchParams(prev);
        if (valeur) suivant.set(cle, valeur);
        else suivant.delete(cle);
        return suivant;
      },
      { replace: true },
    );
  };

  const pages = requete.data?.pages ?? [];
  const premiere: Donnees | undefined = pages[0];
  // Les choix des filtres viennent de la première tranche ; pendant qu'un
  // filtre recharge, on garde ceux d'avant pour que la liste ne disparaisse pas.
  const choix = useRef<{ projets: Option[]; personnes: Option[] }>({
    projets: [{ valeur: "", libelle: "Tous les projets" }],
    personnes: [{ valeur: "", libelle: "Tout le monde" }],
  });
  if (premiere) {
    choix.current = {
      projets: [{ valeur: "", libelle: "Tous les projets" }, ...premiere.projets.map((p) => ({ valeur: String(p.id), libelle: p.name }))],
      personnes: [{ valeur: "", libelle: "Tout le monde" }, ...premiere.personnes.map((p) => ({ valeur: String(p.id), libelle: p.name }))],
    };
  }
  const jours = useMemo(() => recoller(pages.flatMap((p) => p.jours)), [pages]);
  const lienEssentiel = (() => {
    const suite = new URLSearchParams();
    if (projet) suite.set("project_id", projet);
    if (personne) suite.set("person_id", personne);
    const requeteUrl = suite.toString();
    return requeteUrl ? `/activity?${requeteUrl}` : "/activity";
  })();
  const filtre = projet !== "" || personne !== "" || q.trim() !== "";

  // Le résultat d'un filtre se dit à voix haute.
  const vu = useRef<string | null>(null);
  useEffect(() => {
    if (!premiere || requete.isFetching) return;
    const cle = `${projet}|${personne}|${q}`;
    if (vu.current === null) {
      vu.current = cle;
      return;
    }
    if (vu.current === cle) return;
    vu.current = cle;
    annoncer(jours.length === 0 ? "Aucune activité pour ces filtres." : `${jours.length} journée${jours.length > 1 ? "s" : ""} d'activité affichée${jours.length > 1 ? "s" : ""}.`);
  }, [premiere, requete.isFetching, projet, personne, q, jours.length, annoncer]);

  const effacer = () => {
    setSaisie("");
    setParams(new URLSearchParams(), { replace: true });
    titre.current?.focus();
  };

  return (
    <div className="flex max-w-[1120px] flex-col gap-6 pb-10">
      <header className="flex flex-col gap-3">
        <h1
          ref={titre}
          tabIndex={-1}
          className="m-0 text-[clamp(2rem,6vw,2.9rem)] font-black leading-tight text-brand-600 focus:outline-none"
        >
          Activité
        </h1>
        <p className="m-0">
          <Link to={lienEssentiel} className="inline-flex min-h-11 items-center text-[15px] font-bold text-brand-700 underline focus-visible:outline-2 focus-visible:outline-brand-600">
            <span aria-hidden="true">←</span>&nbsp;L'essentiel
          </Link>
        </p>
        <p className="m-0 text-sm text-loam-600">Tout ce qui bouge dans les projets du hub que tu peux lire, jour par jour.</p>
        <form role="search" aria-label="Filtrer l'activité" onSubmit={(e) => e.preventDefault()} className="flex flex-wrap items-end gap-3">
          <div className="flex min-w-52 flex-1 flex-col gap-1 sm:max-w-xs">
            <ListeCherchable
              etiquette="Projet"
              etiquetteVisible="text-sm font-bold text-loam-700"
              options={choix.current.projets}
              valeur={projet}
              onChoisir={(v) => regler("project_id", v || null)}
              testId="activite-projet"
            />
          </div>
          <div className="flex min-w-52 flex-1 flex-col gap-1 sm:max-w-xs">
            <ListeCherchable
              etiquette="Personne"
              etiquetteVisible="text-sm font-bold text-loam-700"
              options={choix.current.personnes}
              valeur={personne}
              onChoisir={(v) => regler("person_id", v || null)}
              testId="activite-personne"
            />
          </div>
          <div className="flex min-w-52 flex-1 flex-col gap-1 sm:max-w-xs">
            <label htmlFor="activite-texte" className="text-sm font-bold text-loam-700">
              Filtrer…
            </label>
            <input
              id="activite-texte"
              type="search"
              value={saisie}
              onChange={(e) => setSaisie(e.target.value)}
              placeholder="Un titre, un projet, une personne"
              aria-describedby="activite-texte-aide"
              className={champ}
            />
          </div>
          {filtre && (
            <button
              type="button"
              onClick={effacer}
              className="inline-flex min-h-11 items-center rounded-lg px-3 text-[15px] font-bold text-brand-700 underline focus-visible:outline-2 focus-visible:outline-brand-600"
            >
              Effacer les filtres
            </button>
          )}
        </form>
        <p id="activite-texte-aide" className="m-0 text-xs text-loam-500">
          Le filtre cherche dans les titres, les noms de projet et les personnes, pas dans le corps des messages (pour cela, la recherche).
        </p>
      </header>

      {echecInitial(requete) && !premiere ? (
        <Echec quoi="l'activité" requete={requete} testId="activite-echec" />
      ) : requete.isPending ? (
        <p role="status" className="text-loam-500">
          Chargement de l'activité…
        </p>
      ) : (
        <FilDeJours
          etiquette="Activité du hub"
          vide={
            filtre
              ? { titre: "Aucune activité pour ces filtres", texte: "Essaie un autre projet, une autre personne, ou efface les filtres." }
              : { titre: "Rien n'a encore bougé ici", texte: "Dès que quelqu'un écrira un message, cochera une tâche ou déposera un fichier dans un projet, le fil le racontera ici, jour par jour." }
          }
          jours={jours}
          suite={requete.hasNextPage}
          enCours={requete.isFetchingNextPage}
          echec={requete.isFetchNextPageError}
          voirPlus={() => requete.fetchNextPage().then((r) => (r.isFetchNextPageError ? null : recoller((r.data?.pages ?? []).flatMap((p) => p.jours)).length))}
        />
      )}
      <p role="status" className="sr-only">
        {annonce}
      </p>
    </div>
  );
}
