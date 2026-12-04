import { useEffect, useRef } from "react";
import { Link } from "react-router";

// La page introuvable : son titre prend le focus à l'arrivée (un lecteur
// d'écran entend où il est tombé), le retour à l'accueil est une cible de 44 px.
export function Introuvable() {
  const titre = useRef<HTMLHeadingElement>(null);
  useEffect(() => titre.current?.focus(), []);
  return (
    <section>
      <h1 ref={titre} tabIndex={-1} className="text-3xl font-bold focus:outline-none">
        Page introuvable
      </h1>
      <p className="mt-2">
        Cette page n'existe pas (ou plus).{" "}
        <Link
          to="/"
          className="inline-flex min-h-11 items-center underline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-brand-600"
        >
          Retour à l'accueil
        </Link>
      </p>
    </section>
  );
}
