import { useEffect, useId, useLayoutEffect, useRef, useState, type KeyboardEvent } from "react";
import { messageRefus, refusDe, type GroupeOptions, type Option } from "../../api/administratif";
import { focus } from "../academy/CadreAcademy";

// Un champ qui cherche dans une liste de données dynamiques (contacts,
// projets) : Michael, toute liste de ce genre se cherche, jamais un <select>
// de tout le hub. Motif « combobox » de l'ARIA APG (liste à sélection unique,
// options groupées) : on tape, l'API répond (`chercher`), les flèches
// parcourent, Entrée choisit, Échap referme et rend le libellé choisi. Le
// focus reste sur le champ. Choisir n'enregistre rien : liste fermée, Entrée
// soumet le formulaire qui porte le champ (cellule, filtres, tiroir).

export type Chercheur = (q: string, signal: AbortSignal) => Promise<GroupeOptions[]>;

const ATTENTE = 200;
const CREER = "__creer__";

export function ChoixCherche({
  valeur,
  libelle,
  chercher,
  vide,
  onChoisir,
  etiquette,
  id: idChamp,
  ouvrirAuDepart = false,
  invalide = false,
  decritPar,
  desactive = false,
  className = "",
  testId,
  creer,
}: {
  // La clé choisie ("" : aucune) et son libellé.
  valeur: string;
  libelle: string | null;
  chercher: Chercheur;
  // Le choix « aucun » en tête de liste (« Aucun client ») ; absent, on ne
  // peut que choisir une option.
  vide?: string;
  onChoisir: (cle: string, libelle: string | null) => void;
  // Le nom du champ. Toujours donné : un <label> qui entoure le champ
  // entourerait aussi la liste et l'annonce, et les lirait dans son nom.
  etiquette: string;
  // L'id du champ, quand un refus doit le retrouver et lui rendre le focus.
  id?: string;
  ouvrirAuDepart?: boolean;
  invalide?: boolean;
  decritPar?: string;
  desactive?: boolean;
  className?: string;
  testId?: string;
  // Créer à la volée ce que la personne a tapé (v1 : « créer un fournisseur »).
  // Proposé en fin de liste dès deux lettres tapées, sans option au même nom.
  creer?: (libelle: string) => Promise<Option>;
}) {
  const id = useId();
  const liste = `${id}-liste`;
  const [ouverte, setOuverte] = useState(false);
  const [texte, setTexte] = useState<string | null>(null);
  const [groupes, setGroupes] = useState<GroupeOptions[] | null>(null);
  const [erreur, setErreur] = useState<string | null>(null);
  const [active, setActive] = useState(0);
  const champ = useRef<HTMLInputElement>(null);
  // La liste tient dans la fenêtre : on mesure le champ à l'ouverture. Trop
  // peu de place dessous (dernière ligne d'un tableau, panneau fixe), elle
  // s'ouvre au-dessus.
  const [place, setPlace] = useState<{ haut: boolean; max: number } | null>(null);
  useLayoutEffect(() => {
    if (!ouverte || !champ.current) return;
    const mesurer = () => {
      const r = champ.current?.getBoundingClientRect();
      if (!r) return;
      const dessous = window.innerHeight - r.bottom - 8;
      const dessus = r.top - 8;
      const haut = dessous < 160 && dessus > dessous;
      setPlace({ haut, max: Math.max(Math.min(288, haut ? dessus : dessous), 88) });
    };
    mesurer();
    window.addEventListener("resize", mesurer);
    window.addEventListener("scroll", mesurer, true);
    return () => {
      window.removeEventListener("resize", mesurer);
      window.removeEventListener("scroll", mesurer, true);
    };
  }, [ouverte]);

  // La recherche suit la frappe, un peu après la dernière touche ; une réponse
  // dépassée est abandonnée.
  const requete = (texte ?? "").trim();
  useEffect(() => {
    if (!ouverte) return;
    const arret = new AbortController();
    const minuterie = window.setTimeout(
      () => {
        chercher(requete, arret.signal).then(
          (g) => {
            setGroupes(g);
            setErreur(null);
            setActive(0);
          },
          (err) => {
            if (!arret.signal.aborted) setErreur(messageRefus(refusDe(err)));
          },
        );
      },
      groupes === null ? 0 : ATTENTE,
    );
    return () => {
      window.clearTimeout(minuterie);
      arret.abort();
    };
  }, [ouverte, requete]); // eslint-disable-line react-hooks/exhaustive-deps

  useEffect(() => {
    if (ouvrirAuDepart) setOuverte(true);
  }, [ouvrirAuDepart]);

  // Les options dans l'ordre des flèches : « aucun » d'abord (sans recherche
  // en cours), puis chaque groupe.
  const avecVide = vide !== undefined && requete === "";
  const enCours = ouverte && groupes === null && !erreur;
  const nom = (t: string) => t.trim().toLowerCase();
  const trouvees = (groupes ?? []).flatMap((g) => g.options);
  const peutCreer = creer !== undefined && ouverte && !enCours && requete.length >= 2 && !trouvees.some((o) => nom(o.libelle) === nom(requete));
  const optionCreer: Option = { cle: CREER, libelle: `Créer le contact « ${requete} »` };
  const options: Option[] = [...(avecVide ? [{ cle: "", libelle: vide }] : []), ...trouvees, ...(peutCreer ? [optionCreer] : [])];

  const fermer = () => {
    setOuverte(false);
    setTexte(null);
  };
  // Une création part une seule fois : un second Entrée ou clic pendant l'envoi
  // ne crée pas un second contact (une référence, pas un état : deux gestes dans
  // le même rendu la voient tout de suite).
  const creation = useRef(false);
  const choisir = (o: Option) => {
    if (o.cle === CREER && creer) {
      if (creation.current) return;
      creation.current = true;
      creer(requete).then(
        (cree) => {
          creation.current = false;
          fermer();
          onChoisir(cree.cle, cree.libelle);
        },
        (err) => {
          creation.current = false;
          setErreur(messageRefus(refusDe(err)));
        },
      );
      return;
    }
    fermer();
    if (o.cle !== valeur) onChoisir(o.cle, o.cle === "" ? null : o.libelle);
  };
  const ouvrir = () => {
    if (desactive) return;
    setOuverte(true);
    setActive(Math.max(0, options.findIndex((o) => o.cle === valeur)));
  };

  const touche = (e: KeyboardEvent<HTMLInputElement>) => {
    if (e.key === "ArrowDown" || e.key === "ArrowUp") {
      e.preventDefault();
      if (!ouverte) return ouvrir();
      const pas = e.key === "ArrowDown" ? 1 : -1;
      setActive((a) => Math.min(Math.max(a + pas, 0), Math.max(options.length - 1, 0)));
    } else if (e.key === "Enter") {
      // Liste ouverte, Entrée choisit (et ne soumet rien) ; fermée, elle
      // soumet le formulaire.
      if (ouverte) {
        e.preventDefault();
        if (options[active]) choisir(options[active]);
      }
    } else if (e.key === "Escape") {
      if (ouverte) {
        e.preventDefault();
        e.stopPropagation();
        fermer();
      }
    }
  };

  const actif = ouverte && options[active] ? `${id}-${active}` : undefined;
  // Le compte annoncé est celui des résultats : ni « aucun », ni l'option « Créer ».
  const annonce = !ouverte ? "" : erreur ?? (enCours ? "Recherche…" : trouvees.length === 0 ? "Aucun résultat" : `${trouvees.length} résultat${trouvees.length > 1 ? "s" : ""}`);

  let rang = avecVide ? 1 : 0;
  const option = (o: Option, i: number) => (
    <li
      key={o.cle || "aucun"}
      id={`${id}-${i}`}
      role="option"
      aria-selected={o.cle === valeur}
      onMouseDown={(e) => e.preventDefault()}
      onClick={(e) => {
        // Dans un <label>, le clic irait aussi au champ et rouvrirait la liste.
        e.preventDefault();
        choisir(o);
      }}
      onMouseEnter={() => setActive(i)}
      className={`flex min-h-11 cursor-pointer items-center rounded-xl px-3 text-[15px] font-normal ${i === active ? "bg-encre/5" : ""} ${
        o.cle === valeur ? "font-bold text-encre" : "text-encre-douce"
      }`}
    >
      {o.libelle}
    </li>
  );

  return (
    <div className={`relative min-w-0 ${className}`} data-testid={testId}>
      <input
        ref={champ}
        id={idChamp}
        type="text"
        role="combobox"
        autoComplete="off"
        aria-label={etiquette}
        aria-expanded={ouverte}
        aria-controls={liste}
        aria-autocomplete="list"
        aria-activedescendant={actif}
        aria-invalid={invalide || undefined}
        aria-describedby={decritPar}
        disabled={desactive}
        value={texte ?? libelle ?? ""}
        placeholder={vide}
        onChange={(e) => {
          setTexte(e.target.value);
          setOuverte(true);
          setActive(0);
        }}
        onFocus={(e) => e.currentTarget.select()}
        onClick={() => (ouverte ? undefined : ouvrir())}
        onKeyDown={touche}
        onBlur={() => window.setTimeout(fermer, 120)}
        className={`min-h-11 w-full rounded-xl border bg-white py-2 pl-3 pr-9 text-[15px] font-normal text-encre disabled:bg-fond-vide disabled:text-texte-discret ${
          invalide ? "border-alerte" : "border-filet-champ"
        } ${focus}`}
      />
      <span aria-hidden="true" className="pointer-events-none absolute right-3 top-[22px] -translate-y-1/2 text-texte-discret">
        ▾
      </span>
      <span role="status" className="sr-only">
        {annonce}
      </span>
      <ul
        id={liste}
        role="listbox"
        aria-label={etiquette}
        hidden={!ouverte}
        style={place ? { maxHeight: place.max } : undefined}
        data-sens={place?.haut ? "haut" : "bas"}
        className={`absolute left-0 right-0 z-40 m-0 ${place?.haut ? "bottom-full mb-1" : "mt-1"} max-h-72 list-none overflow-y-auto rounded-2xl border border-encre/10 bg-white p-1 shadow-[0_8px_24px_rgba(43,40,64,.12)]`}
      >
        {avecVide && option({ cle: "", libelle: vide }, 0)}
        {(groupes ?? []).map((g, n) =>
          g.libelle ? (
            <li key={g.libelle} role="group" aria-labelledby={`${id}-g${n}`} className="m-0 p-0">
              <span id={`${id}-g${n}`} role="presentation" className="block px-3 pb-1 pt-2 text-xs font-bold uppercase tracking-wide text-texte-discret">
                {g.libelle}
              </span>
              <ul role="presentation" className="m-0 list-none p-0">
                {g.options.map((o) => option(o, rang++))}
              </ul>
            </li>
          ) : (
            g.options.map((o) => option(o, rang++))
          ),
        )}
        {peutCreer && option(optionCreer, options.length - 1)}
        {ouverte && (enCours || erreur || options.length === 0) && (
          <li role="presentation" className={`flex min-h-11 items-center px-3 text-[15px] ${erreur ? "text-ton-erreur" : "text-texte-discret"}`}>
            {erreur ?? (enCours ? "Recherche…" : "Aucun résultat")}
          </li>
        )}
      </ul>
    </div>
  );
}

// Un chercheur sur une liste DÉJÀ chargée (les membres du formulaire, les
// catégories de l'écran) : même champ, même clavier, sans aller-retour serveur.
// On compare sans accents ni casse ; vingt options au plus, comme les listes
// du serveur.
const nu = (t: string) => t.normalize("NFD").replace(/\p{Diacritic}/gu, "").toLowerCase();
export function chercheurLocal(options: Option[], limite = 20): Chercheur {
  return (q) => {
    const cherche = nu(q.trim());
    const trouvees = options.filter((o) => !cherche || nu(o.libelle).includes(cherche)).slice(0, limite);
    return Promise.resolve([{ libelle: null, options: trouvees }]);
  };
}
