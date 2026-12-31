import { useEffect, useRef, useState, type FormEvent } from "react";
import {
  useAddLink,
  useCreateType,
  useMoveLink,
  useEditLink,
  useEditType,
  useMeetingTypeSettings,
  useDeleteLink,
  useDeleteType,
  type FieldsType,
  type UsefulLink,
  type MeetingType,
} from "../../api/hubSettingsScreens";
import { AppLink } from "../academy/AcademyLayout";
import { buttonClass, SettingsFrame, cardClass, field as fieldClass, label as labelClass, focus, subtleLink as subtleLinkClass, reason, useHubAdmin, useFocusAfter, useRefusal } from "./SettingsLayout";

// Les Types de réunion des Réglages du hub, d'après les écrans v1
// `/hub_settings/meeting_types` (la liste, l'ajout) et `/hub_settings/meeting_types/:id`
// (renommer, supprimer, les liens utiles dans l'ordre, l'appel à sujets J-7 et
// le rappel aux organisateurs J-5). Le seul endroit où un type naît : sur un
// événement, on choisit parmi cette liste. Admins du hub.
//
// La description reste un texte simple, comme en v1 : elle est stockée et
// affichée telle quelle (500 caractères), sans mise en forme.

const meetings = (n: number) => (n === 0 ? "Aucune réunion" : n === 1 ? "1 réunion" : `${n} réunions`);
const ADDRESS = /^(\/(?![/\\])\S*|https?:\/\/[^\s/]+\S*)$/i;

export function MeetingTypes() {
  const admin = useHubAdmin();
  const query = useMeetingTypeSettings(admin === true);
  const [announcement, setAnnouncement] = useState("");

  return (
    <SettingsFrame titre="Types de réunion" screen="types_reunion" admin={admin} query={query}>
      {(d) => (
        <>
          <p role="status" className="m-0 font-bold text-encre empty:sr-only">
            {announcement}
          </p>
          <AddType announce={setAnnouncement} />
          <section aria-labelledby="types-liste" className="flex flex-col gap-3">
            <h2 id="types-liste" tabIndex={-1} className="m-0 text-lg font-bold text-encre focus:outline-none">
              Types du hub <span className="font-normal text-texte-discret">({d.types.length})</span>
            </h2>
            <p className="m-0 text-sm text-texte-discret">
              Les réunions récurrentes du hub. Sur chacune, des liens utiles qu'on retrouve sur la fiche de toutes ses éditions, et l'invitation à préparer la
              réunion.
            </p>
            {d.types.length === 0 ? (
              <p className={`${cardClass} m-0 px-4 py-3 text-sm text-texte-discret`}>Aucun type de réunion pour l'instant.</p>
            ) : (
              <ul className="m-0 flex list-none flex-col gap-4 p-0">
                {d.types.map((t, i) => (
                  <CardType key={t.id} type={t} following={d.types[i + 1] ?? d.types[i - 1]} announce={setAnnouncement} />
                ))}
              </ul>
            )}
          </section>
        </>
      )}
    </SettingsFrame>
  );
}

// Le formulaire d'un type : le même pour l'ajout et la modification.
function FormType({
  prefix,
  departure: departure,
  libelle: label,
  inProgress,
  send_out: send,
  cancel,
  refus: refusal,
  nameHelp,
}: {
  nameHelp?: string;
  prefix: string;
  departure: FieldsType;
  libelle: string;
  inProgress: boolean;
  send_out: (v: FieldsType) => void;
  cancel?: () => void;
  refus: ReturnType<typeof useRefusal>;
}) {
  const [v, setV] = useState<FieldsType>(departure);
  const nameId = `${prefix}-nom`;
  const submit = (e: FormEvent) => {
    e.preventDefault();
    if (inProgress) return;
    if (!v.name.trim()) {
      refusal.set("Nom : à remplir.", nameId);
      return;
    }
    refusal.set(null);
    send({ ...v, name: v.name.trim(), description: v.description.trim() });
  };
  const checkbox = (key: "topics_call_enabled" | "organizer_reminder_enabled" | "tasks_reminder_enabled", title: string, help: string) => (
    <div className="flex items-start gap-3">
      <input
        id={`${prefix}-${key}`}
        type="checkbox"
        checked={v[key]}
        onChange={(e) => setV({ ...v, [key]: e.target.checked })}
        aria-describedby={`${prefix}-${key}-aide`}
        className="mt-3 h-5 w-5 flex-none accent-prune"
      />
      <div className="flex min-w-0 flex-col">
        <label htmlFor={`${prefix}-${key}`} className="inline-flex min-h-11 items-center text-[15px] font-bold text-encre">
          {title}
        </label>
        <span id={`${prefix}-${key}-aide`} className="text-sm text-texte-discret">
          {help}
        </span>
      </div>
    </div>
  );

  return (
    <form onSubmit={submit} noValidate className="flex flex-col gap-3">
      <div className="grid gap-3 sm:grid-cols-[minmax(0,2fr)_minmax(0,3fr)]">
        <div className="flex min-w-0 flex-col gap-1">
          <label htmlFor={nameId} className={labelClass}>
            Nom
          </label>
          <input
            id={nameId}
            value={v.name}
            maxLength={120}
            aria-required="true"
            placeholder="Semisto Day"
            onChange={(e) => {
              setV({ ...v, name: e.target.value });
              if (refusal.faulty(nameId)) refusal.set(null);
            }}
            {...(refusal.faulty(nameId) || !nameHelp ? refusal.mark(nameId) : { "aria-describedby": `${nameId}-aide` })}
            className={fieldClass}
          />
          {nameHelp && (
            <span id={`${nameId}-aide`} className="text-sm text-texte-discret">
              {nameHelp}
            </span>
          )}
        </div>
        <div className="flex min-w-0 flex-col gap-1">
          <label htmlFor={`${prefix}-description`} className={labelClass}>
            Description (facultative)
          </label>
          <textarea
            id={`${prefix}-description`}
            value={v.description}
            maxLength={500}
            rows={2}
            placeholder="La réunion mensuelle de tout le collectif"
            onChange={(e) => setV({ ...v, description: e.target.value })}
            className={`${fieldClass} py-2`}
          />
        </div>
      </div>
      <fieldset className="m-0 flex flex-col gap-2 border-0 p-0">
        <legend className="mb-1 p-0 text-sm font-bold text-encre">Préparation de la réunion</legend>
        {checkbox(
          "topics_call_enabled",
          "Inviter à proposer des points une semaine avant",
          "7 jours avant chaque réunion de ce type, les participants et les organisateurs reçoivent une notification qui les invite à proposer leurs points pour l'ordre du jour.",
        )}
        {checkbox(
          "organizer_reminder_enabled",
          "Rappeler leur engagement aux organisateurs 5 jours avant",
          "5 jours avant chaque réunion de ce type, les organisateurs reçoivent un rappel avec l'état de l'ordre du jour et ce qui est resté ouvert la dernière fois.",
        )}
        {checkbox(
          "tasks_reminder_enabled",
          "Rappeler leurs tâches encore ouvertes 3 jours avant",
          "3 jours avant chaque réunion de ce type, les personnes qui portent encore une tâche d'une réunion précédente reçoivent une notification.",
        )}
      </fieldset>
      {refusal.message}
      <div className="flex flex-wrap items-center gap-3">
        <button type="submit" aria-disabled={inProgress || undefined} className={`${buttonClass} bg-encre text-white aria-disabled:opacity-60`}>
          {inProgress ? "Envoi…" : label}
        </button>
        {cancel && (
          <button type="button" onClick={cancel} className={subtleLinkClass}>
            Annuler
          </button>
        )}
      </div>
    </form>
  );
}

const EMPTY: FieldsType = { name: "", description: "", topics_call_enabled: false, organizer_reminder_enabled: false, tasks_reminder_enabled: false };

function AddType({ announce }: { announce: (t: string) => void }) {
  const create = useCreateType();
  const refusal = useRefusal("type-ajouter-erreur");
  const [tour, setTour] = useState(0);

  const send = (v: FieldsType) => {
    announce("");
    create.mutateAsync(v).then(
      (r) => {
        setTour((n) => n + 1);
        announce(`Type « ${v.name} » ajouté.`);
        requestAnimationFrame(() => document.getElementById(`type-${r.meeting_type.id}-titre`)?.focus());
      },
      (x) => refusal.set(`Pas ajouté : ${reason(x, "réessaie.")}`),
    );
  };

  return (
    <section aria-labelledby="type-ajouter" className={`${cardClass} flex flex-col gap-2 p-4 sm:p-5`}>
      <h2 id="type-ajouter" className="m-0 text-lg font-bold text-encre">
        Ajouter un type de réunion
      </h2>
      <p className="m-0 text-sm text-texte-discret">Les types se gèrent uniquement ici. Sur un événement, on choisit parmi cette liste.</p>
      <FormType key={tour} prefix="type-ajouter" departure={EMPTY} libelle="Ajouter le type" inProgress={create.isPending} send_out={send} refus={refusal} />
    </section>
  );
}

function CardType({ type, following: next, announce }: { type: MeetingType; following?: MeetingType; announce: (t: string) => void }) {
  const edit = useEditType();
  const remove = useDeleteType();
  const [mode, setMode] = useState<"lecture" | "modifier" | "supprimer">("lecture");
  const refusal = useRefusal(`type-${type.id}-erreur`);
  const editButton = useRef<HTMLButtonElement>(null);
  const deleteButton = useRef<HTMLButtonElement>(null);
  const renderFocus = useFocusAfter();
  const question = useRef<HTMLParagraphElement>(null);
  const idT = `type-${type.id}-titre`;
  useEffect(() => {
    if (mode === "modifier") document.getElementById(`type-${type.id}-nom`)?.focus();
    if (mode === "supprimer") question.current?.focus();
  }, [mode, type.id]);

  const save = (v: FieldsType) => {
    announce("");
    edit.mutate(
      { id: type.id, ...v },
      {
        onSuccess: () => {
          setMode("lecture");
          announce(`Type « ${v.name} » mis à jour.`);
          renderFocus(() => editButton.current);
        },
        onError: (x) => refusal.set(`Pas enregistré : ${reason(x, "réessaie.")}`),
      },
    );
  };

  const launchDeletion = () => {
    if (remove.isPending) return;
    refusal.set(null);
    announce("");
    // Une promesse : la carte disparaît avec la liste relue.
    remove.mutateAsync(type.id).then(
      () => {
        announce(`Type « ${type.nom} » supprimé.`);
        requestAnimationFrame(() => ((next && document.getElementById(`type-${next.id}-titre`)) ?? document.getElementById("types-liste"))?.focus());
      },
      (x) => {
        setMode("lecture");
        refusal.set(`Pas supprimé : ${reason(x, "réessaie.")}`);
      },
    );
  };

  const consequence =
    type.meetings === 0
      ? "Aucune réunion ne le porte."
      : type.meetings === 1
        ? "La réunion qui le porte est gardée mais n'aura plus de type."
        : `Les ${type.meetings} réunions qui le portent sont gardées mais n'auront plus de type.`;

  return (
    <li className={`${cardClass} flex flex-col gap-4 p-4 sm:p-5`} aria-labelledby={idT}>
      <div className="flex flex-wrap items-start justify-between gap-3">
        <div className="flex min-w-0 flex-1 basis-56 flex-col gap-1">
          <h3 id={idT} tabIndex={-1} className="m-0 break-words text-lg font-bold text-encre focus:outline-none">
            {type.nom}
          </h3>
          {type.description && <p className="m-0 whitespace-pre-line break-words text-sm text-encre-douce">{type.description}</p>}
          <p className="m-0 flex flex-wrap gap-2 text-sm text-texte-discret">
            <span>{meetings(type.meetings)}</span>
            {type.topics_call && <span className="rounded-full bg-tuile-pousse px-2 text-ton-succes">Appel à sujets</span>}
            {type.organizers_reminder && <span className="rounded-full bg-tuile-pousse px-2 text-ton-succes">Rappel organisateurs</span>}
            {type.tasks_reminder && <span className="rounded-full bg-tuile-pousse px-2 text-ton-succes">Rappel des tâches</span>}
          </p>
        </div>
        <div className="flex flex-wrap items-center gap-1">
          <AppLink url={type.page} className={`${subtleLinkClass} px-2 font-bold text-prune`}>
            Voir la page du type
          </AppLink>
          {mode !== "modifier" && (
            <button
              ref={editButton}
              type="button"
              onClick={() => setMode("modifier")}
              aria-label={`Modifier le type ${type.nom}`}
              className={`${buttonClass} px-3 text-prune hover:bg-survol-liste`}
            >
              Modifier
            </button>
          )}
          {mode !== "supprimer" && (
            <button
              ref={deleteButton}
              type="button"
              onClick={() => setMode("supprimer")}
              aria-label={`Supprimer le type ${type.nom}`}
              className={`${buttonClass} px-3 text-alerte hover:bg-tuile-rose`}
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
          <button type="button" onClick={launchDeletion} aria-disabled={remove.isPending || undefined} className={`${buttonClass} border-2 border-alerte bg-white text-alerte aria-disabled:opacity-60`}>
            {remove.isPending ? "Suppression…" : "Supprimer le type"}
          </button>
          <button
            type="button"
            onClick={() => {
              setMode("lecture");
              renderFocus(() => deleteButton.current);
            }}
            className={subtleLinkClass}
          >
            Annuler
          </button>
        </div>
      )}

      {mode === "modifier" ? (
        <div className="rounded-xl bg-fond-vide p-3">
          <FormType
            prefix={`type-${type.id}`}
            departure={{ name: type.nom, description: type.description, topics_call_enabled: type.topics_call, organizer_reminder_enabled: type.organizers_reminder, tasks_reminder_enabled: type.tasks_reminder }}
            libelle="Enregistrer"
            nameHelp="Toutes les réunions de ce type suivent le nouveau nom."
            inProgress={edit.isPending}
            send_out={save}
            cancel={() => {
              refusal.set(null);
              setMode("lecture");
              renderFocus(() => editButton.current);
            }}
            refus={refusal}
          />
        </div>
      ) : (
        refusal.message
      )}

      <Links type={type} announce={announce} />
    </li>
  );
}

function Links({ type, announce }: { type: MeetingType; announce: (t: string) => void }) {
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
            <LinkRow key={l.id} type={type} lien={l} rang={i} announce={announce} />
          ))}
        </ol>
      )}
      <LinkForm type={type} announce={announce} />
    </div>
  );
}

function LinkFields({
  prefix,
  libelle: label,
  url,
  setLabel,
  setUrl,
  refus: refusal,
}: {
  prefix: string;
  libelle: string;
  url: string;
  setLabel: (v: string) => void;
  setUrl: (v: string) => void;
  refus: ReturnType<typeof useRefusal>;
}) {
  return (
    <div className="grid gap-3 sm:grid-cols-[minmax(0,2fr)_minmax(0,3fr)]">
      <div className="flex min-w-0 flex-col gap-1">
        <label htmlFor={`${prefix}-libelle`} className={labelClass}>
          Libellé
        </label>
        <input
          id={`${prefix}-libelle`}
          value={label}
          maxLength={120}
          placeholder="Dossier partagé"
          onChange={(e) => {
            setLabel(e.target.value);
            if (refusal.faulty(`${prefix}-libelle`)) refusal.set(null);
          }}
          {...refusal.mark(`${prefix}-libelle`)}
          className={fieldClass}
        />
      </div>
      <div className="flex min-w-0 flex-col gap-1">
        <label htmlFor={`${prefix}-url`} className={labelClass}>
          Adresse
        </label>
        <input
          id={`${prefix}-url`}
          value={url}
          maxLength={2000}
          inputMode="url"
          placeholder="https://… ou /projects/…"
          onChange={(e) => {
            setUrl(e.target.value);
            if (refusal.faulty(`${prefix}-url`)) refusal.set(null);
          }}
          {...(refusal.faulty(`${prefix}-url`) ? refusal.mark(`${prefix}-url`) : { "aria-describedby": `${prefix}-url-aide` })}
          className={fieldClass}
        />
        <span id={`${prefix}-url-aide`} className="text-sm text-texte-discret">
          Une adresse complète (https://…) s'ouvre dans un nouvel onglet ; un chemin de My Semisto (/…) s'ouvre sur place.
        </span>
      </div>
    </div>
  );
}

// Les refus d'un lien, côté client, avant l'aller-retour : les mêmes que le modèle.
function checkLink(prefix: string, label: string, url: string, refusal: ReturnType<typeof useRefusal>) {
  if (!label.trim()) {
    refusal.set("Libellé : à remplir.", `${prefix}-libelle`);
    return false;
  }
  if (!ADDRESS.test(url.trim())) {
    refusal.set("Adresse : une adresse complète (https://…) ou un chemin de My Semisto (/…).", `${prefix}-url`);
    return false;
  }
  refusal.set(null);
  return true;
}

function LinkForm({ type, announce }: { type: MeetingType; announce: (t: string) => void }) {
  const add = useAddLink();
  const prefix = `type-${type.id}-lien-nouveau`;
  const [label, setLabel] = useState("");
  const [url, setUrl] = useState("");
  const refusal = useRefusal(`${prefix}-erreur`);

  const send = (e: FormEvent) => {
    e.preventDefault();
    if (add.isPending || !checkLink(prefix, label, url, refusal)) return;
    announce("");
    const l = label.trim();
    add.mutate(
      { typeId: type.id, label: l, url: url.trim() },
      {
        onSuccess: () => {
          setLabel("");
          setUrl("");
          announce(`Lien « ${l} » ajouté en bas de la liste.`);
        },
        onError: (x) => refusal.set(`Pas ajouté : ${reason(x, "réessaie.")}`),
      },
    );
  };

  return (
    <form onSubmit={send} noValidate aria-label={`Ajouter un lien à ${type.nom}`} className="flex flex-col gap-3 rounded-xl bg-fond-vide p-3">
      <LinkFields prefix={prefix} libelle={label} url={url} setLabel={setLabel} setUrl={setUrl} refus={refusal} />
      {refusal.message}
      <div>
        <button type="submit" aria-disabled={add.isPending || undefined} className={`${buttonClass} bg-encre text-white aria-disabled:opacity-60`}>
          {add.isPending ? "Ajout…" : "Ajouter le lien"}
        </button>
      </div>
    </form>
  );
}

function LinkRow({ type, lien: link, rang: rank, announce }: { type: MeetingType; lien: UsefulLink; rang: number; announce: (t: string) => void }) {
  const move = useMoveLink();
  const edit = useEditLink();
  const remove = useDeleteLink();
  const [mode, setMode] = useState<"lecture" | "modifier" | "supprimer">("lecture");
  const [label, setLabel] = useState(link.libelle);
  const [url, setUrl] = useState(link.url);
  const prefix = `lien-${link.id}`;
  const refusal = useRefusal(`${prefix}-erreur`);
  const question = useRef<HTMLParagraphElement>(null);
  const first = rank === 0;
  const last = rank === type.liens.length - 1;
  useEffect(() => {
    if (mode === "modifier") document.getElementById(`${prefix}-libelle`)?.focus();
    if (mode === "supprimer") question.current?.focus();
  }, [mode, prefix]);

  const renderFocus = useFocusAfter();
  const back = (what: string) => renderFocus(`${prefix}-${what}`);

  const shift = (direction: "up" | "down") => {
    if (move.isPending || (direction === "up" ? first : last)) return;
    refusal.set(null);
    announce("");
    move.mutateAsync({ typeId: type.id, id: link.id, direction }).then(
      () => {
        const fresh = direction === "up" ? rank : rank + 2;
        announce(`« ${link.libelle} » est maintenant ${fresh === 1 ? "le premier" : `le ${fresh}e`} sur ${type.liens.length}.`);
        // Arrivé au bout, son bouton ne bouge plus : le focus passe à l'autre.
        const end = direction === "up" ? fresh === 1 : fresh === type.liens.length;
        back(end ? (direction === "up" ? "down" : "up") : direction);
      },
      (x) => refusal.set(`Pas déplacé : ${reason(x, "réessaie.")}`),
    );
  };

  const save = (e: FormEvent) => {
    e.preventDefault();
    if (edit.isPending || !checkLink(prefix, label, url, refusal)) return;
    announce("");
    const l = label.trim();
    edit.mutate(
      { typeId: type.id, id: link.id, label: l, url: url.trim() },
      {
        onSuccess: () => {
          setMode("lecture");
          announce(`Lien « ${l} » mis à jour.`);
          back("modifier");
        },
        onError: (x) => refusal.set(`Pas enregistré : ${reason(x, "réessaie.")}`),
      },
    );
  };

  const launchDeletion = () => {
    if (remove.isPending) return;
    refusal.set(null);
    announce("");
    const neighbour = type.liens[rank + 1] ?? type.liens[rank - 1];
    remove.mutateAsync({ typeId: type.id, id: link.id }).then(
      () => {
        announce(`Lien « ${link.libelle} » retiré.`);
        requestAnimationFrame(() => ((neighbour && document.getElementById(`lien-${neighbour.id}-modifier`)) ?? document.getElementById(`type-${type.id}-liens`))?.focus());
      },
      (x) => {
        setMode("lecture");
        refusal.set(`Pas retiré : ${reason(x, "réessaie.")}`);
      },
    );
  };

  if (mode === "modifier") {
    return (
      <li className="rounded-xl bg-fond-vide p-3">
        <form onSubmit={save} noValidate aria-label={`Modifier le lien ${link.libelle}`} className="flex flex-col gap-3">
          <LinkFields prefix={prefix} libelle={label} url={url} setLabel={setLabel} setUrl={setUrl} refus={refusal} />
          {refusal.message}
          <div className="flex flex-wrap items-center gap-3">
            <button type="submit" aria-disabled={edit.isPending || undefined} className={`${buttonClass} bg-encre text-white aria-disabled:opacity-60`}>
              {edit.isPending ? "Envoi…" : "Enregistrer"}
            </button>
            <button
              type="button"
              onClick={() => {
                refusal.set(null);
                setLabel(link.libelle);
                setUrl(link.url);
                setMode("lecture");
                back("modifier");
              }}
              className={subtleLinkClass}
            >
              Annuler
            </button>
          </div>
        </form>
      </li>
    );
  }

  const arrow = (direction: "up" | "down") => {
    const end = direction === "up" ? first : last;
    const name = `${direction === "up" ? "Monter" : "Descendre"} « ${link.libelle} »`;
    return (
      <button
        id={`${prefix}-${direction}`}
        type="button"
        onClick={() => shift(direction)}
        aria-disabled={end || move.isPending || undefined}
        aria-label={name}
        className={`${buttonClass} w-11 px-0 text-encre-douce hover:bg-survol-liste aria-disabled:opacity-40`}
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
            href={link.url}
            {...(link.interne ? {} : { target: "_blank", rel: "noopener noreferrer" })}
            className={`inline-flex min-h-11 items-center break-all font-bold text-prune underline ${focus}`}
          >
            {link.libelle}
            {!link.interne && <span className="sr-only"> (s'ouvre dans un nouvel onglet)</span>}
          </a>
          <span className="flex min-w-0 items-center gap-2 text-sm text-texte-discret">
            <span className={`flex-none rounded-full px-2 ${link.interne ? "bg-encre/7 text-encre-douce" : "bg-tuile-pousse text-ton-succes"}`}>
              {link.interne ? "interne" : "externe"}
            </span>
            <span className="min-w-0 break-all">{link.url}</span>
          </span>
        </div>
        <div className="-ml-2 flex flex-none flex-wrap items-center gap-1 sm:ml-0">
          {arrow("up")}
          {arrow("down")}
          <button
            id={`${prefix}-modifier`}
            type="button"
            onClick={() => setMode("modifier")}
            aria-label={`Modifier le lien ${link.libelle}`}
            className={`${buttonClass} px-3 text-prune hover:bg-survol-liste`}
          >
            Modifier
          </button>
          {mode !== "supprimer" && (
            <button
              id={`${prefix}-supprimer`}
              type="button"
              onClick={() => setMode("supprimer")}
              aria-label={`Retirer le lien ${link.libelle}`}
              className={`${buttonClass} px-3 text-alerte hover:bg-tuile-rose`}
            >
              Retirer
            </button>
          )}
        </div>
      </div>
      {mode === "supprimer" && (
        <div className="flex flex-wrap items-center gap-3">
          <p ref={question} tabIndex={-1} className="m-0 basis-full text-sm font-bold text-encre focus:outline-none">
            Retirer le lien « {link.libelle} » ? Il disparaîtra de la fiche de toutes les réunions de ce type.
          </p>
          <button type="button" onClick={launchDeletion} aria-disabled={remove.isPending || undefined} className={`${buttonClass} border-2 border-alerte bg-white text-alerte aria-disabled:opacity-60`}>
            {remove.isPending ? "Retrait…" : "Retirer le lien"}
          </button>
          <button
            type="button"
            onClick={() => {
              setMode("lecture");
              back("supprimer");
            }}
            className={subtleLinkClass}
          >
            Annuler
          </button>
        </div>
      )}
      {refusal.message}
    </li>
  );
}
