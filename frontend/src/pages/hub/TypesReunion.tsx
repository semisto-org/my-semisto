import { useEffect, useRef, useState, type FormEvent } from "react";
import {
  useAjouterLien,
  useCreerType,
  useDeplacerLien,
  useModifierLien,
  useModifierType,
  useReglagesTypesReunion,
  useSupprimerLien,
  useSupprimerType,
  type ChampsType,
  type LienUtile,
  type TypeReunion,
} from "../../api/hubReglages";
import { Lien } from "../academy/CadreAcademy";
import { bouton, CadreReglages, carte, champ, etiquette, focus, lienDiscret, raison, useAdminDuHub, useFocusApres, useRefus } from "./CadreReglages";

// Les Types de réunion des Réglages du hub, d'après les écrans v1
// `/hub_settings/meeting_types` (la liste, l'ajout) et `/hub_settings/meeting_types/:id`
// (renommer, supprimer, les liens utiles dans l'ordre, l'appel à sujets J-7 et
// le rappel aux organisateurs J-5). Le seul endroit où un type naît : sur un
// événement, on choisit parmi cette liste. Admins du hub.
//
// La description reste un texte simple, comme en v1 : elle est stockée et
// affichée telle quelle (500 caractères), sans mise en forme.

const reunions = (n: number) => (n === 0 ? "Aucune réunion" : n === 1 ? "1 réunion" : `${n} réunions`);
const ADRESSE = /^(\/(?![/\\])\S*|https?:\/\/[^\s/]+\S*)$/i;

export function TypesReunion() {
  const admin = useAdminDuHub();
  const requete = useReglagesTypesReunion(admin === true);
  const [annonce, setAnnonce] = useState("");

  return (
    <CadreReglages titre="Types de réunion" ecran="types_reunion" admin={admin} requete={requete}>
      {(d) => (
        <>
          <p role="status" className="m-0 font-bold text-encre empty:sr-only">
            {annonce}
          </p>
          <AjouterType annoncer={setAnnonce} />
          <section aria-labelledby="types-liste" className="flex flex-col gap-3">
            <h2 id="types-liste" tabIndex={-1} className="m-0 text-lg font-bold text-encre focus:outline-none">
              Types du hub <span className="font-normal text-texte-discret">({d.types.length})</span>
            </h2>
            <p className="m-0 text-sm text-texte-discret">
              Les réunions récurrentes du hub. Sur chacune, des liens utiles qu'on retrouve sur la fiche de toutes ses éditions, et l'invitation à préparer la
              réunion.
            </p>
            {d.types.length === 0 ? (
              <p className={`${carte} m-0 px-4 py-3 text-sm text-texte-discret`}>Aucun type de réunion pour l'instant.</p>
            ) : (
              <ul className="m-0 flex list-none flex-col gap-4 p-0">
                {d.types.map((t, i) => (
                  <CarteType key={t.id} type={t} suivant={d.types[i + 1] ?? d.types[i - 1]} annoncer={setAnnonce} />
                ))}
              </ul>
            )}
          </section>
        </>
      )}
    </CadreReglages>
  );
}

// Le formulaire d'un type : le même pour l'ajout et la modification.
function FormType({
  prefixe,
  depart,
  libelle,
  enCours,
  envoyer,
  annuler,
  refus,
  aideNom,
}: {
  aideNom?: string;
  prefixe: string;
  depart: ChampsType;
  libelle: string;
  enCours: boolean;
  envoyer: (v: ChampsType) => void;
  annuler?: () => void;
  refus: ReturnType<typeof useRefus>;
}) {
  const [v, setV] = useState<ChampsType>(depart);
  const idNom = `${prefixe}-nom`;
  const soumettre = (e: FormEvent) => {
    e.preventDefault();
    if (enCours) return;
    if (!v.name.trim()) {
      refus.poser("Nom : à remplir.", idNom);
      return;
    }
    refus.poser(null);
    envoyer({ ...v, name: v.name.trim(), description: v.description.trim() });
  };
  const caseACocher = (cle: "topics_call_enabled" | "organizer_reminder_enabled" | "tasks_reminder_enabled", titre: string, aide: string) => (
    <div className="flex items-start gap-3">
      <input
        id={`${prefixe}-${cle}`}
        type="checkbox"
        checked={v[cle]}
        onChange={(e) => setV({ ...v, [cle]: e.target.checked })}
        aria-describedby={`${prefixe}-${cle}-aide`}
        className="mt-3 h-5 w-5 flex-none accent-prune"
      />
      <div className="flex min-w-0 flex-col">
        <label htmlFor={`${prefixe}-${cle}`} className="inline-flex min-h-11 items-center text-[15px] font-bold text-encre">
          {titre}
        </label>
        <span id={`${prefixe}-${cle}-aide`} className="text-sm text-texte-discret">
          {aide}
        </span>
      </div>
    </div>
  );

  return (
    <form onSubmit={soumettre} noValidate className="flex flex-col gap-3">
      <div className="grid gap-3 sm:grid-cols-[minmax(0,2fr)_minmax(0,3fr)]">
        <div className="flex min-w-0 flex-col gap-1">
          <label htmlFor={idNom} className={etiquette}>
            Nom
          </label>
          <input
            id={idNom}
            value={v.name}
            maxLength={120}
            aria-required="true"
            placeholder="Semisto Day"
            onChange={(e) => {
              setV({ ...v, name: e.target.value });
              if (refus.fautif(idNom)) refus.poser(null);
            }}
            {...(refus.fautif(idNom) || !aideNom ? refus.marque(idNom) : { "aria-describedby": `${idNom}-aide` })}
            className={champ}
          />
          {aideNom && (
            <span id={`${idNom}-aide`} className="text-sm text-texte-discret">
              {aideNom}
            </span>
          )}
        </div>
        <div className="flex min-w-0 flex-col gap-1">
          <label htmlFor={`${prefixe}-description`} className={etiquette}>
            Description (facultative)
          </label>
          <textarea
            id={`${prefixe}-description`}
            value={v.description}
            maxLength={500}
            rows={2}
            placeholder="La réunion mensuelle de tout le collectif"
            onChange={(e) => setV({ ...v, description: e.target.value })}
            className={`${champ} py-2`}
          />
        </div>
      </div>
      <fieldset className="m-0 flex flex-col gap-2 border-0 p-0">
        <legend className="mb-1 p-0 text-sm font-bold text-encre">Préparation de la réunion</legend>
        {caseACocher(
          "topics_call_enabled",
          "Inviter à proposer des points une semaine avant",
          "7 jours avant chaque réunion de ce type, les participants et les organisateurs reçoivent une notification qui les invite à proposer leurs points pour l'ordre du jour.",
        )}
        {caseACocher(
          "organizer_reminder_enabled",
          "Rappeler leur engagement aux organisateurs 5 jours avant",
          "5 jours avant chaque réunion de ce type, les organisateurs reçoivent un rappel avec l'état de l'ordre du jour et ce qui est resté ouvert la dernière fois.",
        )}
        {caseACocher(
          "tasks_reminder_enabled",
          "Rappeler leurs tâches encore ouvertes 3 jours avant",
          "3 jours avant chaque réunion de ce type, les personnes qui portent encore une tâche d'une réunion précédente reçoivent une notification.",
        )}
      </fieldset>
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

const VIDE: ChampsType = { name: "", description: "", topics_call_enabled: false, organizer_reminder_enabled: false, tasks_reminder_enabled: false };

function AjouterType({ annoncer }: { annoncer: (t: string) => void }) {
  const creer = useCreerType();
  const refus = useRefus("type-ajouter-erreur");
  const [tour, setTour] = useState(0);

  const envoyer = (v: ChampsType) => {
    annoncer("");
    creer.mutateAsync(v).then(
      (r) => {
        setTour((n) => n + 1);
        annoncer(`Type « ${v.name} » ajouté.`);
        requestAnimationFrame(() => document.getElementById(`type-${r.meeting_type.id}-titre`)?.focus());
      },
      (x) => refus.poser(`Pas ajouté : ${raison(x, "réessaie.")}`),
    );
  };

  return (
    <section aria-labelledby="type-ajouter" className={`${carte} flex flex-col gap-2 p-4 sm:p-5`}>
      <h2 id="type-ajouter" className="m-0 text-lg font-bold text-encre">
        Ajouter un type de réunion
      </h2>
      <p className="m-0 text-sm text-texte-discret">Les types se gèrent uniquement ici. Sur un événement, on choisit parmi cette liste.</p>
      <FormType key={tour} prefixe="type-ajouter" depart={VIDE} libelle="Ajouter le type" enCours={creer.isPending} envoyer={envoyer} refus={refus} />
    </section>
  );
}

function CarteType({ type, suivant, annoncer }: { type: TypeReunion; suivant?: TypeReunion; annoncer: (t: string) => void }) {
  const modifier = useModifierType();
  const supprimer = useSupprimerType();
  const [mode, setMode] = useState<"lecture" | "modifier" | "supprimer">("lecture");
  const refus = useRefus(`type-${type.id}-erreur`);
  const boutonModifier = useRef<HTMLButtonElement>(null);
  const boutonSupprimer = useRef<HTMLButtonElement>(null);
  const rendreFocus = useFocusApres();
  const question = useRef<HTMLParagraphElement>(null);
  const idT = `type-${type.id}-titre`;
  useEffect(() => {
    if (mode === "modifier") document.getElementById(`type-${type.id}-nom`)?.focus();
    if (mode === "supprimer") question.current?.focus();
  }, [mode, type.id]);

  const enregistrer = (v: ChampsType) => {
    annoncer("");
    modifier.mutate(
      { id: type.id, ...v },
      {
        onSuccess: () => {
          setMode("lecture");
          annoncer(`Type « ${v.name} » mis à jour.`);
          rendreFocus(() => boutonModifier.current);
        },
        onError: (x) => refus.poser(`Pas enregistré : ${raison(x, "réessaie.")}`),
      },
    );
  };

  const lancerSuppression = () => {
    if (supprimer.isPending) return;
    refus.poser(null);
    annoncer("");
    // Une promesse : la carte disparaît avec la liste relue.
    supprimer.mutateAsync(type.id).then(
      () => {
        annoncer(`Type « ${type.nom} » supprimé.`);
        requestAnimationFrame(() => ((suivant && document.getElementById(`type-${suivant.id}-titre`)) ?? document.getElementById("types-liste"))?.focus());
      },
      (x) => {
        setMode("lecture");
        refus.poser(`Pas supprimé : ${raison(x, "réessaie.")}`);
      },
    );
  };

  const consequence =
    type.reunions === 0
      ? "Aucune réunion ne le porte."
      : type.reunions === 1
        ? "La réunion qui le porte est gardée mais n'aura plus de type."
        : `Les ${type.reunions} réunions qui le portent sont gardées mais n'auront plus de type.`;

  return (
    <li className={`${carte} flex flex-col gap-4 p-4 sm:p-5`} aria-labelledby={idT}>
      <div className="flex flex-wrap items-start justify-between gap-3">
        <div className="flex min-w-0 flex-1 basis-56 flex-col gap-1">
          <h3 id={idT} tabIndex={-1} className="m-0 break-words text-lg font-bold text-encre focus:outline-none">
            {type.nom}
          </h3>
          {type.description && <p className="m-0 whitespace-pre-line break-words text-sm text-encre-douce">{type.description}</p>}
          <p className="m-0 flex flex-wrap gap-2 text-sm text-texte-discret">
            <span>{reunions(type.reunions)}</span>
            {type.appel_sujets && <span className="rounded-full bg-tuile-pousse px-2 text-ton-succes">Appel à sujets</span>}
            {type.rappel_organisateurs && <span className="rounded-full bg-tuile-pousse px-2 text-ton-succes">Rappel organisateurs</span>}
            {type.rappel_taches && <span className="rounded-full bg-tuile-pousse px-2 text-ton-succes">Rappel des tâches</span>}
          </p>
        </div>
        <div className="flex flex-wrap items-center gap-1">
          <Lien url={type.page} className={`${lienDiscret} px-2 font-bold text-prune`}>
            Voir la page du type
          </Lien>
          {mode !== "modifier" && (
            <button
              ref={boutonModifier}
              type="button"
              onClick={() => setMode("modifier")}
              aria-label={`Modifier le type ${type.nom}`}
              className={`${bouton} px-3 text-prune hover:bg-survol-liste`}
            >
              Modifier
            </button>
          )}
          {mode !== "supprimer" && (
            <button
              ref={boutonSupprimer}
              type="button"
              onClick={() => setMode("supprimer")}
              aria-label={`Supprimer le type ${type.nom}`}
              className={`${bouton} px-3 text-alerte hover:bg-tuile-rose`}
            >
              Supprimer
            </button>
          )}
        </div>
      </div>

      {mode === "supprimer" && (
        <div className="flex flex-wrap items-center gap-3 rounded-xl bg-fond-vide p-3">
          <p ref={question} tabIndex={-1} className="m-0 basis-full text-sm font-bold text-encre focus:outline-none">
            Supprimer le type « {type.nom} » ? {consequence} Ses liens utiles seront supprimés.
          </p>
          <button type="button" onClick={lancerSuppression} aria-disabled={supprimer.isPending || undefined} className={`${bouton} border-2 border-alerte bg-white text-alerte aria-disabled:opacity-60`}>
            {supprimer.isPending ? "Suppression…" : "Supprimer le type"}
          </button>
          <button
            type="button"
            onClick={() => {
              setMode("lecture");
              rendreFocus(() => boutonSupprimer.current);
            }}
            className={lienDiscret}
          >
            Annuler
          </button>
        </div>
      )}

      {mode === "modifier" ? (
        <div className="rounded-xl bg-fond-vide p-3">
          <FormType
            prefixe={`type-${type.id}`}
            depart={{ name: type.nom, description: type.description, topics_call_enabled: type.appel_sujets, organizer_reminder_enabled: type.rappel_organisateurs, tasks_reminder_enabled: type.rappel_taches }}
            libelle="Enregistrer"
            aideNom="Toutes les réunions de ce type suivent le nouveau nom."
            enCours={modifier.isPending}
            envoyer={enregistrer}
            annuler={() => {
              refus.poser(null);
              setMode("lecture");
              rendreFocus(() => boutonModifier.current);
            }}
            refus={refus}
          />
        </div>
      ) : (
        refus.message
      )}

      <Liens type={type} annoncer={annoncer} />
    </li>
  );
}

function Liens({ type, annoncer }: { type: TypeReunion; annoncer: (t: string) => void }) {
  const id = `type-${type.id}-liens`;
  return (
    <div className="flex flex-col gap-3 border-t border-encre/10 pt-4">
      <h4 id={id} tabIndex={-1} className="m-0 text-sm font-bold text-encre-douce focus:outline-none">
        Liens utiles <span className="font-normal text-texte-discret">({type.liens.length})</span>
      </h4>
      <p className="m-0 text-sm text-texte-discret">
        {type.liens.length === 0
          ? "Aucun lien pour l'instant : la fiche des réunions de ce type n'affiche pas la section."
          : `Ces liens s'affichent, dans cet ordre, sur la fiche de chaque réunion « ${type.nom} ».`}
      </p>
      {type.liens.length > 0 && (
        <ol aria-labelledby={id} className="m-0 flex list-none flex-col gap-2 p-0">
          {type.liens.map((l, i) => (
            <LigneLien key={l.id} type={type} lien={l} rang={i} annoncer={annoncer} />
          ))}
        </ol>
      )}
      <FormLien type={type} annoncer={annoncer} />
    </div>
  );
}

function ChampsLien({
  prefixe,
  libelle,
  url,
  setLibelle,
  setUrl,
  refus,
}: {
  prefixe: string;
  libelle: string;
  url: string;
  setLibelle: (v: string) => void;
  setUrl: (v: string) => void;
  refus: ReturnType<typeof useRefus>;
}) {
  return (
    <div className="grid gap-3 sm:grid-cols-[minmax(0,2fr)_minmax(0,3fr)]">
      <div className="flex min-w-0 flex-col gap-1">
        <label htmlFor={`${prefixe}-libelle`} className={etiquette}>
          Libellé
        </label>
        <input
          id={`${prefixe}-libelle`}
          value={libelle}
          maxLength={120}
          placeholder="Dossier partagé"
          onChange={(e) => {
            setLibelle(e.target.value);
            if (refus.fautif(`${prefixe}-libelle`)) refus.poser(null);
          }}
          {...refus.marque(`${prefixe}-libelle`)}
          className={champ}
        />
      </div>
      <div className="flex min-w-0 flex-col gap-1">
        <label htmlFor={`${prefixe}-url`} className={etiquette}>
          Adresse
        </label>
        <input
          id={`${prefixe}-url`}
          value={url}
          maxLength={2000}
          inputMode="url"
          placeholder="https://… ou /projects/…"
          onChange={(e) => {
            setUrl(e.target.value);
            if (refus.fautif(`${prefixe}-url`)) refus.poser(null);
          }}
          {...(refus.fautif(`${prefixe}-url`) ? refus.marque(`${prefixe}-url`) : { "aria-describedby": `${prefixe}-url-aide` })}
          className={champ}
        />
        <span id={`${prefixe}-url-aide`} className="text-sm text-texte-discret">
          Une adresse complète (https://…) s'ouvre dans un nouvel onglet ; un chemin de My Semisto (/…) s'ouvre sur place.
        </span>
      </div>
    </div>
  );
}

// Les refus d'un lien, côté client, avant l'aller-retour : les mêmes que le modèle.
function verifierLien(prefixe: string, libelle: string, url: string, refus: ReturnType<typeof useRefus>) {
  if (!libelle.trim()) {
    refus.poser("Libellé : à remplir.", `${prefixe}-libelle`);
    return false;
  }
  if (!ADRESSE.test(url.trim())) {
    refus.poser("Adresse : une adresse complète (https://…) ou un chemin de My Semisto (/…).", `${prefixe}-url`);
    return false;
  }
  refus.poser(null);
  return true;
}

function FormLien({ type, annoncer }: { type: TypeReunion; annoncer: (t: string) => void }) {
  const ajouter = useAjouterLien();
  const prefixe = `type-${type.id}-lien-nouveau`;
  const [libelle, setLibelle] = useState("");
  const [url, setUrl] = useState("");
  const refus = useRefus(`${prefixe}-erreur`);

  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    if (ajouter.isPending || !verifierLien(prefixe, libelle, url, refus)) return;
    annoncer("");
    const l = libelle.trim();
    ajouter.mutate(
      { typeId: type.id, label: l, url: url.trim() },
      {
        onSuccess: () => {
          setLibelle("");
          setUrl("");
          annoncer(`Lien « ${l} » ajouté en bas de la liste.`);
        },
        onError: (x) => refus.poser(`Pas ajouté : ${raison(x, "réessaie.")}`),
      },
    );
  };

  return (
    <form onSubmit={envoyer} noValidate aria-label={`Ajouter un lien à ${type.nom}`} className="flex flex-col gap-3 rounded-xl bg-fond-vide p-3">
      <ChampsLien prefixe={prefixe} libelle={libelle} url={url} setLibelle={setLibelle} setUrl={setUrl} refus={refus} />
      {refus.message}
      <div>
        <button type="submit" aria-disabled={ajouter.isPending || undefined} className={`${bouton} bg-encre text-white aria-disabled:opacity-60`}>
          {ajouter.isPending ? "Ajout…" : "Ajouter le lien"}
        </button>
      </div>
    </form>
  );
}

function LigneLien({ type, lien, rang, annoncer }: { type: TypeReunion; lien: LienUtile; rang: number; annoncer: (t: string) => void }) {
  const deplacer = useDeplacerLien();
  const modifier = useModifierLien();
  const supprimer = useSupprimerLien();
  const [mode, setMode] = useState<"lecture" | "modifier" | "supprimer">("lecture");
  const [libelle, setLibelle] = useState(lien.libelle);
  const [url, setUrl] = useState(lien.url);
  const prefixe = `lien-${lien.id}`;
  const refus = useRefus(`${prefixe}-erreur`);
  const question = useRef<HTMLParagraphElement>(null);
  const premier = rang === 0;
  const dernier = rang === type.liens.length - 1;
  useEffect(() => {
    if (mode === "modifier") document.getElementById(`${prefixe}-libelle`)?.focus();
    if (mode === "supprimer") question.current?.focus();
  }, [mode, prefixe]);

  const rendreFocus = useFocusApres();
  const retour = (quoi: string) => rendreFocus(`${prefixe}-${quoi}`);

  const bouger = (direction: "up" | "down") => {
    if (deplacer.isPending || (direction === "up" ? premier : dernier)) return;
    refus.poser(null);
    annoncer("");
    deplacer.mutateAsync({ typeId: type.id, id: lien.id, direction }).then(
      () => {
        const nouveau = direction === "up" ? rang : rang + 2;
        annoncer(`« ${lien.libelle} » est maintenant ${nouveau === 1 ? "le premier" : `le ${nouveau}e`} sur ${type.liens.length}.`);
        // Arrivé au bout, son bouton ne bouge plus : le focus passe à l'autre.
        const bout = direction === "up" ? nouveau === 1 : nouveau === type.liens.length;
        retour(bout ? (direction === "up" ? "down" : "up") : direction);
      },
      (x) => refus.poser(`Pas déplacé : ${raison(x, "réessaie.")}`),
    );
  };

  const enregistrer = (e: FormEvent) => {
    e.preventDefault();
    if (modifier.isPending || !verifierLien(prefixe, libelle, url, refus)) return;
    annoncer("");
    const l = libelle.trim();
    modifier.mutate(
      { typeId: type.id, id: lien.id, label: l, url: url.trim() },
      {
        onSuccess: () => {
          setMode("lecture");
          annoncer(`Lien « ${l} » mis à jour.`);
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
    const voisin = type.liens[rang + 1] ?? type.liens[rang - 1];
    supprimer.mutateAsync({ typeId: type.id, id: lien.id }).then(
      () => {
        annoncer(`Lien « ${lien.libelle} » retiré.`);
        requestAnimationFrame(() => ((voisin && document.getElementById(`lien-${voisin.id}-modifier`)) ?? document.getElementById(`type-${type.id}-liens`))?.focus());
      },
      (x) => {
        setMode("lecture");
        refus.poser(`Pas retiré : ${raison(x, "réessaie.")}`);
      },
    );
  };

  if (mode === "modifier") {
    return (
      <li className="rounded-xl bg-fond-vide p-3">
        <form onSubmit={enregistrer} noValidate aria-label={`Modifier le lien ${lien.libelle}`} className="flex flex-col gap-3">
          <ChampsLien prefixe={prefixe} libelle={libelle} url={url} setLibelle={setLibelle} setUrl={setUrl} refus={refus} />
          {refus.message}
          <div className="flex flex-wrap items-center gap-3">
            <button type="submit" aria-disabled={modifier.isPending || undefined} className={`${bouton} bg-encre text-white aria-disabled:opacity-60`}>
              {modifier.isPending ? "Envoi…" : "Enregistrer"}
            </button>
            <button
              type="button"
              onClick={() => {
                refus.poser(null);
                setLibelle(lien.libelle);
                setUrl(lien.url);
                setMode("lecture");
                retour("modifier");
              }}
              className={lienDiscret}
            >
              Annuler
            </button>
          </div>
        </form>
      </li>
    );
  }

  const fleche = (direction: "up" | "down") => {
    const bout = direction === "up" ? premier : dernier;
    const nom = `${direction === "up" ? "Monter" : "Descendre"} « ${lien.libelle} »`;
    return (
      <button
        id={`${prefixe}-${direction}`}
        type="button"
        onClick={() => bouger(direction)}
        aria-disabled={bout || deplacer.isPending || undefined}
        aria-label={nom}
        className={`${bouton} w-11 px-0 text-encre-douce hover:bg-survol-liste aria-disabled:opacity-40`}
      >
        <svg className="h-5 w-5" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
          <path d={direction === "up" ? "M6 15l6-6 6 6" : "M6 9l6 6 6-6"} />
        </svg>
      </button>
    );
  };

  return (
    <li className="flex flex-col gap-2 rounded-xl bg-fond-vide px-3 py-2">
      <div className="flex flex-col gap-2 sm:flex-row sm:items-center sm:justify-between">
        <div className="flex min-w-0 flex-col">
          <a
            href={lien.url}
            {...(lien.interne ? {} : { target: "_blank", rel: "noopener noreferrer" })}
            className={`inline-flex min-h-11 items-center break-all font-bold text-prune underline ${focus}`}
          >
            {lien.libelle}
            {!lien.interne && <span className="sr-only"> (s'ouvre dans un nouvel onglet)</span>}
          </a>
          <span className="flex min-w-0 items-center gap-2 text-sm text-texte-discret">
            <span className={`flex-none rounded-full px-2 ${lien.interne ? "bg-encre/7 text-encre-douce" : "bg-tuile-pousse text-ton-succes"}`}>
              {lien.interne ? "interne" : "externe"}
            </span>
            <span className="min-w-0 break-all">{lien.url}</span>
          </span>
        </div>
        <div className="-ml-2 flex flex-none flex-wrap items-center gap-1 sm:ml-0">
          {fleche("up")}
          {fleche("down")}
          <button
            id={`${prefixe}-modifier`}
            type="button"
            onClick={() => setMode("modifier")}
            aria-label={`Modifier le lien ${lien.libelle}`}
            className={`${bouton} px-3 text-prune hover:bg-survol-liste`}
          >
            Modifier
          </button>
          {mode !== "supprimer" && (
            <button
              id={`${prefixe}-supprimer`}
              type="button"
              onClick={() => setMode("supprimer")}
              aria-label={`Retirer le lien ${lien.libelle}`}
              className={`${bouton} px-3 text-alerte hover:bg-tuile-rose`}
            >
              Retirer
            </button>
          )}
        </div>
      </div>
      {mode === "supprimer" && (
        <div className="flex flex-wrap items-center gap-3">
          <p ref={question} tabIndex={-1} className="m-0 basis-full text-sm font-bold text-encre focus:outline-none">
            Retirer le lien « {lien.libelle} » ? Il disparaîtra de la fiche de toutes les réunions de ce type.
          </p>
          <button type="button" onClick={lancerSuppression} aria-disabled={supprimer.isPending || undefined} className={`${bouton} border-2 border-alerte bg-white text-alerte aria-disabled:opacity-60`}>
            {supprimer.isPending ? "Retrait…" : "Retirer le lien"}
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
      {refus.message}
    </li>
  );
}
