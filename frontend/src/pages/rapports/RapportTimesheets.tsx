import { useRef, useState, type FormEvent } from "react";
import { useSearchParams } from "react-router";
import { useRapportTimesheets, type LigneTimesheets } from "../../api/rapports";
import { Echec } from "../../ui/Echec";
import { ListeCherchable } from "../../ui/ListeCherchable";
import { heures, RatioHeures } from "../../ui/RatioHeures";
import { bouton, carte, CadreRapport, enEchec, saisie } from "./commun";

// « Feuilles de temps » (v1 `reports/timesheets`) : les heures par personne et par
// projet sur une plage, avec la coupe facturable / hors forfait / bénévole. Les
// filtres vivent dans l'adresse ; « Afficher » les applique, comme en v1.

export function RapportTimesheets() {
  const [params, setParams] = useSearchParams();
  const filtres = { from: params.get("from") ?? undefined, to: params.get("to") ?? undefined, person_id: params.get("person_id") ?? undefined, project_id: params.get("project_id") ?? undefined };
  const requete = useRapportTimesheets(filtres);
  // La dernière réponse reçue : un échec après « Afficher » garde le formulaire
  // monté (le focus reste sur le bouton) avec les personnes et projets connus.
  const derniere = useRef(requete.data);
  if (requete.data) derniere.current = requete.data;
  const d = requete.data ?? derniere.current;
  // Le brouillon du formulaire, repris des valeurs que le serveur a retenues.
  const [brouillon, setBrouillon] = useState<{ cle: string; from: string; to: string; person: string; project: string } | null>(null);
  const cle = d ? `${d.from}|${d.to}|${d.person_id}|${d.project_id}` : "";
  const form = brouillon && brouillon.cle === cle ? brouillon : d ? { cle, from: d.from, to: d.to, person: d.person_id ? String(d.person_id) : "", project: d.project_id ? String(d.project_id) : "" } : null;
  const poser = (patch: Partial<NonNullable<typeof form>>) => form && setBrouillon({ ...form, ...patch });

  const afficher = (e: FormEvent) => {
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
    <CadreRapport section="figures" titre="Feuilles de temps" intro="Les heures par personne et par projet, avec la part facturée, hors forfait et bénévole." pret={!!requete.data} cle="timesheets" occupe={requete.isPlaceholderData}>
      {!d || !form ? (
        enEchec(requete) ? <Echec quoi="ce rapport" requete={requete} testId="rapports-echec" /> : null
      ) : (
        <>
          <form onSubmit={afficher} className="flex flex-wrap items-end gap-3" aria-label="Filtres du rapport">
            <label className="flex flex-col gap-1 text-sm font-bold text-encre">
              Du
              <input type="date" value={form.from} onChange={(e) => poser({ from: e.target.value })} className={saisie} />
            </label>
            <label className="flex flex-col gap-1 text-sm font-bold text-encre">
              Au
              <input type="date" value={form.to} onChange={(e) => poser({ to: e.target.value })} className={saisie} />
            </label>
            <ListeCherchable
              etiquette="Personne"
              etiquetteVisible="text-sm font-bold text-encre"
              options={[{ valeur: "", libelle: "Toutes les personnes" }, ...d.people.map((p) => ({ valeur: String(p.id), libelle: p.display_name }))]}
              valeur={form.person}
              onChoisir={(v) => poser({ person: v })}
              testId="timesheets-personne"
            />
            <ListeCherchable
              etiquette="Projet"
              etiquetteVisible="text-sm font-bold text-encre"
              options={[{ valeur: "", libelle: "Tous les projets" }, ...d.projects.map((p) => ({ valeur: String(p.id), libelle: p.name }))]}
              valeur={form.project}
              onChoisir={(v) => poser({ project: v })}
              testId="timesheets-projet"
            />
            <button type="submit" className={bouton}>
              Afficher
            </button>
          </form>
          {enEchec(requete) ? (
            <Echec quoi="ce rapport" requete={requete} testId="rapports-echec" />
          ) : (
            <>
              <RatioHeures r={d.ratio} titre="Facturé et bénévole" testId="timesheets-ratio" />
              <Tableau titre="Par personne" colonne="Personne" lignes={d.by_person} testId="timesheets-par-personne" />
              <Tableau titre="Par projet" colonne="Projet" lignes={d.by_project} testId="timesheets-par-projet" />
            </>
          )}
        </>
      )}
    </CadreRapport>
  );
}

function Tableau({ titre, colonne, lignes, testId }: { titre: string; colonne: string; lignes: LigneTimesheets[]; testId: string }) {
  return (
    <section className="flex flex-col gap-2" data-testid={testId}>
      <h2 className="m-0 text-lg font-black text-encre">{titre}</h2>
      {lignes.length === 0 ? (
        <p className="m-0 text-encre-douce">Aucune heure sur cette période.</p>
      ) : (
        <div className={`${carte} overflow-x-auto p-2`}>
          <table className="w-full min-w-[460px] text-left text-courant">
            <caption className="sr-only">{titre}</caption>
            <thead>
              <tr className="text-texte-discret">
                <th scope="col" className="px-3 py-2 font-bold">{colonne}</th>
                <th scope="col" className="px-3 py-2 text-right font-bold">Total</th>
                <th scope="col" className="px-3 py-2 text-right font-bold">Dans le forfait</th>
                <th scope="col" className="px-3 py-2 text-right font-bold">Hors forfait</th>
                <th scope="col" className="px-3 py-2 text-right font-bold">Bénévole</th>
              </tr>
            </thead>
            <tbody>
              {lignes.map((l) => (
                <tr key={l.id} data-testid="timesheets-ligne" className="border-t border-encre/10">
                  <th scope="row" className="px-3 py-2 font-bold text-encre">{l.label}</th>
                  <td className="px-3 py-2 text-right">{heures(l.hours)}</td>
                  <td className="px-3 py-2 text-right text-prune">{heures(l.within_package_hours)}</td>
                  <td className="px-3 py-2 text-right text-prune">{heures(l.beyond_package_hours)}</td>
                  <td className="px-3 py-2 text-right text-encre-douce">{heures(l.volunteer_hours)}</td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}
    </section>
  );
}
