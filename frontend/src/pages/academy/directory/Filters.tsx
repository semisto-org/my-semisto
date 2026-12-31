import { useEffect, useRef, useState, type ReactNode } from "react";
import { useSearchParams } from "react-router";
import { focus } from "./Layout";

// Les filtres d'une liste vivent dans l'adresse (?q=, ?type_id=, ?session_id=,
// ?tag_id=, ?page=), comme en v1 : un lien se partage, « Précédent » revient
// au filtre d'avant. Changer un filtre ramène à la première page.
export function useFilters() {
  const [params, setParams] = useSearchParams();
  const set = (key: string, value: string) => {
    setParams(
      (before) => {
        const p = new URLSearchParams(before);
        if (value) p.set(key, value);
        else p.delete(key);
        p.delete("page");
        return p;
      },
      { replace: key === "q" },
    );
  };
  return { params, set };
}

// La recherche dans tous les champs texte du contact, lancée en tapant (v1 :
// `contacts-table#debouncedSubmit`).
// Le champ suit l'adresse (?q=) : « Réinitialiser » ou « Précédent » le vident.
export function Search({ onSearch, testId }: { onSearch: (q: string) => void; testId: string }) {
  const [params] = useSearchParams();
  const value = params.get("q") ?? "";
  const [text, setText] = useState(value);
  const timer = useRef<number | undefined>(undefined);
  useEffect(() => setText(value), [value]);
  useEffect(() => () => window.clearTimeout(timer.current), []);
  return (
    <input
      type="search"
      value={text}
      aria-label="Rechercher dans tous les champs"
      placeholder="Rechercher dans tous les champs…"
      autoComplete="off"
      data-testid={testId}
      onChange={(e) => {
        const q = e.target.value;
        setText(q);
        window.clearTimeout(timer.current);
        timer.current = window.setTimeout(() => onSearch(q.trim()), 300);
      }}
      className="min-h-11 w-full min-w-0 rounded-full border border-encre/20 bg-white px-4 text-[15px] text-encre placeholder:text-texte-discret focus:outline-2 focus:outline-prune sm:w-auto sm:min-w-52 sm:max-w-xs sm:flex-1"
    />
  );
}

// « Réinitialiser » vide les filtres puis rend le focus à la recherche (le
// bouton, lui, disparaît avec les filtres). `garder` nomme les paramètres qui
// ne sont pas des filtres (la famille regardée des Contacts).
export function FilterBar({ children, active: active, keep = [] }: { children: ReactNode; active: boolean; keep?: string[] }) {
  const [params, setParams] = useSearchParams();
  const bar = useRef<HTMLDivElement>(null);
  return (
    <div ref={bar} role="search" aria-label="Filtres" className="flex flex-wrap items-center gap-2">
      {children}
      {active && (
        <button
          type="button"
          onClick={() => {
            const p = new URLSearchParams();
            keep.forEach((key) => {
              const v = params.get(key);
              if (v) p.set(key, v);
            });
            setParams(p);
            bar.current?.querySelector<HTMLInputElement>("input[type=search]")?.focus();
          }}
          className={`inline-flex min-h-11 shrink-0 items-center whitespace-nowrap px-2 text-sm text-encre-douce underline underline-offset-2 hover:text-encre ${focus}`}
        >
          Réinitialiser
        </button>
      )}
    </div>
  );
}
