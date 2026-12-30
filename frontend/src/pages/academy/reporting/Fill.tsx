import type { ReactNode } from "react";
import { useAcademyFill, type FillGroup, type FillRow, type AcademyFill } from "../../../api/academyReporting";
import { ChromeReporting, AppLink, Badge, WithoutRate, Tile, card as cardClass, focus, plural, rate } from "./Shared";
import { Empty } from "../../../ui/Empty";

// Reporting › Remplissage, d'après l'écran v1 `/academio/reporting` : « est-ce que
// ça se remplit ? ». En tête, les totaux du hub ; puis les activités groupées par
// type (chaque groupe porte son propre remplissage), dans l'ordre des dates. Une
// activité annulée reste visible, barrée et marquée « Annulée ». Lecture seule :
// chaque chiffre est celui du service v1 (Academio::Remplissage).

export function Fill() {
  return (
    <ChromeReporting subtab="filling" query={useAcademyFill} load="Chargement du remplissage…">
      {(r) => <Content r={r} />}
    </ChromeReporting>
  );
}

function Content({ r }: { r: AcademyFill }) {
  if (r.groupes.length === 0) {
    return (
      <div className={`${cardClass} flex flex-col gap-2 p-6`} data-testid="vide">
        <h2 className="m-0 text-xl font-black text-encre">Rien à agréger pour l'instant</h2>
        <p className="m-0 text-encre-douce">Crée une activité de formation (projet Academy) dans ce hub pour voir ses chiffres apparaître ici.</p>
      </div>
    );
  }
  const t = r.totaux;
  return (
    <div className="flex min-w-0 flex-col gap-6">
      <section aria-labelledby="remplissage-totaux">
        <h2 id="remplissage-totaux" className="sr-only">
          Totaux du hub
        </h2>
        <dl className="m-0 grid grid-cols-2 gap-3 lg:grid-cols-4" data-testid="totaux">
          <Tile libelle="Activités actives" valeur={String(t.activites)} tint="text-prune" />
          <Tile libelle="Total inscrits" valeur={String(t.inscrits)} tint="text-prune" />
          <Tile libelle="Remplissage moyen" valeur={t.remplissage === null ? <span aria-hidden="true">–</span> : rate(t.remplissage)} tint="text-prune" aide={t.remplissage === null ? "Non calculable." : undefined} />
          <Tile libelle="Présence moyenne" valeur={t.presence === null ? <span aria-hidden="true">–</span> : rate(t.presence)} tint="text-prune" aide={t.presence === null ? "Non calculable." : undefined} />
        </dl>
      </section>

      {r.groupes.map((g) => (
        <Group key={g.type?.id ?? "sans-type"} g={g} />
      ))}

      <div className="flex flex-col items-start gap-1 text-sm leading-relaxed text-texte-discret">
        <p className="m-0">Les « places » sont celles déclarées sur l'activité ; à défaut, la somme des quotas de catégories.</p>
        <AppLink url={r.liens.finances} className={`inline-flex min-h-11 items-center font-bold text-prune underline underline-offset-2 ${focus}`}>
          L'argent attendu et encaissé est dans Finances.
        </AppLink>
      </div>
    </div>
  );
}

// Un taux en pourcentage, et sa barre (décorative) ; la barre du remplissage est
// bornée à 100 %, le chiffre ne l'est pas.
function Rate({ valeur: value, bound }: { valeur: number | null; bound: boolean }) {
  if (value === null) return <WithoutRate />;
  const width = Math.round((bound ? Math.min(value, 1) : value) * 100);
  return (
    <span className="inline-flex items-center gap-2 md:justify-end">
      <span aria-hidden="true" className="inline-block h-1.5 w-12 overflow-hidden rounded-full bg-encre/10">
        <span className="block h-full rounded-full bg-encre" style={{ width: `${width}%` }} />
      </span>
      <span className="font-bold tabular-nums text-encre">{rate(value)}</span>
    </span>
  );
}

// Un lieu qui est un lien de visio ne s'affiche pas tel quel (comme la frise et
// le Jour J) : le lien d'une séance ne fuit pas dans un tableau d'agrégats.
const online = (venue: string) => /^https?:\/\//i.test(venue.trim());

function RegistrantsOnSeats({ inscrits: registrants, places: seats }: { inscrits: number; places: number }) {
  return (
    <>
      {registrants}
      {seats > 0 && (
        <span className="text-texte-discret">
          <span aria-hidden="true"> / </span>
          <span className="sr-only"> sur </span>
          {seats}
        </span>
      )}
    </>
  );
}

const columnsClass = "grid grid-cols-2 gap-x-4 gap-y-2 md:grid-cols-[minmax(0,2fr)_minmax(0,1.3fr)_minmax(0,1fr)_minmax(0,0.9fr)_minmax(0,1fr)_minmax(0,0.6fr)_minmax(0,1fr)] md:items-baseline";
const columnLabelClass = "text-xs font-bold uppercase tracking-[0.08em] text-texte-discret md:sr-only";
const HEADERS = ["Dates", "Lieu", "Inscrits", "Remplissage", "Séances", "Présence"];

function Cell({ libelle: label, children, right = false }: { libelle: string; children: ReactNode; right?: boolean }) {
  return (
    <div className={`flex min-w-0 flex-col ${right ? "md:text-right" : ""}`}>
      <dt className={columnLabelClass}>{label}</dt>
      <dd className="m-0 tabular-nums text-encre [overflow-wrap:anywhere]">{children}</dd>
    </div>
  );
}

function Group({ g }: { g: FillGroup }) {
  const name = g.type?.nom ?? "Sans type";
  return (
    <section aria-labelledby={`groupe-${g.type?.id ?? "sans-type"}`} className={`${cardClass} overflow-hidden`} data-testid="groupe">
      <div className="flex flex-wrap items-center justify-between gap-x-4 gap-y-2 border-b border-encre/10 bg-encre/[.03] px-5 py-3">
        <h2 id={`groupe-${g.type?.id ?? "sans-type"}`} className="m-0 flex min-w-0 items-center gap-2 text-lg font-black text-encre">
          <Badge couleur={g.type?.couleur ?? null} />
          <span className="[overflow-wrap:anywhere]">{name}</span>
          <span className="text-sm font-normal text-texte-discret">
            {g.activites} {plural(g.activites, "activité", "activités")}
          </span>
        </h2>
        <dl className="m-0 flex flex-wrap items-center gap-x-5 gap-y-1 text-[15px]">
          <div className="flex items-baseline gap-1.5">
            <dt className="text-sm text-texte-discret">Inscrits</dt>
            <dd className="m-0 font-bold tabular-nums text-encre" data-testid="groupe-inscrits">
              <RegistrantsOnSeats inscrits={g.inscrits} places={g.places} />
            </dd>
          </div>
          <div className="flex items-baseline gap-1.5">
            <dt className="text-sm text-texte-discret">Remplissage</dt>
            <dd className="m-0">
              <Rate valeur={g.remplissage} bound />
            </dd>
          </div>
        </dl>
      </div>
      <div aria-hidden="true" className={`${columnsClass} hidden border-b border-encre/10 px-5 py-2 text-xs font-bold uppercase tracking-[0.08em] text-texte-discret md:grid`}>
        <span>Activité</span>
        {HEADERS.map((e, i) => (
          <span key={e} className={i >= 2 ? "text-right" : ""}>
            {e}
          </span>
        ))}
      </div>
      <ul className="m-0 list-none p-0">
        {g.lignes.map((l) => (
          <Row key={l.id} l={l} />
        ))}
      </ul>
    </section>
  );
}

function Row({ l }: { l: FillRow }) {
  return (
    <li className={`border-b border-encre/10 px-5 py-3 last:border-0 ${l.annulee ? "bg-encre/[.03]" : ""}`} data-testid="ligne" data-cancelled-item={l.annulee || undefined}>
      <dl className={`m-0 ${columnsClass}`}>
        <div className="col-span-2 min-w-0 md:col-span-1">
          <dt className="sr-only">Activité</dt>
          <dd className="m-0 flex flex-wrap items-center gap-x-2">
            <AppLink
              url={l.url}
              className={`inline-flex min-h-11 items-center font-bold underline-offset-2 hover:underline [overflow-wrap:anywhere] ${focus} ${
                l.annulee ? "text-texte-discret line-through decoration-encre/40" : "text-encre"
              }`}
            >
              {l.nom}
            </AppLink>
            {l.annulee && <span className="whitespace-nowrap rounded-full bg-encre/10 px-2 py-0.5 text-xs font-bold text-encre-douce">Annulée</span>}
          </dd>
        </div>
        <Cell libelle="Dates">{l.dates ?? <span className="text-texte-discret">Pas de date</span>}</Cell>
        <Cell libelle="Lieu">
          {l.lieu ? (
            online(l.lieu) ? (
              "En visio"
            ) : (
              l.lieu
            )
          ) : (
            <Empty />
          )}
        </Cell>
        <Cell libelle="Inscrits" right>
          <RegistrantsOnSeats inscrits={l.inscrits} places={l.places} />
          {l.en_attente_acompte > 0 && (
            <span className="block text-sm text-ton-attention">
              +{l.en_attente_acompte} en attente d'acompte
            </span>
          )}
        </Cell>
        <Cell libelle="Remplissage" right>
          <Rate valeur={l.remplissage} bound />
        </Cell>
        <Cell libelle="Séances" right>
          {l.seances}
        </Cell>
        <Cell libelle="Présence" right>
          <Rate valeur={l.presence} bound={false} />
        </Cell>
      </dl>
    </li>
  );
}
