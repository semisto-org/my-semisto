import { useSearchParams } from "react-router";
import { useDebit } from "../../api/rapports";
import { Echec } from "../../ui/Echec";
import { carte, CadreRapport, dateLongue, enEchec, saisie } from "./commun";

// « Débit » (v1 `reports/throughput`) : le travail créé et le travail terminé,
// jour par jour. C'est leur écart qui informe. Les barres sont en CSS, avec la
// même information en tableau pour qui ne les voit pas.

const NATURES: [string, string][] = [["all", "To-dos et cartes"], ["todo", "To-dos"], ["card", "Cartes"]];
const PERIODES: [number, string][] = [[7, "7 jours"], [30, "30 jours"], [90, "90 jours"]];

export function RapportDebit() {
  const [params, setParams] = useSearchParams();
  const kind = NATURES.some(([k]) => k === params.get("kind")) ? params.get("kind")! : "all";
  const jours = PERIODES.some(([j]) => String(j) === params.get("days")) ? Number(params.get("days")) : 30;
  const requete = useDebit(jours, kind);
  const d = requete.data;
  const ajouts = d?.series.reduce((s, p) => s + p.added, 0) ?? 0;
  const termines = d?.series.reduce((s, p) => s + p.completed, 0) ?? 0;
  const pic = Math.max(1, ...(d?.series ?? []).flatMap((p) => [p.added, p.completed]));
  const changer = (cle: string, valeur: string) => setParams((p) => { const n = new URLSearchParams(p); n.set(cle, valeur); return n; }, { replace: true });

  return (
    <CadreRapport titre="Débit" intro="Le travail créé et le travail terminé : on en crée plus qu'on n'en termine, ou l'inverse ?" pret={!!d} cle="debit" occupe={requete.isPlaceholderData}>
      <div className="flex flex-wrap gap-3">
        <label className="flex flex-col gap-1 text-sm font-bold text-encre">
          Type de travail
          <select value={kind} onChange={(e) => changer("kind", e.target.value)} className={saisie}>
            {NATURES.map(([k, l]) => <option key={k} value={k}>{l}</option>)}
          </select>
        </label>
        <label className="flex flex-col gap-1 text-sm font-bold text-encre">
          Période
          <select value={jours} onChange={(e) => changer("days", e.target.value)} className={saisie}>
            {PERIODES.map(([j, l]) => <option key={j} value={j}>{l}</option>)}
          </select>
        </label>
      </div>
      {enEchec(requete) ? (
        <Echec quoi="ce rapport" requete={requete} testId="rapports-echec" />
      ) : !d ? null : (
        <>
          <dl className="m-0 grid gap-4 sm:grid-cols-2">
            <div className={`${carte} p-5`}>
              <dt className="text-sm text-texte-discret">Créés</dt>
              <dd className="m-0 text-3xl font-black text-encre" data-testid="debit-crees">{ajouts}</dd>
            </div>
            <div className={`${carte} p-5`}>
              <dt className="text-sm text-texte-discret">Terminés</dt>
              <dd className="m-0 text-3xl font-black text-prune" data-testid="debit-termines">{termines}</dd>
            </div>
          </dl>
          <div className={`${carte} overflow-x-auto p-5`}>
            <div className="flex h-36 items-end gap-1" role="img" aria-label={`${ajouts} créés et ${termines} terminés sur ${d.days} jours. Le détail jour par jour est dans le tableau ci-dessous.`} data-testid="debit-graphique">
              {d.series.map((p) => (
                <div key={p.date} className="flex min-w-[8px] flex-1 flex-col justify-end gap-0.5" title={`${dateLongue(p.date)} : ${p.added} créés, ${p.completed} terminés`}>
                  <div className="rounded-t bg-encre" style={{ height: `${(p.completed * 100) / pic}%` }} />
                  <div className="rounded-t bg-piste-switch" style={{ height: `${(p.added * 100) / pic}%` }} />
                </div>
              ))}
            </div>
            <p className="m-0 mt-3 flex flex-wrap gap-x-4 text-sm text-encre-douce">
              <span className="inline-flex items-center gap-1.5"><span aria-hidden="true" className="h-2.5 w-2.5 rounded bg-piste-switch" />Créés</span>
              <span className="inline-flex items-center gap-1.5"><span aria-hidden="true" className="h-2.5 w-2.5 rounded bg-encre" />Terminés</span>
            </p>
          </div>
          <details className={`${carte} p-4`}>
            <summary className="inline-flex min-h-11 cursor-pointer items-center font-bold text-encre">Voir le détail jour par jour</summary>
            <table className="mt-2 w-full text-left text-sm">
              <thead>
                <tr className="text-texte-discret">
                  <th scope="col" className="py-1 font-bold">Jour</th>
                  <th scope="col" className="py-1 text-right font-bold">Créés</th>
                  <th scope="col" className="py-1 text-right font-bold">Terminés</th>
                </tr>
              </thead>
              <tbody>
                {d.series.map((p) => (
                  <tr key={p.date}>
                    <th scope="row" className="py-1 font-normal">{dateLongue(p.date)}</th>
                    <td className="py-1 text-right">{p.added}</td>
                    <td className="py-1 text-right">{p.completed}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          </details>
        </>
      )}
    </CadreRapport>
  );
}
