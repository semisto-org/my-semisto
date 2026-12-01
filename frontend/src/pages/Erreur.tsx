import { isRouteErrorResponse, useRouteError } from "react-router";

// Ce qui s'affiche quand un écran plante : jamais la page anglaise de React Router.
export function Erreur() {
  const error = useRouteError();
  const detail = isRouteErrorResponse(error) ? `${error.status} ${error.statusText}` : null;
  return (
    <main className="mx-auto max-w-xl px-6 py-16">
      <h1 className="text-3xl font-bold">Oups, cet écran a rencontré un problème</h1>
      <p className="mt-3">
        Recharge la page. Si ça recommence, signale-le avec ce que tu faisais juste avant.
      </p>
      {detail && <p className="mt-2 text-sm opacity-70">{detail}</p>}
      <p className="mt-6">
        <a href="/app" className="underline">Retour à l'accueil</a>
      </p>
    </main>
  );
}
