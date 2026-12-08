import { Link } from "react-router";
import { useAVenir, useEnRetard, useNonAssignes, useSynthese } from "../../api/rapports";
import { Echec, echecInitial } from "../../ui/Echec";
import { heures } from "../../ui/RatioHeures";
import { carte, CadreRapport, enEchec, ListeTravail } from "./commun";

// Les rapports du hub (v2), d'après la v1 `/reports` : la synthèse (heures par
// projet), puis un écran par rapport. Lecture seule, avec MES droits.

export function Rapports() {
  const requete = useSynthese();
  const d = requete.data;
  return (
    <CadreRapport titre="Rapports" intro="Une synthèse de ce qui se passe dans le hub, avec les projets que tu peux voir." pret={!!d} cle="rapports">
      {echecInitial(requete) ? (
        <Echec quoi="la synthèse" requete={requete} testId="rapports-echec" />
      ) : !d ? null : (
        <>
          <p className={`m-0 flex flex-col ${carte} p-5`}>
            <span className="text-3xl font-black text-loam-900" data-testid="rapports-total">
              {heures(d.total_hours)}
            </span>
            <span className="text-sm text-loam-600">Heures enregistrées, tous projets</span>
          </p>
          <h2 className="m-0 text-lg font-black text-loam-900">Par projet</h2>
          {d.projects.length === 0 ? (
            <p className="m-0 text-loam-700" data-testid="rapports-aucun-projet">
              Aucun projet.
            </p>
          ) : (
            <ul className={`m-0 list-none p-0 ${carte} divide-y divide-loam-900/10`} aria-label="Heures par projet">
              {d.projects.map((p) => (
                <li key={p.id} className="flex min-w-0 items-center justify-between gap-3 px-4" data-testid="rapports-projet">
                  <Link to={`/projets/${p.id}/reporting`} className="inline-flex min-h-11 items-center font-bold text-loam-900 hover:underline focus-visible:outline-2 focus-visible:outline-brand-600 [overflow-wrap:anywhere]">
                    {p.name}
                  </Link>
                  <span className="text-loam-700">{heures(p.hours)}</span>
                </li>
              ))}
            </ul>
          )}
        </>
      )}
    </CadreRapport>
  );
}

export function RapportAVenir() {
  const requete = useAVenir(14);
  return (
    <CadreRapport titre="À venir" intro="Le travail ouvert qui arrive à échéance dans les 14 prochains jours, aujourd'hui compris." pret={!!requete.data} cle="a-venir" occupe={requete.isPlaceholderData}>
      {enEchec(requete) ? (
        <Echec quoi="ce rapport" requete={requete} testId="rapports-echec" />
      ) : !requete.data ? null : (
        <ListeTravail items={requete.data.items} vide="Rien n'arrive à échéance dans les 14 prochains jours." nom="Travail à venir" />
      )}
    </CadreRapport>
  );
}

const TRANCHES: ["today" | "this_week" | "last_week" | "older", string][] = [
  ["today", "Depuis hier"],
  ["this_week", "Cette semaine"],
  ["last_week", "La semaine dernière"],
  ["older", "Plus ancien"],
];

export function RapportEnRetard() {
  const requete = useEnRetard();
  const d = requete.data;
  return (
    <CadreRapport titre="En retard" intro="Le travail ouvert dont l'échéance est passée, groupé par ampleur du retard." pret={!!d} cle="retards">
      {echecInitial(requete) ? (
        <Echec quoi="ce rapport" requete={requete} testId="rapports-echec" />
      ) : !d ? null : d.total === 0 ? (
        <ListeTravail items={[]} vide="Rien n'est en retard. Bravo." nom="Travail en retard" />
      ) : (
        TRANCHES.filter(([k]) => d.buckets[k].length > 0).map(([k, libelle]) => (
          <section key={k} className="flex flex-col gap-2" data-testid={`retard-${k}`}>
            <h2 className="m-0 text-lg font-black text-loam-900">
              {libelle} <span className="font-bold text-loam-600">({d.buckets[k].length})</span>
            </h2>
            <ListeTravail items={d.buckets[k]} vide="" nom={libelle} />
          </section>
        ))
      )}
    </CadreRapport>
  );
}

export function RapportNonAssignes() {
  const requete = useNonAssignes();
  return (
    <CadreRapport titre="Non assignés" intro="Le travail ouvert que personne n'a pris." pret={!!requete.data} cle="non-assignes">
      {echecInitial(requete) ? (
        <Echec quoi="ce rapport" requete={requete} testId="rapports-echec" />
      ) : !requete.data ? null : (
        <ListeTravail items={requete.data.items} vide="Tout le travail ouvert a quelqu'un dessus." nom="Travail non assigné" />
      )}
    </CadreRapport>
  );
}
