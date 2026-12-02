import { useMemo, useRef, useState } from "react";
import { Link, useParams, useSearchParams } from "react-router";
import { useMe } from "../../api/me";
import { useSommaire, type Lieu, type Ligne, type Sommaire } from "../../api/messagerie";
import { Fil, lienMessagerie } from "./Fil";

// La Messagerie v2, d'après l'écran v1 `/messaging` (« façon Slack ») : à gauche
// la colonne (non lus en tête, favoris, QG, canaux rangés par dossier, messages
// directs), à droite la conversation ouverte. Sur téléphone, l'une ou l'autre.
// La colonne reste montée quand on change de conversation : sa position de
// défilement est gardée, comme en v1.
//
// Le hub est celui de la session (comme en v1) ; avec plusieurs hubs, un
// sélecteur pose `?hub=` et chaque lien le garde.

const plat = (s: string) => s.normalize("NFD").replace(/\p{Diacritic}/gu, "").toLowerCase();

export function Messagerie() {
  const { lieu: lieuBrut, id: idBrut } = useParams();
  const [params, setParams] = useSearchParams();
  const hubParam = params.get("hub");
  const hubId = hubParam && /^\d+$/.test(hubParam) ? Number(hubParam) : null;
  const me = useMe();
  const sommaire = useSommaire(hubId);
  const titre = useRef<HTMLHeadingElement>(null);

  const lieu: Lieu | null = lieuBrut === "canal" || lieuBrut === "direct" ? lieuBrut : null;
  const id = Number(idBrut);
  const ouverte = lieu && Number.isInteger(id) && id > 0 ? { lieu, id } : null;
  const hubs = me.data?.hubs ?? [];

  return (
    <div className="flex max-w-[1280px] flex-col gap-4 md:flex-row md:gap-6">
      <div className={`flex min-w-0 flex-col gap-3 md:w-72 md:flex-none ${ouverte ? "hidden md:flex" : ""}`}>
        <h1 ref={titre} tabIndex={-1} className="m-0 text-[clamp(2rem,6vw,2.9rem)] font-black leading-tight text-brand-600 focus:outline-none">
          Messagerie
        </h1>
        {hubs.length > 1 && (
          <label className="flex flex-col gap-1 text-sm font-bold text-loam-600">
            Hub
            <select
              value={String(hubId ?? sommaire.data?.hub.id ?? me.data?.current_hub.id ?? "")}
              onChange={(e) => setParams({ hub: e.target.value })}
              className="min-h-11 rounded-lg border border-loam-900/15 bg-white px-3 text-[15px] font-normal text-loam-900 focus-visible:outline-2 focus-visible:outline-brand-600"
            >
              {hubs.map((h) => (
                <option key={h.id} value={h.id}>
                  {h.name}
                </option>
              ))}
            </select>
          </label>
        )}
        {sommaire.isPending ? (
          <p role="status" className="m-0 text-loam-500">
            Chargement des conversations…
          </p>
        ) : sommaire.isError && !sommaire.data ? (
          <div role="alert" className="flex flex-wrap items-center gap-3">
            <p className="m-0">Impossible de charger tes conversations.</p>
            <button
              type="button"
              onClick={() => void sommaire.refetch().finally(() => titre.current?.focus())}
              className="inline-flex min-h-11 items-center rounded-lg bg-brand-600 px-4 text-[15px] font-bold text-white focus-visible:outline-2 focus-visible:outline-brand-600"
            >
              Réessayer
            </button>
          </div>
        ) : (
          <Colonne s={sommaire.data} ouverte={ouverte} hub={hubParam} />
        )}
      </div>

      <div className={`min-w-0 flex-1 ${ouverte ? "" : "hidden md:block"}`}>
        {ouverte ? (
          <Fil key={`${hubId}-${ouverte.lieu}-${ouverte.id}`} hubId={hubId} hub={hubParam} lieu={ouverte.lieu} id={ouverte.id} />
        ) : (
          <div className="rounded-2xl border border-loam-900/10 bg-white p-6">
            <h2 className="m-0 text-xl font-black text-brand-800">Choisis un canal ou une conversation</h2>
            <p className="mb-0 mt-2 text-loam-700">
              Les canaux sont les salons Chat de tes projets, rangés par dossier. Les messages directs sont tes conversations privées.
            </p>
          </div>
        )}
      </div>
    </div>
  );
}

const nonLus = (n: number) => `${n} message${n > 1 ? "s" : ""} non lu${n > 1 ? "s" : ""}`;

function Colonne({ s, ouverte, hub }: { s: Sommaire; ouverte: { lieu: Lieu; id: number } | null; hub: string | null }) {
  const [recherche, setRecherche] = useState("");
  const motif = plat(recherche.trim());
  const garde = <T extends Ligne>(lignes: T[]) => (motif ? lignes.filter((l) => plat(l.nom).includes(motif)) : lignes);

  const groupes = useMemo(() => {
    const g: { cle: string; titre: string; couleur?: string | null; etoile?: boolean; lignes: Ligne[] }[] = [];
    g.push({ cle: "non-lus", titre: "Non lus", lignes: s.non_lus });
    g.push({ cle: "favoris", titre: "Favoris", etoile: true, lignes: s.favoris });
    if (s.qg) g.push({ cle: "qg", titre: s.qg.titre, couleur: "var(--color-brand-600)", lignes: s.qg.canaux });
    for (const section of s.sections) g.push({ cle: section.cle, titre: section.titre ?? "Autres canaux", couleur: section.couleur, lignes: section.canaux });
    return g;
  }, [s]);

  const visibles = groupes.map((g) => ({ ...g, lignes: garde(g.lignes) })).filter((g) => g.lignes.length > 0);
  const directs = garde(s.directs);
  const rien = motif && visibles.length === 0 && directs.length === 0;

  return (
    <nav aria-label="Conversations" className="flex flex-col gap-1">
      <label className="flex items-center">
        <span className="sr-only">Rechercher un canal ou une personne</span>
        <input
          type="search"
          value={recherche}
          onChange={(e) => setRecherche(e.target.value)}
          placeholder="Aller à…"
          className="min-h-11 w-full rounded-lg border border-loam-900/15 bg-white px-3 text-[15px] text-loam-900 placeholder:text-loam-500 focus-visible:outline-2 focus-visible:outline-brand-600"
        />
      </label>
      <p role="status" className="sr-only">
        {rien ? `Aucune conversation ne correspond à « ${recherche.trim()} ».` : ""}
      </p>

      <ul className="m-0 mt-2 list-none p-0">
        <li>
          <a href={`/messaging/saved`} className={`${classeLigne} text-loam-700`}>
            <span className="min-w-0 flex-1 truncate">Gardés de côté</span>
            {s.gardes_a_traiter > 0 && (
              <span className="flex-none rounded-full bg-loam-200 px-1.5 text-xs font-bold leading-5 text-loam-700">
                {s.gardes_a_traiter}
                <span className="sr-only"> à traiter</span>
              </span>
            )}
          </a>
        </li>
        {s.fils_non_lus !== null && (
          <li>
            <a href="/messaging/threads" className={`${classeLigne} ${s.fils_non_lus > 0 ? "font-bold text-loam-900" : "text-loam-700"}`}>
              <span className="min-w-0 flex-1 truncate">Fils</span>
              {s.fils_non_lus > 0 && <Pastille n={s.fils_non_lus} />}
            </a>
          </li>
        )}
      </ul>

      {rien && <p className="m-0 px-2 text-sm text-loam-600">Aucune conversation ne correspond à « {recherche.trim()} ».</p>}

      {visibles.map((g) => (
        <section key={g.cle} aria-labelledby={`messagerie-${g.cle}`}>
          <h2 id={`messagerie-${g.cle}`} className="mb-1 mt-4 flex items-center gap-1.5 px-2 text-xs font-bold text-loam-600">
            {g.etoile && (
              <span aria-hidden="true" className="text-humus-400">
                ★
              </span>
            )}
            {g.couleur && <span aria-hidden="true" className="inline-block h-2.5 w-2.5 flex-none rounded-full" style={{ background: g.couleur }} />}
            <span className="truncate [overflow-wrap:anywhere]">{g.titre}</span>
          </h2>
          <ul className="m-0 list-none p-0">
            {g.lignes.map((l) => (
              <LienConversation key={`${l.lieu}-${l.id}`} l={l} ouverte={ouverte} hub={hub} />
            ))}
          </ul>
        </section>
      ))}

      {!motif && s.aucun_canal && (
        <p className="m-0 mt-4 px-2 text-sm text-loam-600">Aucun canal pour l'instant. Les salons Chat des projets dont tu es membre apparaîtront ici.</p>
      )}

      <section aria-labelledby="messagerie-directs">
        <div className="mb-1 mt-4 flex items-center justify-between gap-2 px-2">
          <h2 id="messagerie-directs" className="m-0 text-xs font-bold text-loam-600">
            Messages directs
          </h2>
          <a href="/messaging" className="text-xs font-bold text-brand-700 underline focus-visible:outline-2 focus-visible:outline-brand-600">
            Nouveau message direct
          </a>
        </div>
        <ul className="m-0 list-none p-0">
          {directs.map((l) => (
            <LienConversation key={`direct-${l.id}`} l={l} ouverte={ouverte} hub={hub} />
          ))}
        </ul>
        {!motif && s.aucun_direct && <p className="m-0 px-2 text-sm text-loam-600">Aucun message direct pour l'instant.</p>}
      </section>
    </nav>
  );
}

const classeLigne =
  "flex min-h-11 items-center gap-2 rounded-lg px-2 text-[15px] no-underline hover:bg-loam-100 focus-visible:outline-2 focus-visible:outline-brand-600";

function Pastille({ n }: { n: number }) {
  return (
    <span className="flex-none rounded-full bg-brand-600 px-1.5 text-xs font-bold leading-5 text-white">
      <span aria-hidden="true">{n}</span>
      <span className="sr-only">{nonLus(n)}</span>
    </span>
  );
}

function LienConversation({ l, ouverte, hub }: { l: Ligne; ouverte: { lieu: Lieu; id: number } | null; hub: string | null }) {
  const courant = ouverte?.lieu === l.lieu && ouverte.id === l.id;
  const gras = l.non_lus > 0 && !l.sourdine && !courant;
  const teinte = courant ? "bg-brand-100 font-bold text-brand-800" : l.sourdine ? "text-loam-400" : gras ? "font-bold text-loam-900" : "text-loam-700";
  return (
    <li>
      <Link to={lienMessagerie(l.lieu, l.id, hub)} aria-current={courant ? "page" : undefined} className={`${classeLigne} ${teinte}`}>
        <span aria-hidden="true" className="w-4 flex-none text-center opacity-70">
          {l.lieu === "canal" ? "#" : "@"}
        </span>
        <span className="min-w-0 flex-1 truncate">{l.nom}</span>
        {l.sourdine && <span className="sr-only"> (en sourdine)</span>}
        {gras && <Pastille n={l.non_lus} />}
      </Link>
    </li>
  );
}
