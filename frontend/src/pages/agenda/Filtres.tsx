import { useEffect, useRef, useState, type FormEvent } from "react";
import type { Agenda as AgendaData, FiltresAgenda, FiltresChoix, ProjetFiltre } from "../../api/agenda";
import { ListeCherchable } from "../../ui/ListeCherchable";
import { Dialogue } from "../academy/carnet/Dialogue";

const bouton =
  "inline-flex min-h-11 items-center justify-center rounded-lg px-3 text-[15px] font-bold focus-visible:outline-2 focus-visible:outline-brand-600";

// « Voir l'agenda de… » : une liste avec recherche (les gens de mes hubs). Choisir quelqu'un remplace
// « Ce qui me concerne ».
export function ChoixDePersonne({ choix, valeur, surChoix }: { choix: FiltresChoix | undefined; valeur: string | null; surChoix: (id: string | null) => void }) {
  const options = [{ valeur: "", libelle: "Voir l'agenda de…" }, ...(choix?.personnes ?? []).map((p) => ({ valeur: String(p.id), libelle: p.name }))];
  return (
    <div className="w-60 max-w-full" data-testid="agenda-personne">
      <ListeCherchable etiquette="Voir l'agenda de" options={options} valeur={valeur ?? ""} onChoisir={(v) => surChoix(v || null)} />
    </div>
  );
}

// Le filtre texte : le titre contient. On valide à l'Entrée ou au bouton, comme en v1.
export function FiltreTexte({ valeur, surChoix }: { valeur: string | null; surChoix: (q: string | null) => void }) {
  // Le champ garde son nœud (donc le focus) à la validation ; il ne se resynchronise que si l'adresse change
  // d'ailleurs (« Tout afficher », retour arrière).
  const [texte, setTexte] = useState(valeur ?? "");
  useEffect(() => setTexte(valeur ?? ""), [valeur]);
  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    surChoix(texte.trim() || null);
  };
  return (
    <form role="search" aria-label="Filtrer l'agenda" onSubmit={envoyer} className="flex items-center gap-1">
      <input
        type="search"
        name="q"
        value={texte}
        onChange={(e) => setTexte(e.target.value)}
        maxLength={100}
        aria-label="Filtrer par titre"
        placeholder="Filtrer…"
        className="min-h-11 w-40 rounded-lg border border-loam-900/20 bg-white px-3 text-[15px] focus-visible:outline-2 focus-visible:outline-brand-600"
      />
      <button type="submit" className={`${bouton} border border-loam-900/20 bg-white text-loam-800`}>
        Filtrer
      </button>
    </form>
  );
}

// Les projets d'un filtre qu'on connaît : un identifiant inconnu (la sentinelle `projets=0` d'un filtre qui ne
// retient rien) ne compte pas.
export function projetsConnus(ids: number[], choix: FiltresChoix | undefined): number {
  if (!choix) return ids.length;
  const connus = new Set(choix.projets.map((p) => p.id));
  return ids.filter((i) => connus.has(i)).length;
}

const sansAccent = (t: string) => t.normalize("NFD").replace(/\p{Diacritic}/gu, "").toLowerCase();

// « N projets… » : la liste des projets, rangés par pôle, qu'on coche un à un ou par groupe.
export function ChoixDeProjets({
  choix,
  donnees,
  filtres,
  plusieursHubs,
  nomDuHub,
  surChoix,
}: {
  choix: FiltresChoix | undefined;
  donnees: AgendaData | undefined;
  filtres: FiltresAgenda;
  plusieursHubs: boolean;
  nomDuHub: (id: number) => string | null;
  surChoix: (projets: number[], favoris: boolean) => void;
}) {
  const [ouverte, setOuverte] = useState(false);
  const [recherche, setRecherche] = useState("");
  const declencheur = useRef<HTMLButtonElement>(null);
  const tous = choix?.projets ?? [];
  const explicite = filtres.projets.length > 0;
  const lesFavoris = tous.filter((p) => p.favori).map((p) => p.id);
  const affiches = explicite ? filtres.projets : filtres.favoris ? lesFavoris : tous.map((p) => p.id);
  const n = projetsConnus(affiches, choix);
  // « Tous » : on repart d'une liste explicite de tous les projets, pour en décocher un.
  const base = explicite ? filtres.projets : filtres.favoris ? lesFavoris : tous.map((p) => p.id);

  const fermer = () => {
    setOuverte(false);
    setRecherche("");
    window.setTimeout(() => declencheur.current?.focus(), 0);
  };
  const bascule = (id: number) => surChoix(base.includes(id) ? base.filter((i) => i !== id) : [...base, id], false);
  const groupe = (ids: number[]) => {
    const tousCoches = ids.every((i) => affiches.includes(i));
    surChoix(tousCoches ? base.filter((i) => !ids.includes(i)) : [...new Set([...base, ...ids])], false);
  };

  const actifs = tous.filter((p) => !p.archived);
  const archives = tous.filter((p) => p.archived);
  const ordre = (donnees?.poles ?? []).map((p) => p.key);
  const parPole = new Map<string, ProjetFiltre[]>();
  for (const p of actifs) parPole.set(p.pole, [...(parPole.get(p.pole) ?? []), p]);
  const cherche = sansAccent(recherche.trim());
  const garde = (liste: ProjetFiltre[]) => (cherche ? liste.filter((p) => sansAccent(p.name).includes(cherche)) : liste);
  const tousLesGroupes = [
    ...ordre.filter((k) => parPole.has(k)).map((k) => ({ cle: k, titre: donnees?.poles.find((p) => p.key === k)?.label ?? k, couleur: donnees?.poles.find((p) => p.key === k)?.color ?? null, projets: parPole.get(k)! })),
    ...(archives.length > 0 ? [{ cle: "archives", titre: "Projets archivés", couleur: null, projets: archives }] : []),
  ];
  // La recherche masque des lignes, jamais ne change la sélection.
  const groupes = tousLesGroupes.map((g) => ({ ...g, projets: garde(g.projets) })).filter((g) => g.projets.length > 0);

  return (
    <>
      <button
        ref={declencheur}
        type="button"
        onClick={() => setOuverte(true)}
        aria-haspopup="dialog"
        className="inline-flex min-h-11 items-center px-1 text-sm text-loam-600 underline decoration-loam-300 underline-offset-2 hover:text-loam-900"
      >
        {n} projet{n > 1 ? "s" : ""}…
      </button>
      {ouverte && (
        <Dialogue titre="Calendriers à afficher" onFermer={fermer}>
          <div className="flex flex-col gap-1" role="group" aria-label="Projets affichés">
            <label className="flex min-h-11 items-center gap-2 font-bold">
              <input
                type="radio"
                name="portee-projets"
                checked={!explicite && !filtres.favoris}
                onChange={() => surChoix([], false)}
                className="h-4 w-4"
              />
              Tous les projets
            </label>
            <label className="flex min-h-11 items-center gap-2 font-bold">
              <input type="radio" name="portee-projets" checked={filtres.favoris} onChange={() => surChoix([], true)} className="h-4 w-4" />
              Projets favoris
            </label>
            <label className="mt-1 flex flex-col gap-1 text-sm font-bold">
              Chercher un projet
              <input
                type="search"
                value={recherche}
                onChange={(e) => setRecherche(e.target.value)}
                maxLength={100}
                className="min-h-11 rounded-lg border border-loam-900/20 bg-white px-3 text-[15px] font-normal focus-visible:outline-2 focus-visible:outline-brand-600"
              />
            </label>
            {choix === undefined && <p className="m-0 text-sm text-loam-500">Chargement des projets…</p>}
            {choix !== undefined && groupes.length === 0 && (
              <p role="status" className="m-0 py-2 text-sm text-loam-500">
                Aucun projet
              </p>
            )}
            {groupes.map((g) => {
              const ids = g.projets.map((p) => p.id);
              const tousCoches = ids.every((i) => affiches.includes(i));
              return (
                <fieldset key={g.cle} className="m-0 mt-2 border-0 border-t border-loam-900/10 p-0 pt-2" data-testid="agenda-groupe-projets">
                  <legend className="sr-only">{g.titre}</legend>
                  <div className="flex items-center justify-between gap-2">
                    <span className="flex items-center gap-1.5 text-xs font-bold uppercase text-loam-500" aria-hidden="true">
                      {g.couleur && <span className="h-2 w-2 rounded-full" style={{ background: g.couleur }} />}
                      {g.titre}
                    </span>
                    <button type="button" onClick={() => groupe(ids)} className="min-h-11 px-2 text-xs font-bold text-brand-700 underline">
                      {tousCoches ? "Tout décocher" : "Tout cocher"}
                      <span className="sr-only"> : {g.titre}</span>
                    </button>
                  </div>
                  {g.projets.map((p) => (
                    <label key={p.id} className="flex min-h-11 items-center gap-2">
                      <input type="checkbox" checked={affiches.includes(p.id)} onChange={() => bascule(p.id)} className="h-4 w-4" />
                      <span className="min-w-0 truncate">{p.name}</span>
                      {plusieursHubs && nomDuHub(p.hub_id) && <span className="flex-none rounded-full bg-loam-100 px-2 py-px text-xs font-bold text-loam-600">{nomDuHub(p.hub_id)}</span>}
                    </label>
                  ))}
                </fieldset>
              );
            })}
          </div>
          <button type="button" onClick={fermer} className={`${bouton} self-end bg-brand-600 px-4 text-white`}>
            Fermer
          </button>
        </Dialogue>
      )}
    </>
  );
}
