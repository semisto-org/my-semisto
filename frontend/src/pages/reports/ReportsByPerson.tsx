import { useSearchParams } from "react-router";
import { usePersonTasks, usePeoplePostponement } from "../../api/personTasks";
import { useMe } from "../../api/me";
import { Failure } from "../../ui/Failure";
import { SearchableList } from "../../ui/SearchableList";
import { MyActivity, periodOf } from "../MyActivity";
import type { AssignedWork } from "../../api/personTasks";
import { ReportFrame, inFailure, WorkList } from "./shared";

// Les deux rapports « par personne » (v1 `reports/assignments` et
// `reports/activity`) : le choix de la personne (une liste qu'on cherche en
// tapant, celle du hub), puis le travail ouvert qui lui est assigné, ou ce
// qu'elle a fait récemment. Toujours vu avec MES droits : un projet que tu ne
// peux pas lire n'y paraît jamais. La personne vit dans l'adresse
// (`?person_id=`), sans elle c'est toi, comme en v1.

function usePersonChoice() {
  const [params, setParams] = useSearchParams();
  const raw = Number(params.get("person_id"));
  const request = Number.isInteger(raw) && raw > 0 ? raw : null;
  // Une personne qui n'est (plus) dans le hub : on retombe sur « moi » et on le dit.
  const people = usePeoplePostponement();
  const absent = request !== null && !!people.data && !people.data.some((p) => p.id === request);
  const id = absent ? null : request;
  // La liste du hub n'est pas encore là : on ne vise personne avant de savoir.
  const pending = request !== null && people.isPending;
  const choose = (value: string) =>
    setParams(
      (before) => {
        const after = new URLSearchParams(before);
        if (value) after.set("person_id", value);
        else after.delete("person_id");
        return after;
      },
      { replace: true },
    );
  return { id, choose, absent, enAttente: pending };
}

function AbsentPerson({ absent }: { absent: boolean }) {
  return absent ? (
    <p role="status" className="m-0 rounded-lg bg-tuile-lavande px-3 py-2 text-encre" data-testid="rapport-personne-absente">
      Cette personne n'est plus dans le hub : voici ton rapport.
    </p>
  ) : null;
}

// La liste des personnes du hub ; toi en tête sous la valeur vide (le défaut).
function PersonChoice({ id, choose }: { id: number | null; choose: (value: string) => void }) {
  const people = usePeoplePostponement();
  const me = people.data?.find((p) => p.me);
  const options = (people.data ?? []).map((p) => ({ valeur: p.me ? "" : String(p.id), libelle: p.me ? `${p.display_name} (moi)` : p.display_name }));
  if (!people.data) {
    return inFailure(people) ? <Failure quoi="les personnes du hub" query={people} testId="rapports-personnes-echec" /> : null;
  }
  return (
    <SearchableList
      etiquette="Personne"
      visibleLabel="text-sm font-bold text-encre"
      options={options.length > 0 ? options : [{ valeur: "", libelle: me?.display_name ?? "Moi" }]}
      valeur={id && people.data.some((p) => p.id === id && !p.me) ? String(id) : ""}
      onChoose={choose}
      testId="rapport-personne"
    />
  );
}

export function PersonTaskReport() {
  const { id, choose, absent, enAttente: pending } = usePersonChoice();
  const query = usePersonTasks(id, null, !pending);
  const who = query.data?.person;
  return (
    <ReportFrame section="tasks" titre="Par personne" intro="Le travail ouvert qui est assigné à une personne, dans les projets que tu peux voir." pret={!!query.data} cle={`taches-${id ?? "moi"}`}>
      <PersonChoice id={id} choose={choose} />
      <AbsentPerson absent={absent} />
      {inFailure(query) ? (
        <Failure quoi="ce rapport" query={query} testId="rapports-echec" />
      ) : !query.data ? (
        <p role="status" className="m-0 text-texte-discret" data-testid="rapports-chargement">
          Chargement…
        </p>
      ) : (
        <PersonList items={query.data.items} nom={who?.me ? "toi" : (who?.display_name ?? "cette personne")} me={!!who?.me} />
      )}
    </ReportFrame>
  );
}

// Le même bloc que les autres rapports de travail (échéance, projet, co-assignés).
function PersonList({ items, nom: name, me }: { items: AssignedWork[]; nom: string; me: boolean }) {
  return (
    <WorkList
      items={items}
      nom={me ? "Mes tâches assignées" : `Les tâches de ${name}`}
      vide={me ? "Rien ne t'est assigné en ce moment." : `Rien n'est assigné à ${name} en ce moment.`}
    />
  );
}

export function PersonActivityReport() {
  const { id, choose, absent, enAttente: pending } = usePersonChoice();
  const [params] = useSearchParams();
  const me = useMe();
  const days = periodOf(params.get("days"));
  const target = id ?? me.data?.id ?? null;
  return (
    <ReportFrame section="figures" titre="Activité d'une personne" intro="Les messages, commentaires et mises à jour d'une personne, dans les projets que tu peux voir." pret={target !== null} cle={`activite-${target}`}>
      <PersonChoice id={id} choose={choose} />
      <AbsentPerson absent={absent} />
      {target !== null && !pending && <MyActivity key={String(target)} personne={{ id: target, hubId: null, days, enRapport: true }} />}
    </ReportFrame>
  );
}

