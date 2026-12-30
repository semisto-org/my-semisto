import { useRef } from "react";
import { Link } from "react-router";
import { ApiError } from "../../api/client";
import { useReview } from "../../api/marketplaceReview";
import { useAnnouncer } from "../../lib/announce";
import { Failure, initialFailure } from "../../ui/Failure";
import { Breadcrumb } from "../../ui/Navigation";
import { NotFound } from "../NotFound";
import { useFocusToArrival } from "../project/arrivalAnnouncement";
import { ModerationActions } from "./ModerationActions";

// La file « À relire » de la marketplace (v2), d'après la v1
// /my/marketplace/review : les annonces en ligne que la modération n'a pas
// encore relues, des autres membres, la plus ancienne d'abord. Valider ou
// retirer avec un motif ; la file se vide au fil des gestes. Réservé aux
// modérateurs et aux admins du hub.

export function Review() {
  const query = useReview();
  const title = useRef<HTMLHeadingElement>(null);
  const [message, announce] = useAnnouncer();
  useFocusToArrival(query.data ? "relecture" : initialFailure(query) ? "relecture-echec" : null, title);
  const error = query.error instanceof ApiError ? query.error : null;
  if (error?.status === 404 && !query.data) return <NotFound />;
  const d = query.data;

  // Une annonce relue quitte la file : le focus revient au titre, et la phrase se dit.
  const done = (notice: string) => {
    announce(notice);
    title.current?.focus();
  };

  return (
    <div className="flex max-w-4xl flex-col gap-4 pb-10" data-testid="marketplace-review">
      <Breadcrumb items={[{ libelle: "Marketplace", to: "/marketplace" }, { libelle: d?.title ?? "Annonces à relire" }]} />
      <header className="flex flex-col gap-1">
        <h1 ref={title} tabIndex={-1} className="m-0 text-[clamp(1.9rem,5vw,2.5rem)] font-black leading-tight text-encre focus:outline-none">
          {d?.title ?? "Annonces à relire"}
        </h1>
        {d && <p className="m-0 max-w-2xl text-sm text-encre-douce">{d.hint}</p>}
      </header>
      <p role="status" className={message ? "m-0 rounded-xl bg-tuile-lavande px-4 py-3 text-sm text-encre" : "sr-only"} data-testid="marketplace-review-message">
        {message}
      </p>
      {d ? (
        d.listings.length === 0 ? (
          <p className="m-0 rounded-2xl border border-encre/10 bg-white p-6 text-sm text-texte-discret" data-testid="marketplace-review-empty">
            {d.empty}
          </p>
        ) : (
          <ul className="m-0 flex list-none flex-col gap-4 p-0" aria-label="Les annonces à relire">
            {d.listings.map((l) => (
              <li key={l.id} className="rounded-2xl border border-encre/10 bg-white p-5" data-testid="marketplace-review-item">
                <div className="flex flex-wrap items-start gap-4">
                  {l.photo_url && <img src={l.photo_url} alt="" className="h-24 w-32 flex-none rounded-lg object-cover" />}
                  <div className="min-w-0 flex-1">
                    <p className="m-0 text-xs text-texte-discret">
                      {l.kind_label} · Par {l.author.name} · {l.published_on}
                    </p>
                    <h2 className="m-0 mt-1 text-lg font-bold text-encre">
                      <Link to={`/marketplace/${l.id}`} className="hover:underline focus-visible:outline-2 focus-visible:outline-prune">
                        {l.title}
                      </Link>
                    </h2>
                    {l.price && <p className="m-0 mt-1 text-sm tabular-nums text-encre-douce">{l.price}</p>}
                    {l.excerpt && <p className="m-0 mt-2 text-sm text-encre-douce">{l.excerpt}</p>}
                  </div>
                </div>
                <div className="mt-4">
                  <ModerationActions id={l.id} validated={l.validated} onDone={done} />
                </div>
              </li>
            ))}
          </ul>
        )
      ) : initialFailure(query) ? (
        <Failure quoi="les annonces à relire" query={query} />
      ) : (
        <p role="status" className="m-0 text-texte-discret">
          Chargement…
        </p>
      )}
    </div>
  );
}
