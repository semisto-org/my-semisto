import { useAVenir, useEnRetard, useNonAssignes } from "../../api/rapports";
import { Echec, echecInitial } from "../../ui/Echec";
import { CadreRapport, enEchec, ListeTravail } from "./commun";

// « Tâches »: the open work of the projects one can read, by date, by delay, and
// what nobody has taken. Read only, with MY rights.

export function RapportAVenir() {
  const requete = useAVenir(14);
  return (
    <CadreRapport section="tasks" titre="À venir" intro="Le travail ouvert qui arrive à échéance dans les 14 prochains jours, aujourd'hui compris." pret={!!requete.data} cle="a-venir" occupe={requete.isPlaceholderData}>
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
    <CadreRapport section="tasks" titre="En retard" intro="Le travail ouvert dont l'échéance est passée, groupé par ampleur du retard." pret={!!d} cle="retards">
      {echecInitial(requete) ? (
        <Echec quoi="ce rapport" requete={requete} testId="rapports-echec" />
      ) : !d ? null : d.total === 0 ? (
        <ListeTravail items={[]} vide="Rien n'est en retard. Bravo." nom="Travail en retard" />
      ) : (
        TRANCHES.filter(([k]) => d.buckets[k].length > 0).map(([k, libelle]) => (
          <section key={k} className="flex flex-col gap-2" data-testid={`retard-${k}`}>
            <h2 className="m-0 text-lg font-black text-encre">{libelle}</h2>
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
    <CadreRapport section="tasks" titre="Sans personne" intro="Le travail ouvert que personne n'a pris." pret={!!requete.data} cle="non-assignes">
      {echecInitial(requete) ? (
        <Echec quoi="ce rapport" requete={requete} testId="rapports-echec" />
      ) : !requete.data ? null : (
        <ListeTravail items={requete.data.items} vide="Tout le travail ouvert a quelqu'un dessus." nom="Travail non assigné" />
      )}
    </CadreRapport>
  );
}
