import { useEffect, useRef, useState, type ReactNode } from "react";
import { Link, useLocation, useNavigate } from "react-router";
import { useSondages, type SondageResume } from "../../api/sondages";
import { Icon } from "../../ui/Icon";
import { bouton, carte, focus } from "../academy/CadreAcademy";

// Outils d'équipe › Sondages, d'après l'écran v1 `/team-tools/polls` : la
// liste des sondages du hub, les plus récents d'abord, avec leur sorte, leur
// état, leurs lignes, leur échéance et le nombre de réponses. Tout membre du
// hub la lit. Comme en v1, chaque ligne porte l'icône de sa sorte, et un
// sondage clôturé s'efface un peu (fond et titre adoucis plutôt qu'une
// opacité, pour garder le contraste des textes).

export const lienAriane = `inline-flex min-h-11 items-center font-bold text-brand-700 underline ${focus}`;

// Le fil d'Ariane des Outils d'équipe : leur page est dans l'app (`/app/outils`).
export function Ariane({ outils, children }: { outils: string; children: ReactNode }) {
  return (
    <nav aria-label="Fil d'Ariane" className="text-sm text-loam-600">
      <ol className="m-0 flex list-none flex-wrap items-center gap-x-2 p-0">
        <li>
          {outils.startsWith("/app") ? (
            <Link to={versApp(outils)} className={lienAriane}>
              Outils d'équipe
            </Link>
          ) : (
            <a href={outils} className={lienAriane}>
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
export const versApp = (url: string) => url.replace(/^\/app(?=\/|$)/, "") || "/";

export function Etat({ ouvert, libelle }: { ouvert: boolean; libelle: string }) {
  return (
    <span
      className={`inline-flex flex-none items-center rounded-full px-2 py-0.5 text-xs font-semibold ${
        ouvert ? "bg-success-50 text-success-700" : "bg-loam-900/5 text-loam-700"
      }`}
      data-testid="sondage-etat"
    >
      {libelle}
    </span>
  );
}

export function Sondages() {
  const requete = useSondages();
  const titre = useRef<HTMLHeadingElement>(null);
  const location = useLocation();
  const navigate = useNavigate();
  // Après une suppression, la fiche revient ici avec son message. Il est
  // posé après coup dans la zone déjà là (les lecteurs d'écran l'annoncent),
  // puis retiré de l'historique : un rechargement ne le rejoue pas.
  const [annonce, setAnnonce] = useState("");
  const retour = useRef((location.state as { annonce?: string } | null)?.annonce ?? "");
  useEffect(() => {
    if (!retour.current) return;
    const message = retour.current;
    retour.current = "";
    navigate(`${location.pathname}${location.search}`, { replace: true, state: null });
    setAnnonce(message);
    titre.current?.focus();
  }, []); // eslint-disable-line react-hooks/exhaustive-deps
  const d = requete.data;

  return (
    <div className="flex min-w-0 max-w-[1280px] flex-col gap-6">
      <Ariane outils={d?.actions.outils ?? "/app/outils"}>
        <li>
          <span aria-current="page">Sondages</span>
        </li>
      </Ariane>

      <header className="flex flex-wrap items-end justify-between gap-4">
        <div className="flex min-w-0 flex-col gap-1">
          <h1 ref={titre} tabIndex={-1} className="m-0 text-[clamp(2rem,6vw,2.9rem)] font-black leading-tight text-brand-800 focus:outline-none">
            Sondages
          </h1>
          {d?.sous_titre && (
            <p className="m-0 text-loam-700" data-testid="sondages-sous-titre">
              {d.sous_titre}
            </p>
          )}
        </div>
        {d && (
          <Link to={versApp(d.actions.nouveau)} className={`${bouton} bg-encre text-white`} data-testid="nouveau-sondage">
            Nouveau sondage
          </Link>
        )}
      </header>

      <p role="status" className="m-0 text-sm font-semibold text-lichen-700 empty:sr-only" data-testid="sondages-annonce">
        {annonce}
      </p>

      {requete.isPending ? (
        <p role="status" className="m-0 text-loam-600">
          Chargement…
        </p>
      ) : requete.isError && !d ? (
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">Impossible de charger les sondages.</p>
          <button
            type="button"
            onClick={() => {
              void requete.refetch().then(() => titre.current?.focus());
            }}
            className={`${bouton} bg-brand-600 text-white`}
          >
            Réessayer
          </button>
        </div>
      ) : d && d.sondages.length > 0 ? (
        <section aria-labelledby="sondages-compte" className="flex flex-col gap-2">
          <h2 id="sondages-compte" className="m-0 text-sm font-normal text-loam-600" data-testid="sondages-compte">
            {d.compte}
          </h2>
          <ul className={`${carte} m-0 list-none overflow-hidden p-0`} data-testid="sondages">
            {d.sondages.map((s) => (
              <Ligne key={s.id} s={s} />
            ))}
          </ul>
        </section>
      ) : d ? (
        <div className={`${carte} p-6`} data-testid="sondages-vide">
          <h2 className="m-0 text-lg font-black text-loam-900">Aucun sondage pour l'instant</h2>
          <p className="mb-4 mt-2 text-loam-700">Un sondage aide à trouver la date qui convient au plus grand nombre, ou à recueillir l'avis de chacun·e.</p>
          <Link to={versApp(d.actions.nouveau)} className={`${bouton} bg-encre text-white`}>
            Nouveau sondage
          </Link>
        </div>
      ) : null}
    </div>
  );
}

function Ligne({ s }: { s: SondageResume }) {
  const details = [s.sorte_libelle, s.lignes_libelle, s.jusqu_au].filter(Boolean).join(" · ");
  return (
    <li
      className={`relative flex flex-wrap items-center gap-x-4 gap-y-1 border-b border-loam-900/5 px-4 py-3 last:border-0 ${
        s.ouvert ? "hover:bg-loam-900/[.02]" : "bg-loam-50 hover:bg-loam-100"
      }`}
      data-testid="sondage"
      data-ferme={s.ouvert ? undefined : ""}
    >
      <span
        aria-hidden="true"
        className={`flex size-9 flex-none items-center justify-center rounded-xl ${s.ouvert ? "bg-brand-50 text-brand-700" : "bg-loam-900/5 text-loam-600"}`}
        data-testid="sondage-icone"
        data-sorte={s.sorte}
      >
        <Icon name={s.sorte === "dates" ? "agenda" : "messagerie"} size={18} />
      </span>
      <div className="min-w-0 flex-1">
        <div className="flex flex-wrap items-center gap-2">
          <Link
            to={`/outils/sondages/${s.id}`}
            className={`min-w-0 [overflow-wrap:anywhere] font-bold no-underline ${s.ouvert ? "text-loam-900" : "text-loam-700"} after:absolute after:inset-0 after:content-[''] hover:underline focus-visible:outline-none focus-visible:after:outline-2 focus-visible:after:-outline-offset-2 focus-visible:after:outline-brand-600`}
            data-testid="sondage-titre"
          >
            {s.titre}
          </Link>
          <Etat ouvert={s.ouvert} libelle={s.etat_libelle} />
        </div>
        <p className="m-0 mt-0.5 [overflow-wrap:anywhere] text-sm text-loam-600">{details}</p>
      </div>
      <span className="flex-none text-sm tabular-nums text-loam-600" data-testid="sondage-reponses">
        {s.reponses_libelle}
      </span>
    </li>
  );
}
