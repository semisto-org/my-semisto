import { useCallback, useEffect, useId, useRef, useState, type ReactNode } from "react";
import { focus } from "../academy/AcademyLayout";

// Ce que partagent les écrans Réglages d'Administratif (A24) : l'annonce des
// gestes, l'erreur d'un formulaire (focalisée, lue), les champs et leurs
// libellés, la confirmation d'un geste qui ne se défait pas.

export const field = `min-h-11 w-full rounded-xl border bg-white px-3 py-2 text-[15px] text-encre ${focus}`;
export const label = "flex min-w-0 flex-col gap-1 text-xs font-bold text-encre-douce";
export const secondaryButton = `inline-flex min-h-11 items-center justify-center rounded-full border border-encre/10 bg-white px-4 text-sm font-bold text-encre ${focus}`;
export const mainButton = `inline-flex min-h-11 items-center justify-center rounded-full bg-encre px-4 hover:bg-encre-douce text-sm font-bold text-white aria-disabled:opacity-50 ${focus}`;
export const dangerButton = `inline-flex min-h-11 items-center justify-center rounded-full border-2 border-alerte bg-white px-4 text-sm font-bold text-alerte aria-disabled:opacity-50 ${focus}`;

// L'annonce d'un geste réussi, dans une région toujours rendue. Une espace
// insécable alterne pour qu'un même message se relise.
export function useAnnouncement() {
  const [text, setText] = useState("");
  const tour = useRef(false);
  const announce = useCallback((t: string) => {
    tour.current = !tour.current;
    setText(tour.current ? t : `${t} `);
  }, []);
  return { text: text, announce };
}

export function Announcement({ text: text }: { text: string }) {
  return (
    <p role="status" className="sr-only" data-testid="annonce">
      {text}
    </p>
  );
}

// L'erreur d'un formulaire : un message, et le champ fautif s'il y en a un.
// Sans champ, le message prend le focus (tabIndex -1) à chaque refus, même
// répété ; avec un champ, c'est le champ, qui la cite par aria-describedby.
export function useError() {
  const id = useId();
  const [error, setError] = useState<{ text: string; fields: Record<string, string[]>; tour: number } | null>(null);
  const message = useRef<HTMLParagraphElement>(null);
  const fields = useRef<Record<string, HTMLElement | null>>({});
  useEffect(() => {
    if (!error) return;
    const faulty = Object.keys(error.fields)
      .map((c) => fields.current[c])
      .find(Boolean);
    (faulty ?? message.current)?.focus();
  }, [error]);
  const set = useCallback((text: string | null, byField: Record<string, string[]> = {}) => {
    setError((e) => (text ? { text: text, fields: byField, tour: (e?.tour ?? 0) + 1 } : null));
  }, []);
  // Les attributs d'un champ : sa référence (pour le focus) et son erreur.
  const attributes = (name: string) => {
    const faulty = !!error?.fields[name]?.length;
    return {
      ref: (el: HTMLElement | null) => {
        fields.current[name] = el;
      },
      "aria-invalid": faulty || undefined,
      "aria-describedby": faulty ? `${id}-${name}` : undefined,
    };
  };
  const under = (name: string) =>
    error?.fields[name]?.length ? (
      <span id={`${id}-${name}`} className="text-xs font-bold text-alerte">
        {error.fields[name].join(" ")}
      </span>
    ) : null;
  const block = error ? (
    <p key={error.tour} ref={message} tabIndex={-1} role="alert" className="m-0 text-sm font-bold text-alerte focus:outline-none" data-testid="erreur">
      {error.text}
    </p>
  ) : null;
  return { error: error, set, attributes, under, block };
}

// Une section titrée d'un écran Réglages ; le titre peut prendre le focus
// (retour après un geste dont le déclencheur a disparu).
export function Section({ title: title, id, account: account, help: help, children }: { title: string; id: string; account?: number; help?: ReactNode; children: ReactNode }) {
  return (
    <section aria-labelledby={id} className="flex min-w-0 flex-col gap-3">
      <div>
        <h2 id={id} tabIndex={-1} className="m-0 text-lg font-black text-encre focus:outline-none">
          {title}
          {account !== undefined && <span className="ml-2 text-sm font-bold text-texte-discret">{` ${account}`}</span>}
        </h2>
        {help && <p className="mb-0 mt-1 max-w-3xl text-sm text-texte-discret">{help}</p>}
      </div>
      {children}
    </section>
  );
}

// « 3 dépenses · 1 recette », ou « Aucune pièce ».
export function usage(expenses: number, revenues: number) {
  const parts = [];
  if (expenses) parts.push(`${expenses} ${expenses > 1 ? "dépenses" : "dépense"}`);
  if (revenues) parts.push(`${revenues} ${revenues > 1 ? "recettes" : "recette"}`);
  return parts.length ? parts.join(" · ") : "Aucune pièce";
}

// Une date ISO en jj/mm/aaaa.
export function date(iso: string | null) {
  if (!iso) return "–";
  const [a, m, j] = iso.slice(0, 10).split("-");
  return `${j}/${m}/${a}`;
}

export function period(from: string | null, to: string | null) {
  if (from && to) return `Du ${date(from)} au ${date(to)}`;
  return from || to ? date(from ?? to) : "–";
}

export function instant(iso: string) {
  return new Intl.DateTimeFormat("fr-BE", { dateStyle: "short", timeStyle: "short", timeZone: "Europe/Brussels" }).format(new Date(iso));
}
