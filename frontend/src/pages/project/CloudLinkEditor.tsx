import { useEffect, useId, useRef, useState } from "react";
import { Link, useNavigate, useParams, useSearchParams } from "react-router";
import { ApiError } from "../../api/client";
import { useAddCloudLink, useCloudLinkComposer, type CloudLinkComposer, type Service } from "../../api/projectCloudLink";
import { folderLinkOrLens } from "../../api/projectDocument";
import { type EditorHandle } from "../messaging/RichEditor";
import { emptyBody } from "../messaging/rich";
import { useFocusAfter } from "../hub/SettingsLayout";
import {
  help as helpClass,
  button as buttonClass,
  card as cardClass,
  field as fieldClass,
  Loading,
  NotificationChoice,
  Body,
  Header,
  label as labelClass,
  NotFound,
  subtleLink as subtleLinkClass,
  useAlert,
  type ModeNotification,
} from "./editing";

// « Lien cloud » d'un dossier, d'après la v1 (cloud_links/new, ISC-157, #817) :
// l'adresse, le titre (l'adresse par défaut), le service (déduit de l'adresse
// si on ne le choisit pas), les notes, et « En publiant, prévenir… ». Les champs
// sont partagés avec « Modifier ce lien » (CloudLink.tsx), comme en v1.

export const MISSING_ADDRESS = "Donne l'adresse du lien.";
export const INVALID_ADDRESS = "Cette adresse n'est pas une adresse web : elle commence par https://";

// Le refus du serveur : celui de l'adresse va au champ, le reste à l'alerte.
export const linkRefusal = (e: unknown, defaultValue: string): { champ?: string; alerte?: string } => {
  if (!(e instanceof ApiError)) return { alerte: defaultValue };
  switch (e.code) {
    case "url_required":
      return { champ: MISSING_ADDRESS };
    case "url_invalid":
      return { champ: INVALID_ADDRESS };
    case "read_only_project":
      return { alerte: "Tu lis ce projet sans pouvoir y écrire." };
    case "notes_not_editable":
      return { alerte: "Les notes de ce lien portent un élément que cet éditeur ne sait pas garder (une vidéo ou un cadre intégré) : elles restent telles quelles." };
    case "invalid_signed_id":
    case "upload_incomplete":
      return { alerte: "Un fichier joint n'est pas arrivé en entier. Retire-le puis joins-le de nouveau." };
    default:
      return { alerte: defaultValue };
  }
};

export type LinkValues = { url: string; title: string; service: string };

export function LinkFields({
  ids,
  valeurs: values,
  change,
  addressError,
  cle: key,
  busy,
  addressField,
  services,
  notes,
  upload,
}: {
  ids: string;
  valeurs: LinkValues;
  change: (v: Partial<LinkValues>) => void;
  addressError?: string;
  cle: number;
  busy: boolean;
  addressField: React.RefObject<HTMLInputElement | null>;
  services: Service[];
  notes: { editor: React.RefObject<EditorHandle | null>; initial: string } | null;
  // Les fichiers joints aux notes (à la modification) : voir EditeurRiche.
  upload?: (file: File) => Promise<string>;
}) {
  return (
    <>
      <div className="flex flex-col gap-1">
        <label htmlFor={`${ids}-url`} className={labelClass}>
          Adresse du lien
        </label>
        <input
          ref={addressField}
          id={`${ids}-url`}
          type="url"
          inputMode="url"
          autoComplete="url"
          placeholder="https://…"
          value={values.url}
          onChange={(e) => change({ url: e.target.value })}
          readOnly={busy}
          aria-invalid={addressError ? true : undefined}
          aria-describedby={addressError ? `${ids}-url-erreur` : undefined}
          className={fieldClass}
        />
        {addressError && (
          <p key={key} id={`${ids}-url-erreur`} role="alert" className="m-0 text-sm font-bold text-alerte">
            {addressError}
          </p>
        )}
      </div>
      <div className="flex flex-col gap-1">
        <label htmlFor={`${ids}-titre`} className={labelClass}>
          Titre <span className="font-normal text-texte-discret">(facultatif : l'adresse sinon)</span>
        </label>
        <input id={`${ids}-titre`} type="text" value={values.title} onChange={(e) => change({ title: e.target.value })} readOnly={busy} className={fieldClass} />
      </div>
      <div className="flex flex-col gap-1">
        <label htmlFor={`${ids}-service`} className={labelClass}>
          Service
        </label>
        <select
          id={`${ids}-service`}
          value={values.service}
          onChange={(e) => {
            if (!busy) change({ service: e.target.value });
          }}
          aria-disabled={busy || undefined}
          aria-describedby={`${ids}-service-aide`}
          className={fieldClass}
        >
          <option value="">Déduit de l'adresse</option>
          {services.map((s) => (
            <option key={s.cle} value={s.cle}>
              {s.libelle}
            </option>
          ))}
        </select>
        <p id={`${ids}-service-aide`} className={helpClass}>
          Laissé vide, le service se déduit de l'adresse (Drive, Dropbox, Notion, Figma…).
        </p>
      </div>
      {notes ? (
        <Body ids={ids} editor={notes.editor} initial={notes.initial} libelle="Notes" upload={upload} />
      ) : (
        <p className="m-0 rounded-xl border border-encre/10 bg-fond-vide px-4 py-3 text-sm text-encre-douce">
          Les notes de ce lien portent un élément que cet éditeur ne sait pas garder (une vidéo ou un cadre intégré) : elles restent telles quelles.
        </p>
      )}
    </>
  );
}

// Les notes à envoyer : un éditeur vide part vide.
export const notesOf = (editor: React.RefObject<EditorHandle | null>, initial: string) => {
  const html = editor.current?.html() ?? initial;
  return emptyBody(html) ? "" : html;
};

export function NewCloudLink() {
  const { id } = useParams();
  const projectId = Number(id);
  const valid = Number.isInteger(projectId) && projectId > 0;
  const [params] = useSearchParams();
  const query = useCloudLinkComposer(projectId, params.get("folder"));
  const h1 = useRef<HTMLHeadingElement>(null);
  useEffect(() => h1.current?.focus(), []);
  const c = query.data;
  const back = c ? folderLinkOrLens(projectId, c.vault.id, params) : `/projects/${projectId}/documents`;
  const refusal = query.error instanceof ApiError ? query.error : null;

  return (
    <div className="flex max-w-[860px] flex-col gap-5 pb-10">
      {!valid || (!c && refusal && [403, 404].includes(refusal.status)) ? (
        <NotFound
          h1={h1}
          lien={valid ? `/projects/${projectId}/documents` : "/projects"}
          labelLink={valid ? "Voir les documents du projet" : "Voir les projets"}
          texte={
            refusal?.code === "read_only_project"
              ? "Tu lis ce projet sans pouvoir y écrire : tu ne peux pas y ajouter de lien."
              : "Ce dossier est introuvable, ou tu n'y as pas accès."
          }
        />
      ) : c ? (
        <>
          <Header retour={back} labelBack={c.vault.title} projet={c.project.name} titre="Lien cloud" h1={h1} />
          <Form projetId={projectId} retour={back} composer={c} />
        </>
      ) : (
        <>
          <Header retour={back} labelBack="Documents" titre="Lien cloud" h1={h1} />
          <Loading texte="Chargement du dossier…" erreur={query.isError} retry={() => void query.refetch().finally(() => h1.current?.focus())} />
        </>
      )}
    </div>
  );
}

function Form({ projetId: projectId, retour: back, composer }: { projetId: number; retour: string; composer: CloudLinkComposer }) {
  const ids = useId();
  const navigate = useNavigate();
  const add = useAddCloudLink(projectId);
  const addressField = useRef<HTMLInputElement>(null);
  const editor = useRef<EditorHandle>(null);
  const [values, setValues] = useState<LinkValues>({ url: "", title: "", service: "" });
  const [mode, setMode] = useState<ModeNotification>("subscribers");
  const [chosen, setChosen] = useState<number[]>([]);
  const [error, setError] = useState<string | undefined>();
  const [nError, setNError] = useState(0);
  const [alert, setAlert, nAlert] = useAlert();
  const renderFocus = useFocusAfter();
  const busy = add.isPending;

  const refuseAddress = (t: string) => {
    setError(t);
    setNError((n) => n + 1);
    renderFocus(() => addressField.current);
  };

  const send = (e: React.FormEvent) => {
    e.preventDefault();
    if (busy) return;
    setAlert(null);
    if (!values.url.trim()) return refuseAddress(MISSING_ADDRESS);
    setError(undefined);
    add.mutate(
      {
        vaultId: composer.vault.id,
        url: values.url.trim(),
        title: values.title.trim(),
        service: values.service,
        notes: notesOf(editor, ""),
        notify: mode,
        notifyUserIds: chosen,
      },
      {
        onSuccess: () => navigate(back, { state: { annonce: "Lien cloud ajouté." } }),
        onError: (err) => {
          const r = linkRefusal(err, "Le lien n'a pas pu être ajouté. Ta saisie est gardée.");
          if (r.champ) refuseAddress(r.champ);
          else setAlert(r.alerte ?? null);
        },
      },
    );
  };

  return (
    <form noValidate onSubmit={send} className={`${cardClass} flex flex-col gap-5`}>
      <LinkFields
        ids={ids}
        valeurs={values}
        change={(v) => setValues((x) => ({ ...x, ...v }))}
        addressError={error}
        cle={nError}
        busy={busy}
        addressField={addressField}
        services={composer.services}
        notes={{ editor, initial: "" }}
      />
      <NotificationChoice
        ids={ids}
        subscribers={composer.subscribers}
        personnes={composer.people}
        mode={mode}
        setMode={setMode}
        chosen={chosen}
        setChosen={setChosen}
      />
      <div className="flex flex-col gap-3">
        <div className="flex flex-wrap items-center gap-3">
          <button type="submit" aria-disabled={busy || undefined} className={`${buttonClass} bg-encre text-white aria-disabled:opacity-60`}>
            {busy ? "Ajout…" : "Ajouter le lien"}
          </button>
          <Link to={back} className={subtleLinkClass}>
            Annuler
          </Link>
        </div>
        {alert && (
          <p key={nAlert} role="alert" className="m-0 text-sm font-bold text-alerte">
            {alert}
          </p>
        )}
      </div>
    </form>
  );
}
