import { useEffect, useRef, useState, type FormEvent } from "react";
import {
  useCreateListTemplate,
  useEditListTemplate,
  useListTemplateSettings,
  useDeleteListTemplate,
  type ListTemplateFields,
  type ListTemplate,
} from "../../api/hubSettingsScreens";
import { buttonClass, SettingsFrame, cardClass, field as fieldClass, label as labelClass, subtleLink as subtleLinkClass, reason, useHubAdmin, useFocusAfter, useRefusal } from "./SettingsLayout";

// Les Modèles de liste, d'après les écrans v1 `/hub_settings/todolist_templates`
// (la liste, l'ajout) et `/hub_settings/todolist_templates/:id` (modifier,
// supprimer). Une liste type qu'on dépose dans n'importe quel projet : ses
// tâches s'écrivent d'une traite, une par ligne, avec « | J+7 » en option pour
// une échéance relative à la date de dépose. Admins du hub.
//
// La description reste un texte simple, comme en v1 : elle est stockée et
// affichée telle quelle, sans mise en forme.

const tasks = (n: number) => (n === 0 ? "Aucune tâche" : n === 1 ? "1 tâche" : `${n} tâches`);
const EMPTY: ListTemplateFields = { name: "", description: "", items: "" };

export function ListTemplates() {
  const admin = useHubAdmin();
  const query = useListTemplateSettings(admin === true);
  const [announcement, setAnnouncement] = useState("");

  return (
    <SettingsFrame titre="Modèles de liste" screen="modeles_listes" admin={admin} query={query}>
      {(d) => (
        <>
          <p role="status" className="m-0 font-bold text-encre empty:sr-only">
            {announcement}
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
              <p className={`${cardClass} m-0 px-4 py-3 text-sm text-texte-discret`}>Aucun modèle pour l'instant.</p>
            ) : (
              <ul className="m-0 flex list-none flex-col gap-4 p-0">
                {d.modeles.map((m, i) => (
                  <ListCard key={m.id} modele={m} neighbour={d.modeles[i + 1] ?? d.modeles[i - 1]} announce={setAnnouncement} />
                ))}
              </ul>
            )}
          </section>
          <NewList announce={setAnnouncement} />
        </>
      )}
    </SettingsFrame>
  );
}

function ListForm({
  prefix,
  departure: departure,
  libelle: label,
  inProgress,
  send_out: send,
  cancel,
  refus: refusal,
}: {
  prefix: string;
  departure: ListTemplateFields;
  libelle: string;
  inProgress: boolean;
  send_out: (v: ListTemplateFields) => void;
  cancel?: () => void;
  refus: ReturnType<typeof useRefusal>;
}) {
  const [v, setV] = useState(departure);
  const nameId = `${prefix}-nom`;
  const submit = (e: FormEvent) => {
    e.preventDefault();
    if (inProgress) return;
    if (!v.name.trim()) {
      refusal.set("Nom du modèle : à remplir.", nameId);
      return;
    }
    refusal.set(null);
    send({ name: v.name.trim(), description: v.description.trim(), items: v.items });
  };
  return (
    <form onSubmit={submit} noValidate className="flex flex-col gap-3">
      <div className="flex flex-col gap-1">
        <label htmlFor={nameId} className={labelClass}>
          Nom du modèle
        </label>
        <input
          id={nameId}
          value={v.name}
          aria-required="true"
          placeholder="ex. « Plantation d'une forêt comestible »"
          onChange={(e) => {
            setV({ ...v, name: e.target.value });
            if (refusal.faulty(nameId)) refusal.set(null);
          }}
          {...refusal.mark(nameId)}
          className={fieldClass}
        />
      </div>
      <div className="flex flex-col gap-1">
        <label htmlFor={`${prefix}-description`} className={labelClass}>
          Description
        </label>
        <textarea
          id={`${prefix}-description`}
          value={v.description}
          rows={2}
          placeholder="À quoi sert ce modèle"
          onChange={(e) => setV({ ...v, description: e.target.value })}
          className={`${fieldClass} py-2`}
        />
      </div>
      <div className="flex flex-col gap-1">
        <label htmlFor={`${prefix}-taches`} className={labelClass}>
          Les tâches
        </label>
        <textarea
          id={`${prefix}-taches`}
          value={v.items}
          rows={8}
          onChange={(e) => setV({ ...v, items: e.target.value })}
          aria-describedby={`${prefix}-taches-aide`}
          className={`${fieldClass} py-2 font-mono text-[14px]`}
        />
        <span id={`${prefix}-taches-aide`} className="text-sm text-texte-discret">
          Une tâche par ligne. L'ordre ici sera l'ordre dans la liste créée. Ajoute « | J+7 » (ou « J-7 », « J ») en fin de ligne pour une échéance
          relative à la date de dépose. Sans rien, la tâche n'a pas d'échéance.
        </span>
      </div>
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

function NewList({ announce }: { announce: (t: string) => void }) {
  const create = useCreateListTemplate();
  const refusal = useRefusal("liste-nouvelle-erreur");
  const [tour, setTour] = useState(0);
  const send = (v: ListTemplateFields) => {
    announce("");
    create.mutateAsync(v).then(
      (r) => {
        setTour((n) => n + 1);
        announce(`Modèle « ${v.name} » créé.`);
        requestAnimationFrame(() => document.getElementById(`liste-${r.todolist_template.id}-titre`)?.focus());
      },
      (x) => refusal.set(`Pas créé : ${reason(x, "réessaie.")}`),
    );
  };
  return (
    <section aria-labelledby="liste-nouvelle" className={`${cardClass} flex flex-col gap-2 p-4 sm:p-5`}>
      <h2 id="liste-nouvelle" className="m-0 text-lg font-bold text-encre">
        Nouveau modèle de liste
      </h2>
      <ListForm key={tour} prefix="liste-nouvelle" departure={EMPTY} libelle="Créer le modèle" inProgress={create.isPending} send_out={send} refus={refusal} />
    </section>
  );
}

function ListCard({ modele: template, neighbour, announce }: { modele: ListTemplate; neighbour?: ListTemplate; announce: (t: string) => void }) {
  const edit = useEditListTemplate();
  const remove = useDeleteListTemplate();
  const [mode, setMode] = useState<"lecture" | "modifier" | "supprimer">("lecture");
  const question = useRef<HTMLParagraphElement>(null);
  const idT = `liste-${template.id}-titre`;
  const refusal = useRefusal(`liste-${template.id}-erreur`);
  useEffect(() => {
    if (mode === "modifier") document.getElementById(`liste-${template.id}-nom`)?.focus();
    if (mode === "supprimer") question.current?.focus();
  }, [mode, template.id]);
  const renderFocus = useFocusAfter();
  const back = (what: string) => renderFocus(`liste-${template.id}-${what}`);

  const save = (v: ListTemplateFields) => {
    announce("");
    edit.mutate(
      { id: template.id, ...v },
      {
        onSuccess: () => {
          setMode("lecture");
          announce(`Modèle « ${v.name} » enregistré.`);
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
    remove.mutateAsync(template.id).then(
      () => {
        announce(`Modèle « ${template.nom} » supprimé. Les listes déjà créées ne changent pas.`);
        requestAnimationFrame(() => ((neighbour && document.getElementById(`liste-${neighbour.id}-titre`)) ?? document.getElementById("listes-liste"))?.focus());
      },
      (x) => {
        setMode("lecture");
        refusal.set(`Pas supprimé : ${reason(x, "réessaie.")}`);
      },
    );
  };

  return (
    <li className={`${cardClass} flex flex-col gap-3 p-4 sm:p-5`} aria-labelledby={idT}>
      <div className="flex flex-wrap items-start justify-between gap-2">
        <div className="flex min-w-0 flex-1 basis-56 flex-col gap-1">
          <h3 id={idT} tabIndex={-1} className="m-0 break-words text-lg font-bold text-encre focus:outline-none">
            {template.nom}
          </h3>
          <span className="text-sm text-texte-discret">{tasks(template.taches)}</span>
          {template.description && <p className="m-0 whitespace-pre-line break-words text-sm text-encre-douce">{template.description}</p>}
        </div>
        <div className="flex flex-wrap items-center gap-1">
          {mode !== "modifier" && (
            <button id={`liste-${template.id}-modifier`} type="button" onClick={() => setMode("modifier")} aria-label={`Modifier ${template.nom}`} className={`${buttonClass} px-3 text-prune hover:bg-survol-liste`}>
              Modifier
            </button>
          )}
          {mode !== "supprimer" && (
            <button id={`liste-${template.id}-supprimer`} type="button" onClick={() => setMode("supprimer")} aria-label={`Supprimer ${template.nom}`} className={`${buttonClass} px-3 text-alerte hover:bg-tuile-rose`}>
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
          <button type="button" onClick={launchDeletion} aria-disabled={remove.isPending || undefined} className={`${buttonClass} border-2 border-alerte bg-white text-alerte aria-disabled:opacity-60`}>
            {remove.isPending ? "Suppression…" : "Supprimer le modèle"}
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
      {mode === "modifier" ? (
        <div className="rounded-xl bg-fond-vide p-3">
          <ListForm
            prefix={`liste-${template.id}`}
            departure={{ name: template.nom, description: template.description, items: template.lignes }}
            libelle="Enregistrer"
            inProgress={edit.isPending}
            send_out={save}
            cancel={() => {
              refusal.set(null);
              setMode("lecture");
              back("modifier");
            }}
            refus={refusal}
          />
        </div>
      ) : (
        <>
          {template.lignes && (
            <ol aria-label={`Tâches de ${template.nom}`} className="m-0 flex list-decimal flex-col gap-1 pl-6 text-sm text-encre">
              {template.lignes.split("\n").map((l, i) => (
                <li key={i} className="break-words">
                  {l}
                </li>
              ))}
            </ol>
          )}
          {refusal.message}
        </>
      )}
    </li>
  );
}
