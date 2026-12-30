import { useRef } from "react";
import { useParams } from "react-router";
import { ApiError } from "../../api/client";
import { useMyNews } from "../../api/myNews";
import { RichText } from "../../components/RichText";
import { Failure, initialFailure } from "../../ui/Failure";
import { Breadcrumb } from "../../ui/Navigation";
import { useFocusToArrival } from "../project/arrivalAnnouncement";

// Une nouvelle du mois en entier, d'après l'écran My Semisto
// (app/views/my_semisto/nouvelles/show.html.erb) : l'accueil n'en montre que le
// début (« Lire la suite ») ; ici, tout le message du fil du QG.

const classeTitleClass = "m-0 text-[clamp(2rem,6vw,2.9rem)] font-black leading-tight text-encre focus:outline-none [overflow-wrap:anywhere]";

export function MonthlyNews() {
  const { id } = useParams();
  const query = useMyNews(Number(id));
  const title = useRef<HTMLHeadingElement>(null);
  const n = query.data;
  const notFound = query.error instanceof ApiError && query.error.code === "not_found";
  const failure = initialFailure(query);
  // Le focus va au titre à l'arrivée ; pendant « Réessayer », l'échec reste
  // monté (`ui/Echec`) et le focus avec lui.
  useFocusToArrival(n ? `nouvelle-${n.id}` : failure ? "echec" : null, title);

  return (
    <div className="flex max-w-page flex-col gap-5 pb-10">
      <Breadcrumb
        items={[
          { libelle: "Accueil", to: "/" },
          { libelle: n?.title ?? (notFound ? "Nouvelle introuvable" : "Les nouvelles du mois") },
        ]}
      />
      {!n && !failure ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement de la nouvelle…
        </p>
      ) : !n && notFound ? (
        <h1 ref={title} tabIndex={-1} className={classeTitleClass}>
          Nouvelle introuvable
        </h1>
      ) : !n ? (
        <>
          <h1 ref={title} tabIndex={-1} className={classeTitleClass}>
            Les nouvelles du mois
          </h1>
          <Failure quoi="la nouvelle" query={query} testId="nouvelle-echec" />
        </>
      ) : (
        <article className="flex flex-col gap-1 rounded-2xl border border-encre/10 bg-white p-6 shadow-sm sm:p-8" data-testid="nouvelle">
          <p className="m-0 text-xs font-bold uppercase tracking-[.13em] text-ton-succes">Les nouvelles du mois</p>
          <h1 ref={title} tabIndex={-1} className={classeTitleClass}>
            {n.title}
          </h1>
          <p className="m-0 text-sm text-texte-discret">{n.byline}</p>
          <RichText html={n.body_html} level={2} className="mt-5 text-encre" />
        </article>
      )}
    </div>
  );
}
