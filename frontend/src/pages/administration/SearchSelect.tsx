import { useEffect, useId, useLayoutEffect, useRef, useState, type KeyboardEvent } from "react";
import { refusalMessage, refusalOf, type OptionGroup, type Option } from "../../api/administration";
import { focus } from "../academy/AcademyLayout";

// Un champ qui cherche dans une liste de données dynamiques (contacts,
// projets) : Michael, toute liste de ce genre se cherche, jamais un <select>
// de tout le hub. Motif « combobox » de l'ARIA APG (liste à sélection unique,
// options groupées) : on tape, l'API répond (`chercher`), les flèches
// parcourent, Entrée choisit, Échap referme et rend le libellé choisi. Le
// focus reste sur le champ. Choisir n'enregistre rien : liste fermée, Entrée
// soumet le formulaire qui porte le champ (cellule, filtres, tiroir).

export type Searcher = (q: string, signal: AbortSignal) => Promise<OptionGroup[]>;

const WAITING = 200;
const CREATE = "__creer__";

export function SearchedChoice({
  valeur: value,
  libelle: labelText,
  search,
  vide: empty,
  onChoose,
  etiquette: label,
  id: fieldId,
  openToDeparture = false,
  invalid = false,
  describedBy,
  disabled = false,
  className = "",
  testId,
  creer: create,
}: {
  // La clé choisie ("" : aucune) et son libellé.
  valeur: string;
  libelle: string | null;
  search: Searcher;
  // Le choix « aucun » en tête de liste (« Aucun client ») ; absent, on ne
  // peut que choisir une option.
  vide?: string;
  onChoose: (key: string, labelText: string | null) => void;
  // Le nom du champ. Toujours donné : un <label> qui entoure le champ
  // entourerait aussi la liste et l'annonce, et les lirait dans son nom.
  etiquette: string;
  // L'id du champ, quand un refus doit le retrouver et lui rendre le focus.
  id?: string;
  openToDeparture?: boolean;
  invalid?: boolean;
  describedBy?: string;
  disabled?: boolean;
  className?: string;
  testId?: string;
  // Créer à la volée ce que la personne a tapé (v1 : « créer un fournisseur »).
  // Proposé en fin de liste dès deux lettres tapées, sans option au même nom.
  creer?: (labelText: string) => Promise<Option>;
}) {
  const id = useId();
  const list = `${id}-liste`;
  const [isOpen, setOpen] = useState(false);
  const [text, setText] = useState<string | null>(null);
  const [groups, setGroups] = useState<OptionGroup[] | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [active, setActive] = useState(0);
  const field = useRef<HTMLInputElement>(null);
  // La liste tient dans la fenêtre : on mesure le champ à l'ouverture. Trop
  // peu de place dessous (dernière ligne d'un tableau, panneau fixe), elle
  // s'ouvre au-dessus.
  const [place, setPlace] = useState<{ top: boolean; max: number } | null>(null);
  useLayoutEffect(() => {
    if (!isOpen || !field.current) return;
    const measure = () => {
      const r = field.current?.getBoundingClientRect();
      if (!r) return;
      const below = window.innerHeight - r.bottom - 8;
      const above = r.top - 8;
      const top = below < 160 && above > below;
      setPlace({ top, max: Math.max(Math.min(288, top ? above : below), 88) });
    };
    measure();
    window.addEventListener("resize", measure);
    window.addEventListener("scroll", measure, true);
    return () => {
      window.removeEventListener("resize", measure);
      window.removeEventListener("scroll", measure, true);
    };
  }, [isOpen]);

  // La recherche suit la frappe, un peu après la dernière touche ; une réponse
  // dépassée est abandonnée.
  const query = (text ?? "").trim();
  useEffect(() => {
    if (!isOpen) return;
    const stop = new AbortController();
    const timer = window.setTimeout(
      () => {
        search(query, stop.signal).then(
          (g) => {
            setGroups(g);
            setError(null);
            setActive(0);
          },
          (err) => {
            if (!stop.signal.aborted) setError(refusalMessage(refusalOf(err)));
          },
        );
      },
      groups === null ? 0 : WAITING,
    );
    return () => {
      window.clearTimeout(timer);
      stop.abort();
    };
  }, [isOpen, query]); // eslint-disable-line react-hooks/exhaustive-deps

  useEffect(() => {
    if (openToDeparture) setOpen(true);
  }, [openToDeparture]);

  // Les options dans l'ordre des flèches : « aucun » d'abord (sans recherche
  // en cours), puis chaque groupe.
  const withEmpty = empty !== undefined && query === "";
  const inProgress = isOpen && groups === null && !error;
  const name = (t: string) => t.trim().toLowerCase();
  const found = (groups ?? []).flatMap((g) => g.options);
  const canCreate = create !== undefined && isOpen && !inProgress && query.length >= 2 && !found.some((o) => name(o.libelle) === name(query));
  const createOption: Option = { cle: CREATE, libelle: `Créer le contact « ${query} »` };
  const options: Option[] = [...(withEmpty ? [{ cle: "", libelle: empty }] : []), ...found, ...(canCreate ? [createOption] : [])];

  const close = () => {
    setOpen(false);
    setText(null);
  };
  // Une création part une seule fois : un second Entrée ou clic pendant l'envoi
  // ne crée pas un second contact (une référence, pas un état : deux gestes dans
  // le même rendu la voient tout de suite).
  const creation = useRef(false);
  const choose = (o: Option) => {
    if (o.cle === CREATE && create) {
      if (creation.current) return;
      creation.current = true;
      create(query).then(
        (created) => {
          creation.current = false;
          close();
          onChoose(created.cle, created.libelle);
        },
        (err) => {
          creation.current = false;
          setError(refusalMessage(refusalOf(err)));
        },
      );
      return;
    }
    close();
    if (o.cle !== value) onChoose(o.cle, o.cle === "" ? null : o.libelle);
  };
  const open = () => {
    if (disabled) return;
    setOpen(true);
    setActive(Math.max(0, options.findIndex((o) => o.cle === value)));
  };

  const pressedKey = (e: KeyboardEvent<HTMLInputElement>) => {
    if (e.key === "ArrowDown" || e.key === "ArrowUp") {
      e.preventDefault();
      if (!isOpen) return open();
      const not = e.key === "ArrowDown" ? 1 : -1;
      setActive((a) => Math.min(Math.max(a + not, 0), Math.max(options.length - 1, 0)));
    } else if (e.key === "Enter") {
      // Liste ouverte, Entrée choisit (et ne soumet rien) ; fermée, elle
      // soumet le formulaire.
      if (isOpen) {
        e.preventDefault();
        if (options[active]) choose(options[active]);
      }
    } else if (e.key === "Escape") {
      if (isOpen) {
        e.preventDefault();
        e.stopPropagation();
        close();
      }
    }
  };

  const isActive = isOpen && options[active] ? `${id}-${active}` : undefined;
  // Le compte annoncé est celui des résultats : ni « aucun », ni l'option « Créer ».
  const announcement = !isOpen ? "" : error ?? (inProgress ? "Recherche…" : found.length === 0 ? "Aucun résultat" : `${found.length} résultat${found.length > 1 ? "s" : ""}`);

  let rank = withEmpty ? 1 : 0;
  const option = (o: Option, i: number) => (
    <li
      key={o.cle || "aucun"}
      id={`${id}-${i}`}
      role="option"
      aria-selected={o.cle === value}
      onMouseDown={(e) => e.preventDefault()}
      onClick={(e) => {
        // Dans un <label>, le clic irait aussi au champ et rouvrirait la liste.
        e.preventDefault();
        choose(o);
      }}
      onMouseEnter={() => setActive(i)}
      className={`flex min-h-11 cursor-pointer items-center rounded-xl px-3 text-[15px] font-normal ${i === active ? "bg-encre/5" : ""} ${
        o.cle === value ? "font-bold text-encre" : "text-encre-douce"
      }`}
    >
      {o.libelle}
    </li>
  );

  return (
    <div className={`relative min-w-0 ${className}`} data-testid={testId}>
      <input
        ref={field}
        id={fieldId}
        type="text"
        role="combobox"
        autoComplete="off"
        aria-label={label}
        aria-expanded={isOpen}
        aria-controls={list}
        aria-autocomplete="list"
        aria-activedescendant={isActive}
        aria-invalid={invalid || undefined}
        aria-describedby={describedBy}
        disabled={disabled}
        value={text ?? labelText ?? ""}
        placeholder={empty}
        onChange={(e) => {
          setText(e.target.value);
          setOpen(true);
          setActive(0);
        }}
        onFocus={(e) => e.currentTarget.select()}
        onClick={() => (isOpen ? undefined : open())}
        onKeyDown={pressedKey}
        onBlur={() => window.setTimeout(close, 120)}
        className={`min-h-11 w-full rounded-xl border bg-white py-2 pl-3 pr-9 text-[15px] font-normal text-encre disabled:bg-fond-vide disabled:text-texte-discret ${
          invalid ? "border-alerte" : "border-filet-champ"
        } ${focus}`}
      />
      <span aria-hidden="true" className="pointer-events-none absolute right-3 top-[22px] -translate-y-1/2 text-texte-discret">
        ▾
      </span>
      <span role="status" className="sr-only">
        {announcement}
      </span>
      <ul
        id={list}
        role="listbox"
        aria-label={label}
        hidden={!isOpen}
        style={place ? { maxHeight: place.max } : undefined}
        data-heading={place?.top ? "haut" : "bas"}
        className={`absolute left-0 right-0 z-40 m-0 ${place?.top ? "bottom-full mb-1" : "mt-1"} max-h-72 list-none overflow-y-auto rounded-2xl border border-encre/10 bg-white p-1 shadow-[0_8px_24px_rgba(43,40,64,.12)]`}
      >
        {withEmpty && option({ cle: "", libelle: empty }, 0)}
        {(groups ?? []).map((g, n) =>
          g.libelle ? (
            <li key={g.libelle} role="group" aria-labelledby={`${id}-g${n}`} className="m-0 p-0">
              <span id={`${id}-g${n}`} role="presentation" className="block px-3 pb-1 pt-2 text-xs font-bold uppercase tracking-wide text-texte-discret">
                {g.libelle}
              </span>
              <ul role="presentation" className="m-0 list-none p-0">
                {g.options.map((o) => option(o, rank++))}
              </ul>
            </li>
          ) : (
            g.options.map((o) => option(o, rank++))
          ),
        )}
        {canCreate && option(createOption, options.length - 1)}
        {isOpen && (inProgress || error || options.length === 0) && (
          <li role="presentation" className={`flex min-h-11 items-center px-3 text-[15px] ${error ? "text-ton-erreur" : "text-texte-discret"}`}>
            {error ?? (inProgress ? "Recherche…" : "Aucun résultat")}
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
const bare = (t: string) => t.normalize("NFD").replace(/\p{Diacritic}/gu, "").toLowerCase();
export function localSearcher(options: Option[], limited = 20): Searcher {
  return (q) => {
    const searched = bare(q.trim());
    const found = options.filter((o) => !searched || bare(o.libelle).includes(searched)).slice(0, limited);
    return Promise.resolve([{ libelle: null, options: found }]);
  };
}
