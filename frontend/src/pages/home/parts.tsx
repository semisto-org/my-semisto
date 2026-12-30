import type { ReactNode } from "react";
import { FOCUS } from "../../ui/Button";
import { Chip } from "../../ui/Chip";
import { TextLink } from "../../ui/Navigation";

// What the cards of the home page share (mockup « Ma journée », 2026-12-30): the
// same padding, the same heading row, the same separator between lines.

export const homeCard = "px-4! py-4! md:px-[26px]! md:pt-5! md:pb-3!";
export const line = "border-t border-encre/10";
export const muted = "m-0 text-secondaire text-texte-discret";
export const actionLook = "flex-none text-courant font-bold text-prune underline underline-offset-2 group-hover:text-encre";

export const plural = (n: number, one: string, many: string) => (n > 1 ? many : one);

export function CardHead({ id, title, children }: { id: string; title: ReactNode; children?: ReactNode }) {
  return (
    <div className="mb-2 flex min-h-11 flex-wrap items-center justify-between gap-x-3 md:min-h-[38px]">
      <h2 id={id} className="m-0 text-h2 font-black leading-tight text-encre">
        {title}
      </h2>
      {children}
    </div>
  );
}

export function HeadLink({ to, children }: { to: string; children: ReactNode }) {
  return (
    <TextLink to={to} className={`inline-flex min-h-11 items-center text-courant md:min-h-8 ${FOCUS}`}>
      {children}
    </TextLink>
  );
}

// The name of the line's hub, only when the person has several.
export function HubPill({ name }: { name: string | null }) {
  if (!name) return null;
  return (
    <>
      {" "}
      <Chip className="ml-1 py-0">{name}</Chip>
    </>
  );
}
