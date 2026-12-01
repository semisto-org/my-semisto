import { Link } from "react-router";

export function Introuvable() {
  return (
    <section>
      <h1 className="text-3xl font-bold">Page introuvable</h1>
      <p className="mt-2">
        Cette page n'existe pas (ou plus). <Link to="/" className="underline">Retour à l'accueil</Link>
      </p>
    </section>
  );
}
