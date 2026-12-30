import { useEffect, useRef } from "react";
import { Link } from "react-router";
import { classesButton, ButtonContent } from "../ui/Button";

// La page introuvable : son titre prend le focus à l'arrivée (un lecteur
// d'écran entend où il est tombé), une phrase qui dit quoi faire et deux
// sorties de 44 px, comme les états vides du design system (audit design
// 2026-12-15, lot 4 : avant, une phrase grise en haut à gauche).
export function NotFound() {
  const title = useRef<HTMLHeadingElement>(null);
  useEffect(() => title.current?.focus(), []);
  return (
    <section className="mx-auto flex max-w-xl flex-col items-center gap-4 py-16 text-center">
      <span aria-hidden="true" className="inline-flex h-14 w-14 items-center justify-center rounded-full bg-tuile-lavande text-2xl text-prune">
        ?
      </span>
      <h1 ref={title} tabIndex={-1} className="m-0 focus:outline-none">
        Page introuvable
      </h1>
      <p className="m-0 text-encre-douce">Cette page n'existe pas (ou plus). Le lien est peut-être ancien, ou le contenu a été déplacé.</p>
      <div className="flex flex-wrap justify-center gap-2">
        <Link to="/" className={`${classesButton("primary")} min-h-11 md:min-h-0`}>
          <ButtonContent variant="primary">Retour à l'accueil</ButtonContent>
        </Link>
        <Link to="/search" className={`${classesButton("secondary")} min-h-11 md:min-h-0`}>
          <ButtonContent variant="secondary">Rechercher</ButtonContent>
        </Link>
      </div>
    </section>
  );
}
