import { useId, useMemo, useRef, useState, type KeyboardEvent, type ReactNode } from "react";

// Une liste déroulante où l'on cherche en tapant (combobox ARIA 1.2) : le type
// d'activité, le lieu, les animateur·rices. Une seule valeur (`ChampRecherche`)
// ou plusieurs (`ChampRechercheMultiple`, choisies en pastilles retirables).
// Clavier : flèches pour parcourir, Entrée pour choisir, Échap pour refermer.
// Choisir ne sauve rien : le formulaire part au bouton « Créer l'activité ».

export type Choix = { id: number; libelle: string; detail?: string | null; couleur?: string | null };

const focus = "focus-visible:outline-2 focus-visible:outline-prune";
const champ = `min-h-11 w-full min-w-0 rounded-xl border border-loam-900/25 bg-white px-3 text-[16px] text-encre ${focus}`;

export const sansAccents = (s: string) =>
  s
    .normalize("NFD")
    .replace(/\p{Diacritic}/gu, "")
    .toLowerCase();

function Pastille({ couleur }: { couleur?: string | null }) {
  if (couleur === undefined) return null;
  return <span aria-hidden="true" className="inline-block size-3 flex-none rounded-full bg-loam-300" style={couleur ? { background: couleur } : undefined} />;
}

type Moteur = {
  ouvert: boolean;
  actif: number;
  filtres: (Choix | null)[];
  requete: string;
};

function useListe(options: Choix[], vide: string | undefined, requete: string) {
  return useMemo(() => {
    const q = sansAccents(requete.trim());
    const trouves = q ? options.filter((o) => sansAccents(`${o.libelle} ${o.detail ?? ""}`).includes(q)) : options;
    return vide !== undefined && !q ? [null, ...trouves] : trouves;
  }, [options, vide, requete]);
}

function Liste({
  id,
  moteur,
  choisis,
  vide,
  choisir,
  aucun,
}: {
  id: string;
  moteur: Moteur;
  choisis: (number | null)[];
  vide?: string;
  choisir: (o: Choix | null) => void;
  aucun: string;
}) {
  if (!moteur.ouvert) return null;
  return (
    <ul id={id} role="listbox" className="absolute inset-x-0 top-full z-20 m-0 mt-1 max-h-72 list-none overflow-y-auto rounded-xl bg-white p-1 shadow-[0_8px_24px_rgba(43,40,64,.18)] ring-1 ring-loam-900/10">
      {moteur.filtres.length === 0 && (
        // Une listbox ne contient que des options : « aucun résultat » en est une, inerte.
        <li role="option" aria-disabled="true" aria-selected="false" className="px-3 py-2.5 text-texte-discret">
          {aucun}
        </li>
      )}
      {moteur.filtres.map((o, i) => {
        const cle = o ? o.id : "vide";
        const choisi = choisis.includes(o ? o.id : null);
        return (
          <li
            key={cle}
            id={`${id}-${cle}`}
            role="option"
            aria-selected={choisi}
            // Garder le focus dans le champ pendant le clic.
            onMouseDown={(e) => e.preventDefault()}
            onClick={() => choisir(o)}
            className={`flex min-h-11 cursor-pointer items-center gap-2 rounded-lg px-3 py-2 ${i === moteur.actif ? "bg-tuile-lavande text-encre" : "text-encre"}`}
          >
            {o ? <Pastille couleur={o.couleur} /> : null}
            <span className="min-w-0 flex-1 [overflow-wrap:anywhere]">
              <span className={choisi ? "font-bold" : ""}>{o ? o.libelle : vide}</span>
              {o?.detail && <span className="block text-sm text-texte-discret">{o.detail}</span>}
            </span>
            {choisi && (
              <span aria-hidden="true" className="flex-none font-bold text-prune">
                ✓
              </span>
            )}
          </li>
        );
      })}
    </ul>
  );
}

function useMoteur(options: Choix[], vide?: string) {
  const [ouvert, setOuvert] = useState(false);
  const [requete, setRequete] = useState("");
  const [actif, setActif] = useState(0);
  const filtres = useListe(options, vide, requete);
  const moteur: Moteur = { ouvert, actif: Math.min(actif, Math.max(filtres.length - 1, 0)), filtres, requete };
  const ouvrir = () => {
    setOuvert(true);
  };
  const fermer = () => {
    setOuvert(false);
    setRequete("");
    setActif(0);
  };
  const clavier = (e: KeyboardEvent<HTMLInputElement>, choisir: (o: Choix | null) => void) => {
    if (e.key === "ArrowDown") {
      e.preventDefault();
      if (!ouvert) return ouvrir();
      setActif((a) => Math.min(a + 1, filtres.length - 1));
    } else if (e.key === "ArrowUp") {
      e.preventDefault();
      setActif((a) => Math.max(a - 1, 0));
    } else if (e.key === "Enter") {
      if (!ouvert) return;
      e.preventDefault();
      const o = filtres[moteur.actif];
      if (o !== undefined) choisir(o);
    } else if (e.key === "Escape") {
      if (ouvert) {
        e.preventDefault();
        fermer();
      }
    }
  };
  return { moteur, setRequete: (v: string) => (setRequete(v), setActif(0), setOuvert(true)), ouvrir, fermer, clavier };
}

function Annonce({ moteur, aucun }: { moteur: Moteur; aucun: string }) {
  const n = moteur.filtres.filter(Boolean).length;
  return (
    <span role="status" className="sr-only">
      {moteur.ouvert && moteur.requete ? (n === 0 ? aucun : `${n} ${n > 1 ? "résultats" : "résultat"}`) : ""}
    </span>
  );
}

export function ChampRecherche({
  libelle,
  aide,
  options,
  valeur,
  onChange,
  vide,
  aucun = "Aucun résultat.",
  testid,
}: {
  libelle: string;
  aide?: ReactNode;
  options: Choix[];
  valeur: number | null;
  onChange: (id: number | null) => void;
  vide?: string;
  aucun?: string;
  testid?: string;
}) {
  const id = useId();
  const { moteur, setRequete, ouvrir, fermer, clavier } = useMoteur(options, vide);
  const choisi = options.find((o) => o.id === valeur) ?? null;
  const choisir = (o: Choix | null) => {
    onChange(o ? o.id : null);
    fermer();
  };
  const actif = moteur.filtres[moteur.actif];
  return (
    <div className="flex min-w-0 flex-col gap-1">
      <label htmlFor={`${id}-champ`} className="font-bold text-encre">
        {libelle}
      </label>
      <div className="relative">
        <div className="relative flex items-center">
          {choisi && !moteur.ouvert && (
            <span className="pointer-events-none absolute left-3">
              <Pastille couleur={choisi.couleur} />
            </span>
          )}
          <input
            id={`${id}-champ`}
            type="text"
            role="combobox"
            autoComplete="off"
            aria-expanded={moteur.ouvert}
            aria-controls={`${id}-liste`}
            aria-autocomplete="list"
            aria-activedescendant={moteur.ouvert && actif !== undefined ? `${id}-liste-${actif ? actif.id : "vide"}` : undefined}
            aria-describedby={aide ? `${id}-aide` : undefined}
            value={moteur.ouvert ? moteur.requete : choisi ? choisi.libelle : (vide ?? "")}
            placeholder={moteur.ouvert ? (choisi?.libelle ?? "Chercher…") : "Chercher…"}
            onChange={(e) => setRequete(e.target.value)}
            onFocus={ouvrir}
            onClick={ouvrir}
            onBlur={fermer}
            onKeyDown={(e) => clavier(e, choisir)}
            className={`${champ} pr-10 ${choisi && !moteur.ouvert && choisi.couleur !== undefined ? "pl-8" : ""}`}
            data-testid={testid}
          />
          <span aria-hidden="true" className="pointer-events-none absolute right-3 text-texte-discret">
            ▾
          </span>
        </div>
        <Liste id={`${id}-liste`} moteur={moteur} choisis={[valeur]} vide={vide} choisir={choisir} aucun={aucun} />
      </div>
      <Annonce moteur={moteur} aucun={aucun} />
      {aide && (
        <p id={`${id}-aide`} className="m-0 text-sm text-texte-discret">
          {aide}
        </p>
      )}
    </div>
  );
}

export function ChampRechercheMultiple({
  libelle,
  aide,
  options,
  valeurs,
  onChange,
  aucun = "Aucun résultat.",
  testid,
  placeholder = "Chercher dans l'annuaire Academy…",
}: {
  libelle: string;
  aide?: ReactNode;
  options: Choix[];
  valeurs: number[];
  onChange: (ids: number[]) => void;
  aucun?: string;
  testid?: string;
  placeholder?: string;
}) {
  const id = useId();
  const { moteur, setRequete, ouvrir, fermer, clavier } = useMoteur(options);
  const champRef = useRef<HTMLInputElement>(null);
  const pastilles = useRef<(HTMLButtonElement | null)[]>([]);
  const choisis = valeurs.map((v) => options.find((o) => o.id === v)).filter((o): o is Choix => Boolean(o));
  const [annonce, setAnnonce] = useState("");

  const basculer = (o: Choix | null) => {
    if (!o) return;
    const deja = valeurs.includes(o.id);
    onChange(deja ? valeurs.filter((v) => v !== o.id) : [...valeurs, o.id]);
    setAnnonce(deja ? `${o.libelle} retiré·e.` : `${o.libelle} ajouté·e.`);
    setRequete("");
  };
  const retirer = (o: Choix, i: number) => {
    onChange(valeurs.filter((v) => v !== o.id));
    setAnnonce(`${o.libelle} retiré·e.`);
    // Le focus va à la pastille suivante, sinon au champ : jamais au corps de page.
    requestAnimationFrame(() => {
      const suivante = pastilles.current[i] ?? pastilles.current[i - 1];
      (suivante ?? champRef.current)?.focus();
    });
  };
  const actif = moteur.filtres[moteur.actif];

  return (
    <div className="flex min-w-0 flex-col gap-1">
      <label htmlFor={`${id}-champ`} className="font-bold text-encre">
        {libelle}
      </label>
      {choisis.length > 0 && (
        <ul aria-label={`${libelle} choisi·es`} className="m-0 flex list-none flex-wrap gap-2 p-0" data-testid={testid ? `${testid}-choisis` : undefined}>
          {choisis.map((o, i) => (
            <li key={o.id} className="flex min-h-11 items-center gap-1 rounded-full bg-loam-900/5 pl-3">
              <span className="[overflow-wrap:anywhere]">{o.libelle}</span>
              <button
                ref={(el) => {
                  pastilles.current[i] = el;
                }}
                type="button"
                aria-label={`Retirer ${o.libelle}`}
                onClick={() => retirer(o, i)}
                className={`inline-flex size-11 flex-none items-center justify-center rounded-full text-encre-douce hover:bg-loam-900/10 ${focus}`}
              >
                <span aria-hidden="true">×</span>
              </button>
            </li>
          ))}
        </ul>
      )}
      <div className="relative">
        <input
          ref={champRef}
          id={`${id}-champ`}
          type="text"
          role="combobox"
          autoComplete="off"
          aria-expanded={moteur.ouvert}
          aria-controls={`${id}-liste`}
          aria-autocomplete="list"
          aria-activedescendant={moteur.ouvert && actif ? `${id}-liste-${actif.id}` : undefined}
          aria-describedby={aide ? `${id}-aide` : undefined}
          value={moteur.requete}
          placeholder={placeholder}
          onChange={(e) => setRequete(e.target.value)}
          onFocus={ouvrir}
          onClick={ouvrir}
          onBlur={fermer}
          onKeyDown={(e) => clavier(e, basculer)}
          className={champ}
          data-testid={testid}
        />
        <Liste id={`${id}-liste`} moteur={moteur} choisis={valeurs} choisir={basculer} aucun={aucun} />
      </div>
      <Annonce moteur={moteur} aucun={aucun} />
      <span role="status" className="sr-only">
        {annonce}
      </span>
      {aide && (
        <p id={`${id}-aide`} className="m-0 text-sm text-texte-discret">
          {aide}
        </p>
      )}
    </div>
  );
}
