import { useEffect, useRef, useState, type ReactNode } from "react";
import { useSearchParams } from "react-router";
import { focus } from "./Cadre";

// Les filtres d'une liste vivent dans l'adresse (?q=, ?type_id=, ?session_id=,
// ?tag_id=, ?page=), comme en v1 : un lien se partage, « Précédent » revient
// au filtre d'avant. Changer un filtre ramène à la première page.
export function useFiltres() {
  const [params, setParams] = useSearchParams();
  const poser = (cle: string, valeur: string) => {
    setParams(
      (avant) => {
        const p = new URLSearchParams(avant);
        if (valeur) p.set(cle, valeur);
        else p.delete(cle);
        p.delete("page");
        return p;
      },
      { replace: cle === "q" },
    );
  };
  return { params, poser };
}

// La recherche dans tous les champs texte du contact, lancée en tapant (v1 :
// `contacts-table#debouncedSubmit`).
// Le champ suit l'adresse (?q=) : « Réinitialiser » ou « Précédent » le vident.
export function Recherche({ onChercher, testId }: { onChercher: (q: string) => void; testId: string }) {
  const [params] = useSearchParams();
  const valeur = params.get("q") ?? "";
  const [texte, setTexte] = useState(valeur);
  const minuteur = useRef<number | undefined>(undefined);
  useEffect(() => setTexte(valeur), [valeur]);
  useEffect(() => () => window.clearTimeout(minuteur.current), []);
  return (
    <input
      type="search"
      value={texte}
      aria-label="Rechercher dans tous les champs"
      placeholder="Rechercher dans tous les champs…"
      autoComplete="off"
      data-testid={testId}
      onChange={(e) => {
        const q = e.target.value;
        setTexte(q);
        window.clearTimeout(minuteur.current);
        minuteur.current = window.setTimeout(() => onChercher(q.trim()), 300);
      }}
      className="min-h-11 w-full min-w-0 rounded-full border border-encre/20 bg-white px-4 text-[15px] text-encre placeholder:text-texte-discret focus:outline-2 focus:outline-prune sm:w-auto sm:min-w-52 sm:max-w-xs sm:flex-1"
    />
  );
}

// « Réinitialiser » vide les filtres puis rend le focus à la recherche (le
// bouton, lui, disparaît avec les filtres). `garder` nomme les paramètres qui
// ne sont pas des filtres (la famille regardée des Contacts).
export function BarreFiltres({ children, actifs, garder = [] }: { children: ReactNode; actifs: boolean; garder?: string[] }) {
  const [params, setParams] = useSearchParams();
  const barre = useRef<HTMLDivElement>(null);
  return (
    <div ref={barre} role="search" aria-label="Filtres" className="flex flex-wrap items-center gap-2">
      {children}
      {actifs && (
        <button
          type="button"
          onClick={() => {
            const p = new URLSearchParams();
            garder.forEach((cle) => {
              const v = params.get(cle);
              if (v) p.set(cle, v);
            });
            setParams(p);
            barre.current?.querySelector<HTMLInputElement>("input[type=search]")?.focus();
          }}
          className={`inline-flex min-h-11 shrink-0 items-center whitespace-nowrap px-2 text-sm text-encre-douce underline underline-offset-2 hover:text-encre ${focus}`}
        >
          Réinitialiser
        </button>
      )}
    </div>
  );
}
