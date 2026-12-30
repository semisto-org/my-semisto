import { useEffect, useRef, useState, type ReactNode } from "react";
import { Link, useLocation, useNavigate } from "react-router";
import { usePolls, type SummaryPoll } from "../../api/polls";
import { Icon } from "../../ui/Icon";
import { button as buttonClass, createButton as createButtonClass, card as cardClass, focus } from "../academy/AcademyLayout";

// Outils d'équipe › Sondages, d'après l'écran v1 `/team-tools/polls` : la
// liste des sondages du hub, les plus récents d'abord, avec leur sorte, leur
// état, leurs lignes, leur échéance et le nombre de réponses. Tout membre du
// hub la lit. Comme en v1, chaque ligne porte l'icône de sa sorte, et un
// sondage clôturé s'efface un peu (fond et titre adoucis plutôt qu'une
// opacité, pour garder le contraste des textes).

export const arianeLink = `inline-flex min-h-11 items-center font-bold text-prune underline ${focus}`;

// Le fil d'Ariane des Outils d'équipe : leur page est dans l'app (`/app/tools`).
export function Ariane({ outils: tools, children }: { outils: string; children: ReactNode }) {
  return (
    <nav aria-label="Fil d'Ariane" className="text-sm text-texte-discret">
      <ol className="m-0 flex list-none flex-wrap items-center gap-x-2 p-0">
        <li>
          {tools.startsWith("/app") ? (
            <Link to={toApp(tools)} className={arianeLink}>
              Outils d'équipe
            </Link>
          ) : (
            <a href={tools} className={arianeLink}>
              Outils d'équipe
            </a>
          )}
        </li>
        <li aria-hidden="true">›</li>
        {children}
      </ol>
    </nav>
  );
}

// Les adresses de l'API sont celles du navigateur (`/app/…`) ; le routeur,
// monté sous `/app`, les veut sans ce préfixe.
export const toApp = (url: string) => url.replace(/^\/app(?=\/|$)/, "") || "/";

export function State({ ouvert: open, libelle: label }: { ouvert: boolean; libelle: string }) {
  return (
    <span
      className={`inline-flex flex-none items-center rounded-full px-2 py-0.5 text-xs font-semibold ${
        open ? "bg-tuile-pousse text-ton-succes" : "bg-encre/5 text-encre-douce"
      }`}
      data-testid="sondage-etat"
    >
      {label}
    </span>
  );
}

export function Polls() {
  const query = usePolls();
  const title = useRef<HTMLHeadingElement>(null);
  const location = useLocation();
  const navigate = useNavigate();
  // Après une suppression, la fiche revient ici avec son message. Il est
  // posé après coup dans la zone déjà là (les lecteurs d'écran l'annoncent),
  // puis retiré de l'historique : un rechargement ne le rejoue pas.
  const [announcement, setAnnouncement] = useState("");
  const back = useRef((location.state as { annonce?: string } | null)?.annonce ?? "");
  useEffect(() => {
    if (!back.current) return;
    const message = back.current;
    back.current = "";
    navigate(`${location.pathname}${location.search}`, { replace: true, state: null });
    setAnnouncement(message);
    title.current?.focus();
  }, []); // eslint-disable-line react-hooks/exhaustive-deps
  const d = query.data;

  return (
    <div className="flex min-w-0 max-w-page flex-col gap-6">
      <Ariane outils={d?.actions.outils ?? "/app/tools"}>
        <li>
          <span aria-current="page">Sondages</span>
        </li>
      </Ariane>

      <header className="flex flex-wrap items-end justify-between gap-4">
        <div className="flex min-w-0 flex-col gap-1">
          <h1 ref={title} tabIndex={-1} className="m-0 text-[clamp(2rem,6vw,2.9rem)] font-black leading-tight text-encre focus:outline-none">
            Sondages
          </h1>
          {d?.sous_titre && (
            <p className="m-0 text-encre-douce" data-testid="sondages-sous-titre">
              {d.sous_titre}
            </p>
          )}
        </div>
        {d && (
          <Link to={toApp(d.actions.nouveau)} className={createButtonClass} data-testid="nouveau-sondage">
            <span aria-hidden="true">+</span>Nouveau sondage
          </Link>
        )}
      </header>

      <p role="status" className="m-0 text-sm font-semibold text-ton-succes empty:sr-only" data-testid="sondages-annonce">
        {announcement}
      </p>

      {query.isPending ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement…
        </p>
      ) : query.isError && !d ? (
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">Impossible de charger les sondages.</p>
          <button
            type="button"
            onClick={() => {
              void query.refetch().then(() => title.current?.focus());
            }}
            className={`${buttonClass} bg-encre text-white`}
          >
            Réessayer
          </button>
        </div>
      ) : d && d.sondages.length > 0 ? (
        <section aria-labelledby="sondages-compte" className="flex flex-col gap-2">
          <h2 id="sondages-compte" className="m-0 text-sm font-normal text-texte-discret" data-testid="sondages-compte">
            {d.compte}
          </h2>
          <ul className={`${cardClass} m-0 list-none overflow-hidden p-0`} data-testid="sondages">
            {d.sondages.map((s) => (
              <Row key={s.id} s={s} />
            ))}
          </ul>
        </section>
      ) : d ? (
        <div className={`${cardClass} p-6`} data-testid="sondages-vide">
          <h2 className="m-0 text-lg font-black text-encre">Aucun sondage pour l'instant</h2>
          <p className="mb-4 mt-2 text-encre-douce">Un sondage aide à trouver la date qui convient au plus grand nombre, ou à recueillir l'avis de chacun·e.</p>
          <Link to={toApp(d.actions.nouveau)} className={`${buttonClass} bg-encre text-white`}>
            <span aria-hidden="true">+</span>Nouveau sondage
          </Link>
        </div>
      ) : null}
    </div>
  );
}

function Row({ s }: { s: SummaryPoll }) {
  const details = [s.sorte_libelle, s.lignes_libelle, s.jusqu_au].filter(Boolean).join(" · ");
  return (
    <li
      className={`relative flex flex-wrap items-center gap-x-4 gap-y-1 border-b border-encre/5 px-4 py-3 last:border-0 ${
        s.ouvert ? "hover:bg-survol-liste" : "bg-fond-vide hover:bg-survol-liste"
      }`}
      data-testid="sondage"
      data-closed={s.ouvert ? undefined : ""}
    >
      <span
        aria-hidden="true"
        className={`flex size-9 flex-none items-center justify-center rounded-xl ${s.ouvert ? "bg-tuile-lavande text-prune" : "bg-encre/5 text-texte-discret"}`}
        data-testid="sondage-icone"
        data-sort-of={s.sorte}
      >
        <Icon name={s.sorte === "dates" ? "agenda" : "messaging"} size={18} />
      </span>
      <div className="min-w-0 flex-1">
        <div className="flex flex-wrap items-center gap-2">
          <Link
            to={`/tools/polls/${s.id}`}
            className={`min-w-0 [overflow-wrap:anywhere] font-bold no-underline ${s.ouvert ? "text-encre" : "text-encre-douce"} after:absolute after:inset-0 after:content-[''] hover:underline focus-visible:outline-none focus-visible:after:outline-2 focus-visible:after:-outline-offset-2 focus-visible:after:outline-prune`}
            data-testid="sondage-titre"
          >
            {s.titre}
          </Link>
          <State ouvert={s.ouvert} libelle={s.etat_libelle} />
        </div>
        <p className="m-0 mt-0.5 [overflow-wrap:anywhere] text-sm text-texte-discret">{details}</p>
      </div>
      <span className="flex-none text-sm tabular-nums text-texte-discret" data-testid="sondage-reponses">
        {s.reponses_libelle}
      </span>
    </li>
  );
}
