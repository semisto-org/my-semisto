import { useEffect, useId, useRef, useState, type FormEvent } from "react";
import { useSearchParams } from "react-router";
import { useNovaUsage, type NovaUsage as Usage, type NovaUsageGroup, type NovaUsageRow } from "../../api/hubSettings";
import { useAnnouncer } from "../../lib/announce";
import { bouton, CadreReglages, champ, carte, etiquette, useAdminDuHub } from "./CadreReglages";

// « Nova : consommation » dans les Réglages du hub, d'après l'écran v1
// `/adminland/nova_usage` : ce que Nova a consommé dans CE hub sur une plage de
// dates (30 jours par défaut), en euros et en tokens. Le total, la tendance par
// jour, puis la ventilation par projet, conversation, modèle, tâche et
// utilisateur déclencheur. Les recherches web se comptent en requêtes, à côté
// des tokens. Admins du hub, comme la v1. Lecture seule.

const euros = (n: number) => new Intl.NumberFormat("fr-BE", { style: "currency", currency: "EUR" }).format(n);
const nombre = (n: number) => new Intl.NumberFormat("fr-BE").format(n);
const jour = (iso: string) => new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "long", year: "numeric" }).format(new Date(`${iso}T12:00:00`));

export function NovaUsage() {
  const admin = useAdminDuHub();
  const [params, setParams] = useSearchParams();
  const start = params.get("start_date");
  const end = params.get("end_date");
  const query = useNovaUsage(start, end, admin === true);
  return (
    <CadreReglages titre="Consommation de Nova" ecran="nova" admin={admin} requete={query}>
      {(d) => <Contenu d={d} onFilter={(s, e) => setParams({ start_date: s, end_date: e })} />}
    </CadreReglages>
  );
}

function Contenu({ d, onFilter }: { d: Usage; onFilter: (start: string, end: string) => void }) {
  const [annonce, annoncer] = useAnnouncer();
  const plage = `${d.start_date}/${d.end_date}`;
  const premiere = useRef(true);
  // Une nouvelle plage chargée est annoncée ; la première ne l'est pas.
  useEffect(() => {
    if (premiere.current) {
      premiere.current = false;
      return;
    }
    annoncer(`Consommation du ${jour(d.start_date)} au ${jour(d.end_date)} : ${nombre(d.total.count)} interactions, ${euros(d.total.cost_eur)}.`);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [plage]);

  return (
    <>
      <p className="m-0 max-w-2xl text-encre-douce" data-testid="nova-usage-rate">
        Coûts affichés en € au taux {String(d.eur_per_usd).replace(".", ",")} €/$ (tarifs Claude maintenus à la main). Seule la consommation de ce hub est comptée.
      </p>
      <p role="status" className="m-0 font-bold text-ton-succes empty:sr-only">
        {annonce}
      </p>
      <Filtre d={d} onFilter={onFilter} />
      <Totaux total={d.total} />
      <Tendance d={d} />
      <Tableau id="nova-usage-by-project" titre="Par projet" colonne="Projet" lignes={d.by_project} />
      <Tableau id="nova-usage-by-ping" titre="Par conversation" colonne="Message direct" lignes={d.by_ping} />
      <Tableau id="nova-usage-by-model" titre="Par modèle" colonne="Modèle" lignes={d.by_model} />
      <Tableau id="nova-usage-by-task" titre="Par tâche" colonne="Tâche" lignes={d.by_task} />
      <Tableau id="nova-usage-by-user" titre="Par utilisateur déclencheur" colonne="Utilisateur" lignes={d.by_user} />
    </>
  );
}

// La plage : deux dates et « Filtrer ». Le focus reste sur le bouton ; le
// résultat est annoncé par la région d'état de la page.
function Filtre({ d, onFilter }: { d: Usage; onFilter: (start: string, end: string) => void }) {
  const [debut, setDebut] = useState(d.start_date);
  const [fin, setFin] = useState(d.end_date);
  const idDebut = useId();
  const idFin = useId();
  // La plage réellement affichée (le serveur remet à l'endroit une plage
  // inversée et plafonne une plage trop longue) revient dans les champs.
  useEffect(() => {
    setDebut(d.start_date);
    setFin(d.end_date);
  }, [d.start_date, d.end_date]);
  const submit = (e: FormEvent) => {
    e.preventDefault();
    onFilter(debut, fin);
  };
  return (
    <form onSubmit={submit} className="flex flex-wrap items-end gap-3" aria-label="Plage de dates" data-testid="nova-usage-filter">
      <div className="flex flex-col gap-1">
        <label htmlFor={idDebut} className={etiquette}>
          Début
        </label>
        <input id={idDebut} type="date" value={debut} onChange={(e) => setDebut(e.target.value)} className={champ} data-testid="nova-usage-start" />
      </div>
      <div className="flex flex-col gap-1">
        <label htmlFor={idFin} className={etiquette}>
          Fin
        </label>
        <input id={idFin} type="date" value={fin} onChange={(e) => setFin(e.target.value)} className={champ} data-testid="nova-usage-end" />
      </div>
      <button type="submit" className={`${bouton} bg-encre text-white`} data-testid="nova-usage-submit">
        Filtrer
      </button>
    </form>
  );
}

function Totaux({ total }: { total: NovaUsageRow }) {
  const tuile = `${carte} p-5`;
  return (
    <section aria-label="Totaux" className="grid gap-4 sm:grid-cols-2 xl:grid-cols-4" data-testid="nova-usage-totals">
      <div className={tuile}>
        <p className="m-0 text-2xl font-black text-encre">{euros(total.cost_eur)}</p>
        <p className="m-0 mt-1 text-sm text-texte-discret">Coût total</p>
      </div>
      <div className={tuile}>
        <p className="m-0 text-2xl font-black text-encre">{nombre(total.total_tokens)}</p>
        <p className="m-0 mt-1 text-sm text-texte-discret">Total tokens</p>
      </div>
      <div className={tuile}>
        <p className="m-0 text-2xl font-black text-encre">{nombre(total.count)}</p>
        <p className="m-0 mt-1 text-sm text-texte-discret">Interactions</p>
      </div>
      <dl className={`${tuile} m-0 flex flex-col gap-1 text-sm`}>
        {(
          [
            ["Entrée", total.input],
            ["Sortie", total.output],
            ["Cache (écriture)", total.cache_creation],
            ["Cache (lecture)", total.cache_read],
          ] as const
        ).map(([nom, n]) => (
          <div key={nom} className="flex justify-between gap-2">
            <dt className="text-texte-discret">{nom}</dt>
            <dd className="m-0 font-bold">{nombre(n)}</dd>
          </div>
        ))}
        <div className="mt-1 flex justify-between gap-2 border-t border-encre/10 pt-1">
          <dt className="text-texte-discret">Recherches web</dt>
          <dd className="m-0 font-bold">{nombre(total.web_search)}</dd>
        </div>
      </dl>
    </section>
  );
}

// Un histogramme par jour : décoratif pour l'écran, résumé en une phrase pour
// le lecteur d'écran (le détail est dans les tableaux ci-dessous).
function Tendance({ d }: { d: Usage }) {
  const id = useId();
  const pic = d.by_day.find((j) => j.total_tokens === d.peak_tokens && d.peak_tokens > 0);
  const resume = pic
    ? `Tendance par jour du ${jour(d.start_date)} au ${jour(d.end_date)}. Pic le ${jour(pic.date)} : ${nombre(pic.total_tokens)} tokens.`
    : `Tendance par jour du ${jour(d.start_date)} au ${jour(d.end_date)}. Aucune consommation.`;
  return (
    <section aria-labelledby={id} className="flex flex-col gap-2">
      <h2 id={id} className="m-0 text-lg font-bold text-encre">
        Tendance par jour
      </h2>
      <div role="img" aria-label={resume} className={`${carte} flex h-36 items-end gap-0.5 overflow-x-auto p-4`} data-testid="nova-usage-trend">
        {d.by_day.map((j) => (
          <div
            key={j.date}
            className="min-w-[6px] flex-1 rounded-t bg-piste-switch"
            style={{ height: `${d.peak_tokens === 0 ? 0 : Math.round((j.total_tokens * 100) / d.peak_tokens)}%` }}
            title={`${jour(j.date)} : ${nombre(j.total_tokens)} tokens, ${euros(j.cost_eur)}`}
          />
        ))}
      </div>
      <p className="m-0 text-xs text-texte-discret">
        {jour(d.start_date)} → {jour(d.end_date)}
      </p>
    </section>
  );
}

function Tableau({ id, titre, colonne, lignes }: { id: string; titre: string; colonne: string; lignes: NovaUsageGroup[] }) {
  const idTitre = useId();
  const num = "px-4 py-2 text-right";
  return (
    <section id={id} aria-labelledby={idTitre} className="flex flex-col gap-2">
      <h2 id={idTitre} className="m-0 text-lg font-bold text-encre">
        {titre}
      </h2>
      <div className={`${carte} overflow-x-auto`}>
        <table className="w-full text-sm">
          <thead className="bg-encre/5 text-left text-xs text-encre-douce">
            <tr>
              <th scope="col" className="px-4 py-2">
                {colonne}
              </th>
              <th scope="col" className={num}>
                Interactions
              </th>
              <th scope="col" className={num}>
                Entrée
              </th>
              <th scope="col" className={num}>
                Sortie
              </th>
              <th scope="col" className={num}>
                Total tokens
              </th>
              <th scope="col" className={num}>
                Recherches web
              </th>
              <th scope="col" className={num}>
                Coût
              </th>
            </tr>
          </thead>
          <tbody>
            {lignes.length === 0 ? (
              <tr>
                <td colSpan={7} className="px-4 py-3 text-texte-discret">
                  Aucune consommation sur cette plage.
                </td>
              </tr>
            ) : (
              lignes.map((l) => (
                <tr key={String(l.key)} className="border-t border-encre/10">
                  <th scope="row" className="px-4 py-2 text-left font-bold text-encre">
                    {l.label ?? "(inconnu)"}
                  </th>
                  <td className={num}>{nombre(l.count)}</td>
                  <td className={num}>{nombre(l.input)}</td>
                  <td className={num}>{nombre(l.output)}</td>
                  <td className={num}>{nombre(l.total_tokens)}</td>
                  <td className={num}>{nombre(l.web_search)}</td>
                  <td className={`${num} font-bold`}>{euros(l.cost_eur)}</td>
                </tr>
              ))
            )}
          </tbody>
        </table>
      </div>
    </section>
  );
}
