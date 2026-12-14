import { useEffect, useRef, useState, type FormEvent } from "react";
import {
  useCreerModeleListe,
  useModifierModeleListe,
  useReglagesModelesListes,
  useSupprimerModeleListe,
  type ChampsModeleListe,
  type ModeleListe,
} from "../../api/hubReglages";
import { bouton, CadreReglages, carte, champ, etiquette, lienDiscret, raison, useAdminDuHub, useFocusApres, useRefus } from "./CadreReglages";

// Les Modèles de liste, d'après les écrans v1 `/hub_settings/todolist_templates`
// (la liste, l'ajout) et `/hub_settings/todolist_templates/:id` (modifier,
// supprimer). Une liste type qu'on dépose dans n'importe quel projet : ses
// tâches s'écrivent d'une traite, une par ligne, avec « | J+7 » en option pour
// une échéance relative à la date de dépose. Admins du hub.
//
// La description reste un texte simple, comme en v1 : elle est stockée et
// affichée telle quelle, sans mise en forme.

const taches = (n: number) => (n === 0 ? "Aucune tâche" : n === 1 ? "1 tâche" : `${n} tâches`);
const VIDE: ChampsModeleListe = { name: "", description: "", items: "" };

export function ModelesListes() {
  const admin = useAdminDuHub();
  const requete = useReglagesModelesListes(admin === true);
  const [annonce, setAnnonce] = useState("");

  return (
    <CadreReglages titre="Modèles de liste" ecran="modeles_listes" admin={admin} requete={requete}>
      {(d) => (
        <>
          <p role="status" className="m-0 font-bold text-encre empty:sr-only">
            {annonce}
          </p>
          <p className="m-0 text-sm text-texte-discret">
            Une liste type qu'on dépose dans n'importe quel projet. Chaque plantation de forêt comestible et chaque formation refont les mêmes étapes : on les
            écrit une fois.
          </p>
          <section aria-labelledby="listes-liste" className="flex flex-col gap-3">
            <h2 id="listes-liste" tabIndex={-1} className="m-0 text-lg font-bold text-encre focus:outline-none">
              Modèles du hub <span className="font-normal text-texte-discret">({d.modeles.length})</span>
            </h2>
            {d.modeles.length === 0 ? (
              <p className={`${carte} m-0 px-4 py-3 text-sm text-texte-discret`}>Aucun modèle pour l'instant.</p>
            ) : (
              <ul className="m-0 flex list-none flex-col gap-4 p-0">
                {d.modeles.map((m, i) => (
                  <CarteListe key={m.id} modele={m} voisin={d.modeles[i + 1] ?? d.modeles[i - 1]} annoncer={setAnnonce} />
                ))}
              </ul>
            )}
          </section>
          <NouvelleListe annoncer={setAnnonce} />
        </>
      )}
    </CadreReglages>
  );
}

function FormListe({
  prefixe,
  depart,
  libelle,
  enCours,
  envoyer,
  annuler,
  refus,
}: {
  prefixe: string;
  depart: ChampsModeleListe;
  libelle: string;
  enCours: boolean;
  envoyer: (v: ChampsModeleListe) => void;
  annuler?: () => void;
  refus: ReturnType<typeof useRefus>;
}) {
  const [v, setV] = useState(depart);
  const idNom = `${prefixe}-nom`;
  const soumettre = (e: FormEvent) => {
    e.preventDefault();
    if (enCours) return;
    if (!v.name.trim()) {
      refus.poser("Nom du modèle : à remplir.", idNom);
      return;
    }
    refus.poser(null);
    envoyer({ name: v.name.trim(), description: v.description.trim(), items: v.items });
  };
  return (
    <form onSubmit={soumettre} noValidate className="flex flex-col gap-3">
      <div className="flex flex-col gap-1">
        <label htmlFor={idNom} className={etiquette}>
          Nom du modèle
        </label>
        <input
          id={idNom}
          value={v.name}
          aria-required="true"
          placeholder="ex. « Plantation d'une forêt comestible »"
          onChange={(e) => {
            setV({ ...v, name: e.target.value });
            if (refus.fautif(idNom)) refus.poser(null);
          }}
          {...refus.marque(idNom)}
          className={champ}
        />
      </div>
      <div className="flex flex-col gap-1">
        <label htmlFor={`${prefixe}-description`} className={etiquette}>
          Description
        </label>
        <textarea
          id={`${prefixe}-description`}
          value={v.description}
          rows={2}
          placeholder="À quoi sert ce modèle"
          onChange={(e) => setV({ ...v, description: e.target.value })}
          className={`${champ} py-2`}
        />
      </div>
      <div className="flex flex-col gap-1">
        <label htmlFor={`${prefixe}-taches`} className={etiquette}>
          Les tâches
        </label>
        <textarea
          id={`${prefixe}-taches`}
          value={v.items}
          rows={8}
          onChange={(e) => setV({ ...v, items: e.target.value })}
          aria-describedby={`${prefixe}-taches-aide`}
          className={`${champ} py-2 font-mono text-[14px]`}
        />
        <span id={`${prefixe}-taches-aide`} className="text-sm text-texte-discret">
          Une tâche par ligne. L'ordre ici sera l'ordre dans la liste créée. Ajoute « | J+7 » (ou « J-7 », « J ») en fin de ligne pour une échéance
          relative à la date de dépose. Sans rien, la tâche n'a pas d'échéance.
        </span>
      </div>
      {refus.message}
      <div className="flex flex-wrap items-center gap-3">
        <button type="submit" aria-disabled={enCours || undefined} className={`${bouton} bg-encre text-white aria-disabled:opacity-60`}>
          {enCours ? "Envoi…" : libelle}
        </button>
        {annuler && (
          <button type="button" onClick={annuler} className={lienDiscret}>
            Annuler
          </button>
        )}
      </div>
    </form>
  );
}

function NouvelleListe({ annoncer }: { annoncer: (t: string) => void }) {
  const creer = useCreerModeleListe();
  const refus = useRefus("liste-nouvelle-erreur");
  const [tour, setTour] = useState(0);
  const envoyer = (v: ChampsModeleListe) => {
    annoncer("");
    creer.mutateAsync(v).then(
      (r) => {
        setTour((n) => n + 1);
        annoncer(`Modèle « ${v.name} » créé.`);
        requestAnimationFrame(() => document.getElementById(`liste-${r.todolist_template.id}-titre`)?.focus());
      },
      (x) => refus.poser(`Pas créé : ${raison(x, "réessaie.")}`),
    );
  };
  return (
    <section aria-labelledby="liste-nouvelle" className={`${carte} flex flex-col gap-2 p-4 sm:p-5`}>
      <h2 id="liste-nouvelle" className="m-0 text-lg font-bold text-encre">
        Nouveau modèle de liste
      </h2>
      <FormListe key={tour} prefixe="liste-nouvelle" depart={VIDE} libelle="Créer le modèle" enCours={creer.isPending} envoyer={envoyer} refus={refus} />
    </section>
  );
}

function CarteListe({ modele, voisin, annoncer }: { modele: ModeleListe; voisin?: ModeleListe; annoncer: (t: string) => void }) {
  const modifier = useModifierModeleListe();
  const supprimer = useSupprimerModeleListe();
  const [mode, setMode] = useState<"lecture" | "modifier" | "supprimer">("lecture");
  const question = useRef<HTMLParagraphElement>(null);
  const idT = `liste-${modele.id}-titre`;
  const refus = useRefus(`liste-${modele.id}-erreur`);
  useEffect(() => {
    if (mode === "modifier") document.getElementById(`liste-${modele.id}-nom`)?.focus();
    if (mode === "supprimer") question.current?.focus();
  }, [mode, modele.id]);
  const rendreFocus = useFocusApres();
  const retour = (quoi: string) => rendreFocus(`liste-${modele.id}-${quoi}`);

  const enregistrer = (v: ChampsModeleListe) => {
    annoncer("");
    modifier.mutate(
      { id: modele.id, ...v },
      {
        onSuccess: () => {
          setMode("lecture");
          annoncer(`Modèle « ${v.name} » enregistré.`);
          retour("modifier");
        },
        onError: (x) => refus.poser(`Pas enregistré : ${raison(x, "réessaie.")}`),
      },
    );
  };

  const lancerSuppression = () => {
    if (supprimer.isPending) return;
    refus.poser(null);
    annoncer("");
    supprimer.mutateAsync(modele.id).then(
      () => {
        annoncer(`Modèle « ${modele.nom} » supprimé. Les listes déjà créées ne changent pas.`);
        requestAnimationFrame(() => ((voisin && document.getElementById(`liste-${voisin.id}-titre`)) ?? document.getElementById("listes-liste"))?.focus());
      },
      (x) => {
        setMode("lecture");
        refus.poser(`Pas supprimé : ${raison(x, "réessaie.")}`);
      },
    );
  };

  return (
    <li className={`${carte} flex flex-col gap-3 p-4 sm:p-5`} aria-labelledby={idT}>
      <div className="flex flex-wrap items-start justify-between gap-2">
        <div className="flex min-w-0 flex-1 basis-56 flex-col gap-1">
          <h3 id={idT} tabIndex={-1} className="m-0 break-words text-lg font-bold text-encre focus:outline-none">
            {modele.nom}
          </h3>
          <span className="text-sm text-texte-discret">{taches(modele.taches)}</span>
          {modele.description && <p className="m-0 whitespace-pre-line break-words text-sm text-encre-douce">{modele.description}</p>}
        </div>
        <div className="flex flex-wrap items-center gap-1">
          {mode !== "modifier" && (
            <button id={`liste-${modele.id}-modifier`} type="button" onClick={() => setMode("modifier")} aria-label={`Modifier ${modele.nom}`} className={`${bouton} px-3 text-prune hover:bg-survol-liste`}>
              Modifier
            </button>
          )}
          {mode !== "supprimer" && (
            <button id={`liste-${modele.id}-supprimer`} type="button" onClick={() => setMode("supprimer")} aria-label={`Supprimer ${modele.nom}`} className={`${bouton} px-3 text-alerte hover:bg-tuile-rose`}>
              Supprimer
            </button>
          )}
        </div>
      </div>
      {mode === "supprimer" && (
        <div className="flex flex-wrap items-center gap-3 rounded-xl bg-fond-vide p-3">
          <p ref={question} tabIndex={-1} className="m-0 basis-full text-sm font-bold text-encre focus:outline-none">
            Supprimer ce modèle ? Les listes déjà créées ne changent pas.
          </p>
          <button type="button" onClick={lancerSuppression} aria-disabled={supprimer.isPending || undefined} className={`${bouton} border-2 border-alerte bg-white text-alerte aria-disabled:opacity-60`}>
            {supprimer.isPending ? "Suppression…" : "Supprimer le modèle"}
          </button>
          <button
            type="button"
            onClick={() => {
              setMode("lecture");
              retour("supprimer");
            }}
            className={lienDiscret}
          >
            Annuler
          </button>
        </div>
      )}
      {mode === "modifier" ? (
        <div className="rounded-xl bg-fond-vide p-3">
          <FormListe
            prefixe={`liste-${modele.id}`}
            depart={{ name: modele.nom, description: modele.description, items: modele.lignes }}
            libelle="Enregistrer"
            enCours={modifier.isPending}
            envoyer={enregistrer}
            annuler={() => {
              refus.poser(null);
              setMode("lecture");
              retour("modifier");
            }}
            refus={refus}
          />
        </div>
      ) : (
        <>
          {modele.lignes && (
            <ol aria-label={`Tâches de ${modele.nom}`} className="m-0 flex list-decimal flex-col gap-1 pl-6 text-sm text-encre">
              {modele.lignes.split("\n").map((l, i) => (
                <li key={i} className="break-words">
                  {l}
                </li>
              ))}
            </ol>
          )}
          {refus.message}
        </>
      )}
    </li>
  );
}
