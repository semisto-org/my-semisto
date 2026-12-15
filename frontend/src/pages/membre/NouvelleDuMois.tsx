import { useRef } from "react";
import { useParams } from "react-router";
import { ApiError } from "../../api/client";
import { useMyNews } from "../../api/myNews";
import { RichText } from "../../components/RichText";
import { Echec, echecInitial } from "../../ui/Echec";
import { Breadcrumb } from "../../ui/Navigation";
import { useFocusALArrivee } from "../projet/annonceDArrivee";

// Une nouvelle du mois en entier, d'après l'écran My Semisto
// (app/views/my_semisto/nouvelles/show.html.erb) : l'accueil n'en montre que le
// début (« Lire la suite ») ; ici, tout le message du fil du QG.

const titreClasse = "m-0 text-[clamp(2rem,6vw,2.9rem)] font-black leading-tight text-encre focus:outline-none [overflow-wrap:anywhere]";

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
    <div className="flex max-w-page flex-col gap-5 pb-10">
      <Breadcrumb
        items={[
          { libelle: "Accueil", to: "/" },
          { libelle: n?.title ?? (introuvable ? "Nouvelle introuvable" : "Les nouvelles du mois") },
        ]}
      />
      {!n && !echec ? (
        <p role="status" className="m-0 text-texte-discret">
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
        <article className="flex flex-col gap-1 rounded-2xl border border-encre/10 bg-white p-6 shadow-sm sm:p-8" data-testid="nouvelle">
          <p className="m-0 text-xs font-bold uppercase tracking-[.13em] text-ton-succes">Les nouvelles du mois</p>
          <h1 ref={titre} tabIndex={-1} className={titreClasse}>
            {n.title}
          </h1>
          <p className="m-0 text-sm text-texte-discret">{n.byline}</p>
          <RichText html={n.body_html} level={2} className="mt-5 text-encre" />
        </article>
      )}
    </div>
  );
}
