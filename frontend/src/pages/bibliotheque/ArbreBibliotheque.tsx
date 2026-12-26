import { useEffect, useId, useMemo, useState } from "react";
import { Link } from "react-router";
import { useCorbeilleBibliotheque, useDossiersOuRanger, type DossierOuRanger } from "../../api/bibliotheque";
import { Icon } from "../../ui/Icon";

// L'arbre des dossiers, à gauche (comme les Documents de Claudy) : on déplie
// dossier par dossier, le dossier ouvert est surligné, et le chemin qui y mène
// est déplié d'office.
// Chaque dossier reçoit aussi des fichiers glissés depuis l'ordinateur (`data-drop-folder`) ;
// `cible` est celui qu'on survole.
export function ArbreBibliotheque({ courantId, cible = null, corbeille = false }: { courantId: number | null; cible?: number | null; corbeille?: boolean }) {
  // Le nombre d'éléments dans la corbeille, comme dans la maquette.
  const jetes = useCorbeilleBibliotheque().data?.length ?? 0;
  const { data: dossiers } = useDossiersOuRanger();
  const racine = dossiers?.find((d) => d.root);
  const parParent = useMemo(() => {
    const carte = new Map<number, DossierOuRanger[]>();
    for (const d of dossiers ?? []) {
      if (d.root || d.parent_id == null) continue;
      carte.set(d.parent_id, [ ...(carte.get(d.parent_id) ?? []), d ]);
    }
    return carte;
  }, [dossiers]);

  // Les ancêtres du dossier ouvert : dépliés d'office, à chaque navigation.
  const [ouverts, setOuverts] = useState<Set<number>>(new Set());
  useEffect(() => {
    if (!dossiers) return;
    const parId = new Map(dossiers.map((d) => [ d.id, d ]));
    const chemin = new Set<number>();
    let courant = courantId != null ? parId.get(courantId) : undefined;
    while (courant && !courant.root) {
      chemin.add(courant.id);
      courant = courant.parent_id != null ? parId.get(courant.parent_id) : undefined;
    }
    setOuverts((avant) => new Set([ ...avant, ...chemin ]));
  }, [dossiers, courantId]);

  // Sur mobile, l'arbre se replie derrière un bouton : il répéterait la liste des
  // dossiers sur tout le premier écran. Il se referme quand on change de dossier.
  const [deplie, setDeplie] = useState(false);
  const contenuId = useId();
  useEffect(() => setDeplie(false), [courantId, corbeille]);

  const basculer = (id: number) =>
    setOuverts((avant) => {
      const suite = new Set(avant);
      if (suite.has(id)) suite.delete(id);
      else suite.add(id);
      return suite;
    });

  if (!racine) return null;

  const branche = (parentId: number, profondeur: number) =>
    (parParent.get(parentId) ?? []).map((d) => {
      const enfants = parParent.get(d.id) ?? [];
      const ouvert = ouverts.has(d.id);
      const actif = d.id === courantId;
      return (
        <li key={d.id}>
          <div
            data-drop-folder={d.id}
            className={`flex items-center rounded-lg ${cible === d.id ? "outline-2 outline-prune" : ""}`}
            style={{ paddingLeft: profondeur * 14 }}
          >
            {enfants.length > 0 ? (
              <button
                type="button"
                onClick={() => basculer(d.id)}
                aria-expanded={ouvert}
                aria-label={`${ouvert ? "Replier" : "Déplier"} ${d.title}`}
                className="inline-flex h-8 w-6 shrink-0 items-center justify-center rounded text-texte-discret hover:text-encre focus-visible:outline-2 focus-visible:outline-prune"
              >
                <span className={`inline-flex transition-transform motion-reduce:transition-none ${ouvert ? "rotate-90" : ""}`}>
                  <Icon name="chevronDroite" size={14} />
                </span>
              </button>
            ) : (
              <span className="w-6 shrink-0" aria-hidden />
            )}
            <Link
              to={`/bibliotheque/dossiers/${d.id}`}
              aria-current={actif ? "page" : undefined}
              className={`flex min-h-9 min-w-0 flex-1 items-center gap-2 rounded-lg px-2 text-sm text-encre no-underline hover:bg-canevas focus-visible:outline-2 focus-visible:outline-prune ${actif ? "bg-tuile-ble font-black hover:bg-tuile-ble" : ""}`}
            >
              <Icon name="dossier" size={17} />
              <span className="min-w-0 flex-1 truncate">{d.title}</span>
              {d.restricted && (
                <span className="text-texte-discret" title="Accès restreint à des groupes">
                  <Icon name="cadenas" size={14} label="Accès restreint" />
                </span>
              )}
            </Link>
          </div>
          {ouvert && enfants.length > 0 && <ul className="m-0 list-none p-0">{branche(d.id, profondeur + 1)}</ul>}
        </li>
      );
    });

  const racineActive = racine.id === courantId;
  return (
    <nav aria-label="Dossiers de la Bibliothèque" data-help="library-tree" className="w-full shrink-0 self-start rounded-2xl border border-encre/10 bg-white p-1.5 md:w-72 md:p-3">
      <button
        type="button"
        onClick={() => setDeplie((v) => !v)}
        aria-expanded={deplie}
        aria-controls={contenuId}
        className="flex min-h-11 w-full items-center gap-2 rounded-xl px-3 text-left text-sm font-bold text-encre hover:bg-canevas focus-visible:outline-2 focus-visible:outline-prune md:hidden"
      >
        <Icon name="bibliotheque" size={17} />
        <span className="flex-1">Parcourir les dossiers</span>
        <span className={`inline-flex text-texte-discret transition-transform motion-reduce:transition-none ${deplie ? "rotate-90" : ""}`}>
          <Icon name="chevronDroite" size={16} />
        </span>
      </button>
      <div id={contenuId} className={`${deplie ? "mt-1.5 border-t border-encre/10 p-1.5" : "hidden"} md:mt-0 md:block md:border-t-0 md:p-0`}>
        <Link
          to="/bibliotheque"
          data-drop-folder={racine.id}
          aria-current={racineActive ? "page" : undefined}
          className={`flex min-h-9 items-center gap-2 rounded-lg px-2 text-sm text-encre no-underline hover:bg-canevas focus-visible:outline-2 focus-visible:outline-prune ${racineActive ? "bg-tuile-ble font-black hover:bg-tuile-ble" : "font-bold"} ${cible === racine.id ? "outline-2 outline-prune" : ""}`}
        >
          <Icon name="bibliotheque" size={17} />
          Toute la Bibliothèque
        </Link>
        <ul className="m-0 mt-1 list-none p-0">{branche(racine.id, 0)}</ul>
        <div className="mt-2 border-t border-encre/10 pt-2">
          <Link
            to="/bibliotheque/corbeille"
            aria-current={corbeille ? "page" : undefined}
            className={`flex min-h-9 items-center gap-2 rounded-lg px-2 text-sm text-encre no-underline hover:bg-canevas focus-visible:outline-2 focus-visible:outline-prune ${corbeille ? "bg-tuile-ble font-black hover:bg-tuile-ble" : ""}`}
          >
            <Icon name="corbeille" size={17} />
            <span className="flex-1">Corbeille</span>
            {jetes > 0 && <span className="text-xs font-bold text-texte-discret">{jetes}</span>}
          </Link>
        </div>
      </div>
    </nav>
  );
}
