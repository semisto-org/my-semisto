import { useRef } from "react";
import { Link, useParams } from "react-router";
import { ApiError } from "../../api/client";
import { useMyNews } from "../../api/myNews";
import { RichText } from "../../components/RichText";
import { Echec, echecInitial } from "../../ui/Echec";
import { useFocusALArrivee } from "../projet/annonceDArrivee";

// Une nouvelle du mois en entier, d'après l'écran My Semisto
// (app/views/my_semisto/nouvelles/show.html.erb) : l'accueil n'en montre que le
// début (« Lire la suite ») ; ici, tout le message du fil du QG.

const lien = "inline-flex min-h-11 items-center font-bold text-brand-700 underline-offset-2 hover:underline focus-visible:outline-2 focus-visible:outline-brand-600";
const titreClasse = "m-0 text-[clamp(2rem,6vw,2.9rem)] font-black leading-tight text-brand-600 focus:outline-none [overflow-wrap:anywhere]";

export function NouvelleDuMois() {
  const { id } = useParams();
  const requete = useMyNews(Number(id));
  const titre = useRef<HTMLHeadingElement>(null);
  const n = requete.data;
  const introuvable = requete.error instanceof ApiError && requete.error.code === "not_found";
  const echec = echecInitial(requete);
  // Le focus va au titre à l'arrivée ; pendant « Réessayer », l'échec reste
  // monté (`ui/Echec`) et le focus avec lui.
  useFocusALArrivee(n ? `nouvelle-${n.id}` : echec ? "echec" : null, titre);

  return (
    <div className="flex max-w-2xl flex-col gap-5 pb-10">
      <p className="m-0">
        <Link to="/member" className={lien} data-testid="nouvelle-retour">
          ‹ Retour à l'accueil
        </Link>
      </p>
      {!n && !echec ? (
        <p role="status" className="m-0 text-loam-600">
          Chargement de la nouvelle…
        </p>
      ) : !n && introuvable ? (
        <h1 ref={titre} tabIndex={-1} className={titreClasse}>
          Nouvelle introuvable
        </h1>
      ) : !n ? (
        <>
          <h1 ref={titre} tabIndex={-1} className={titreClasse}>
            Les nouvelles du mois
          </h1>
          <Echec quoi="la nouvelle" requete={requete} testId="nouvelle-echec" />
        </>
      ) : (
        <article className="flex flex-col gap-1 rounded-2xl border border-loam-900/10 bg-white p-6 shadow-sm sm:p-8" data-testid="nouvelle">
          <p className="m-0 text-xs font-bold uppercase tracking-[.13em] text-feuille-700">Les nouvelles du mois</p>
          <h1 ref={titre} tabIndex={-1} className={titreClasse}>
            {n.title}
          </h1>
          <p className="m-0 text-sm text-loam-600">{n.byline}</p>
          <RichText html={n.body_html} level={2} className="mt-5 text-loam-800" />
        </article>
      )}
    </div>
  );
}
