import { useSearchParams } from "react-router";
import { useTachesDeLaPersonne, useReportPeople } from "../../api/personTasks";
import { useMe } from "../../api/me";
import { Echec } from "../../ui/Echec";
import { ListeCherchable } from "../../ui/ListeCherchable";
import { MonActivite, periodeDe } from "../MonActivite";
import type { TravailAssigne } from "../../api/personTasks";
import { CadreRapport, enEchec, ListeTravail } from "./commun";

// Les deux rapports « par personne » (v1 `reports/assignments` et
// `reports/activity`) : le choix de la personne (une liste qu'on cherche en
// tapant, celle du hub), puis le travail ouvert qui lui est assigné, ou ce
// qu'elle a fait récemment. Toujours vu avec MES droits : un projet que tu ne
// peux pas lire n'y paraît jamais. La personne vit dans l'adresse
// (`?person_id=`), sans elle c'est toi, comme en v1.

function useChoixPersonne() {
  const [params, setParams] = useSearchParams();
  const brut = Number(params.get("person_id"));
  const demande = Number.isInteger(brut) && brut > 0 ? brut : null;
  // Une personne qui n'est (plus) dans le hub : on retombe sur « moi » et on le dit.
  const gens = useReportPeople();
  const absente = demande !== null && !!gens.data && !gens.data.some((p) => p.id === demande);
  const id = absente ? null : demande;
  // La liste du hub n'est pas encore là : on ne vise personne avant de savoir.
  const enAttente = demande !== null && gens.isPending;
  const choisir = (valeur: string) =>
    setParams(
      (avant) => {
        const apres = new URLSearchParams(avant);
        if (valeur) apres.set("person_id", valeur);
        else apres.delete("person_id");
        return apres;
      },
      { replace: true },
    );
  return { id, choisir, absente, enAttente };
}

function PersonneAbsente({ absente }: { absente: boolean }) {
  return absente ? (
    <p role="status" className="m-0 rounded-lg bg-tuile-lavande px-3 py-2 text-encre" data-testid="rapport-personne-absente">
      Cette personne n'est plus dans le hub : voici ton rapport.
    </p>
  ) : null;
}

// La liste des personnes du hub ; toi en tête sous la valeur vide (le défaut).
function ChoixPersonne({ id, choisir }: { id: number | null; choisir: (valeur: string) => void }) {
  const gens = useReportPeople();
  const moi = gens.data?.find((p) => p.me);
  const options = (gens.data ?? []).map((p) => ({ valeur: p.me ? "" : String(p.id), libelle: p.me ? `${p.display_name} (moi)` : p.display_name }));
  if (!gens.data) {
    return enEchec(gens) ? <Echec quoi="les personnes du hub" requete={gens} testId="rapports-personnes-echec" /> : null;
  }
  return (
    <ListeCherchable
      etiquette="Personne"
      etiquetteVisible="text-sm font-bold text-encre"
      options={options.length > 0 ? options : [{ valeur: "", libelle: moi?.display_name ?? "Moi" }]}
      valeur={id && gens.data.some((p) => p.id === id && !p.me) ? String(id) : ""}
      onChoisir={choisir}
      testId="rapport-personne"
    />
  );
}

export function RapportTachesPersonne() {
  const { id, choisir, absente, enAttente } = useChoixPersonne();
  const requete = useTachesDeLaPersonne(id, null, !enAttente);
  const qui = requete.data?.person;
  return (
    <CadreRapport section="tasks" titre="Par personne" intro="Le travail ouvert qui est assigné à une personne, dans les projets que tu peux voir." pret={!!requete.data} cle={`taches-${id ?? "moi"}`}>
      <ChoixPersonne id={id} choisir={choisir} />
      <PersonneAbsente absente={absente} />
      {enEchec(requete) ? (
        <Echec quoi="ce rapport" requete={requete} testId="rapports-echec" />
      ) : !requete.data ? (
        <p role="status" className="m-0 text-texte-discret" data-testid="rapports-chargement">
          Chargement…
        </p>
      ) : (
        <ListeDeLaPersonne items={requete.data.items} nom={qui?.me ? "toi" : (qui?.display_name ?? "cette personne")} me={!!qui?.me} />
      )}
    </CadreRapport>
  );
}

// Le même bloc que les autres rapports de travail (échéance, projet, co-assignés).
function ListeDeLaPersonne({ items, nom, me }: { items: TravailAssigne[]; nom: string; me: boolean }) {
  return (
    <ListeTravail
      items={items}
      nom={me ? "Mes tâches assignées" : `Les tâches de ${nom}`}
      vide={me ? "Rien ne t'est assigné en ce moment." : `Rien n'est assigné à ${nom} en ce moment.`}
    />
  );
}

export function RapportActivitePersonne() {
  const { id, choisir, absente, enAttente } = useChoixPersonne();
  const [params] = useSearchParams();
  const me = useMe();
  const days = periodeDe(params.get("days"));
  const cible = id ?? me.data?.id ?? null;
  return (
    <CadreRapport section="figures" titre="Activité d'une personne" intro="Les messages, commentaires et mises à jour d'une personne, dans les projets que tu peux voir." pret={cible !== null} cle={`activite-${cible}`}>
      <ChoixPersonne id={id} choisir={choisir} />
      <PersonneAbsente absente={absente} />
      {cible !== null && !enAttente && <MonActivite key={String(cible)} personne={{ id: cible, hubId: null, days, enRapport: true }} />}
    </CadreRapport>
  );
}

