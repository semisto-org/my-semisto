import { useRef, useState, type FormEvent } from "react";
import { useSearchParams } from "react-router";
import { useTimesheetReport, type TimesheetRow } from "../../api/reports";
import { Failure } from "../../ui/Failure";
import { SearchableList } from "../../ui/SearchableList";
import { hours, RatioHours } from "../../ui/HoursRatio";
import { button as buttonClass, card as cardClass, ReportFrame, inFailure, input as inputClass } from "./shared";

// « Feuilles de temps » (v1 `reports/timesheets`) : les heures par personne et par
// projet sur une plage, avec la coupe facturable / hors forfait / bénévole. Les
// filtres vivent dans l'adresse ; « Afficher » les applique, comme en v1.

export function TimesheetReport() {
  const [params, setParams] = useSearchParams();
  const filters = { from: params.get("from") ?? undefined, to: params.get("to") ?? undefined, person_id: params.get("person_id") ?? undefined, project_id: params.get("project_id") ?? undefined };
  const query = useTimesheetReport(filters);
  // La dernière réponse reçue : un échec après « Afficher » garde le formulaire
  // monté (le focus reste sur le bouton) avec les personnes et projets connus.
  const last = useRef(query.data);
  if (query.data) last.current = query.data;
  const d = query.data ?? last.current;
  // Le brouillon du formulaire, repris des valeurs que le serveur a retenues.
  const [draft, setDraft] = useState<{ cle: string; from: string; to: string; person: string; project: string } | null>(null);
  const key = d ? `${d.from}|${d.to}|${d.person_id}|${d.project_id}` : "";
  const form = draft && draft.cle === key ? draft : d ? { cle: key, from: d.from, to: d.to, person: d.person_id ? String(d.person_id) : "", project: d.project_id ? String(d.project_id) : "" } : null;
  const set = (patch: Partial<NonNullable<typeof form>>) => form && setDraft({ ...form, ...patch });

  const show = (e: FormEvent) => {
    e.preventDefault();
    if (!form) return;
    const n = new URLSearchParams();
    if (form.from) n.set("from", form.from);
    if (form.to) n.set("to", form.to);
    if (form.person) n.set("person_id", form.person);
    if (form.project) n.set("project_id", form.project);
    setParams(n);
  };

  return (
    <ReportFrame section="figures" titre="Feuilles de temps" intro="Les heures par personne et par projet, avec la part facturée, hors forfait et bénévole." pret={!!query.data} cle="timesheets" busy={query.isPlaceholderData}>
      {!d || !form ? (
        inFailure(query) ? <Failure quoi="ce rapport" query={query} testId="rapports-echec" /> : null
      ) : (
        <>
          <form onSubmit={show} className="flex flex-wrap items-end gap-3" aria-label="Filtres du rapport">
            <label className="flex flex-col gap-1 text-sm font-bold text-encre">
              Du
              <input type="date" value={form.from} onChange={(e) => set({ from: e.target.value })} className={inputClass} />
            </label>
            <label className="flex flex-col gap-1 text-sm font-bold text-encre">
              Au
              <input type="date" value={form.to} onChange={(e) => set({ to: e.target.value })} className={inputClass} />
            </label>
            <SearchableList
              etiquette="Personne"
              visibleLabel="text-sm font-bold text-encre"
              options={[{ valeur: "", libelle: "Toutes les personnes" }, ...d.people.map((p) => ({ valeur: String(p.id), libelle: p.display_name }))]}
              valeur={form.person}
              onChoose={(v) => set({ person: v })}
              testId="timesheets-personne"
            />
            <SearchableList
              etiquette="Projet"
              visibleLabel="text-sm font-bold text-encre"
              options={[{ valeur: "", libelle: "Tous les projets" }, ...d.projects.map((p) => ({ valeur: String(p.id), libelle: p.name }))]}
              valeur={form.project}
              onChoose={(v) => set({ project: v })}
              testId="timesheets-projet"
            />
            <button type="submit" className={buttonClass}>
              Afficher
            </button>
          </form>
          {inFailure(query) ? (
            <Failure quoi="ce rapport" query={query} testId="rapports-echec" />
          ) : (
            <>
              <RatioHours r={d.ratio} titre="Facturé et bénévole" testId="timesheets-ratio" />
              <Table titre="Par personne" colonne="Personne" lignes={d.by_person} testId="timesheets-par-personne" />
              <Table titre="Par projet" colonne="Projet" lignes={d.by_project} testId="timesheets-par-projet" />
            </>
          )}
        </>
      )}
    </ReportFrame>
  );
}

function Table({ titre: title, colonne: column, lignes: rows, testId }: { titre: string; colonne: string; lignes: TimesheetRow[]; testId: string }) {
  return (
    <section className="flex flex-col gap-2" data-testid={testId}>
      <h2 className="m-0 text-lg font-black text-encre">{title}</h2>
      {rows.length === 0 ? (
        <p className="m-0 text-encre-douce">Aucune heure sur cette période.</p>
      ) : (
        <div className={`${cardClass} overflow-x-auto p-2`}>
          <table className="w-full min-w-[460px] text-left text-courant">
            <caption className="sr-only">{title}</caption>
            <thead>
              <tr className="text-texte-discret">
                <th scope="col" className="px-3 py-2 font-bold">{column}</th>
                <th scope="col" className="px-3 py-2 text-right font-bold">Total</th>
                <th scope="col" className="px-3 py-2 text-right font-bold">Dans le forfait</th>
                <th scope="col" className="px-3 py-2 text-right font-bold">Hors forfait</th>
                <th scope="col" className="px-3 py-2 text-right font-bold">Bénévole</th>
              </tr>
            </thead>
            <tbody>
              {rows.map((l) => (
                <tr key={l.id} data-testid="timesheets-ligne" className="border-t border-encre/10">
                  <th scope="row" className="px-3 py-2 font-bold text-encre">{l.label}</th>
                  <td className="px-3 py-2 text-right">{hours(l.hours)}</td>
                  <td className="px-3 py-2 text-right text-prune">{hours(l.within_package_hours)}</td>
                  <td className="px-3 py-2 text-right text-prune">{hours(l.beyond_package_hours)}</td>
                  <td className="px-3 py-2 text-right text-encre-douce">{hours(l.volunteer_hours)}</td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}
    </section>
  );
}
