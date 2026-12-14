import { useCallback, useEffect, useId, useRef, useState, type ReactNode } from "react";
import { focus } from "../academy/CadreAcademy";

// Ce que partagent les écrans Réglages d'Administratif (A24) : l'annonce des
// gestes, l'erreur d'un formulaire (focalisée, lue), les champs et leurs
// libellés, la confirmation d'un geste qui ne se défait pas.

export const champ = `min-h-11 w-full rounded-xl border bg-white px-3 py-2 text-[15px] text-encre ${focus}`;
export const etiquette = "flex min-w-0 flex-col gap-1 text-xs font-bold text-encre-douce";
export const boutonSecondaire = `inline-flex min-h-11 items-center justify-center rounded-full border border-encre/10 bg-white px-4 text-sm font-bold text-encre ${focus}`;
export const boutonPrincipal = `inline-flex min-h-11 items-center justify-center rounded-full bg-[var(--color-pole-heroes)] px-4 text-sm font-bold text-white aria-disabled:opacity-50 ${focus}`;
export const boutonDanger = `inline-flex min-h-11 items-center justify-center rounded-full border-2 border-alerte bg-white px-4 text-sm font-bold text-alerte aria-disabled:opacity-50 ${focus}`;

// L'annonce d'un geste réussi, dans une région toujours rendue. Une espace
// insécable alterne pour qu'un même message se relise.
export function useAnnonce() {
  const [texte, setTexte] = useState("");
  const tour = useRef(false);
  const annoncer = useCallback((t: string) => {
    tour.current = !tour.current;
    setTexte(tour.current ? t : `${t} `);
  }, []);
  return { texte, annoncer };
}

export function Annonce({ texte }: { texte: string }) {
  return (
    <p role="status" className="sr-only" data-testid="annonce">
      {texte}
    </p>
  );
}

// L'erreur d'un formulaire : un message, et le champ fautif s'il y en a un.
// Sans champ, le message prend le focus (tabIndex -1) à chaque refus, même
// répété ; avec un champ, c'est le champ, qui la cite par aria-describedby.
export function useErreur() {
  const id = useId();
  const [erreur, setErreur] = useState<{ texte: string; champs: Record<string, string[]>; tour: number } | null>(null);
  const message = useRef<HTMLParagraphElement>(null);
  const champs = useRef<Record<string, HTMLElement | null>>({});
  useEffect(() => {
    if (!erreur) return;
    const fautif = Object.keys(erreur.champs)
      .map((c) => champs.current[c])
      .find(Boolean);
    (fautif ?? message.current)?.focus();
  }, [erreur]);
  const poser = useCallback((texte: string | null, parChamp: Record<string, string[]> = {}) => {
    setErreur((e) => (texte ? { texte, champs: parChamp, tour: (e?.tour ?? 0) + 1 } : null));
  }, []);
  // Les attributs d'un champ : sa référence (pour le focus) et son erreur.
  const attributs = (nom: string) => {
    const fautif = !!erreur?.champs[nom]?.length;
    return {
      ref: (el: HTMLElement | null) => {
        champs.current[nom] = el;
      },
      "aria-invalid": fautif || undefined,
      "aria-describedby": fautif ? `${id}-${nom}` : undefined,
    };
  };
  const sous = (nom: string) =>
    erreur?.champs[nom]?.length ? (
      <span id={`${id}-${nom}`} className="text-xs font-bold text-alerte">
        {erreur.champs[nom].join(" ")}
      </span>
    ) : null;
  const bloc = erreur ? (
    <p key={erreur.tour} ref={message} tabIndex={-1} role="alert" className="m-0 text-sm font-bold text-alerte focus:outline-none" data-testid="erreur">
      {erreur.texte}
    </p>
  ) : null;
  return { erreur, poser, attributs, sous, bloc };
}

// Une section titrée d'un écran Réglages ; le titre peut prendre le focus
// (retour après un geste dont le déclencheur a disparu).
export function Section({ titre, id, compte, aide, children }: { titre: string; id: string; compte?: number; aide?: ReactNode; children: ReactNode }) {
  return (
    <section aria-labelledby={id} className="flex min-w-0 flex-col gap-3">
      <div>
        <h2 id={id} tabIndex={-1} className="m-0 text-lg font-black text-encre focus:outline-none">
          {titre}
          {compte !== undefined && <span className="ml-2 text-sm font-bold text-texte-discret">{` ${compte}`}</span>}
        </h2>
        {aide && <p className="mb-0 mt-1 max-w-3xl text-sm text-texte-discret">{aide}</p>}
      </div>
      {children}
    </section>
  );
}

// « 3 dépenses · 1 recette », ou « Aucune pièce ».
export function usage(depenses: number, recettes: number) {
  const parts = [];
  if (depenses) parts.push(`${depenses} ${depenses > 1 ? "dépenses" : "dépense"}`);
  if (recettes) parts.push(`${recettes} ${recettes > 1 ? "recettes" : "recette"}`);
  return parts.length ? parts.join(" · ") : "Aucune pièce";
}

// Une date ISO en jj/mm/aaaa.
export function date(iso: string | null) {
  if (!iso) return "–";
  const [a, m, j] = iso.slice(0, 10).split("-");
  return `${j}/${m}/${a}`;
}

export function periode(du: string | null, au: string | null) {
  if (du && au) return `Du ${date(du)} au ${date(au)}`;
  return du || au ? date(du ?? au) : "–";
}

export function instant(iso: string) {
  return new Intl.DateTimeFormat("fr-BE", { dateStyle: "short", timeStyle: "short", timeZone: "Europe/Brussels" }).format(new Date(iso));
}
