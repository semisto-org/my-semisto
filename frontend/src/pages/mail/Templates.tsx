import { useId, useRef, useState, type FormEvent } from "react";
import { useDeleteMailTemplate, useMailTemplates, useSaveMailTemplate, type MailTemplate } from "../../api/mail";
import { Button, FOCUS } from "../../ui/Button";
import { TextField } from "../../ui/Champs";
import { Icon } from "../../ui/Icon";
import { ModaleConfirmation } from "../../ui/ModaleConfirmation";
import { Skeleton, useToast } from "../../ui/Retours";
import { BodyEditor, FormatBar, NOWHERE, type BodyHandle } from "./BodyEditor";
import { FIRST_NAME } from "./firstName";
import { flat } from "./Gestures";
import { plain } from "./markup";
import { Popover, Sheet } from "./Popover";

// « Réponses types »: the texts a mailbox reuses, picked from the editor and
// written there too.

export type TemplateForm = Partial<MailTemplate> & { body: string };

type Props = {
  mailboxId: number;
  side: "top" | "bottom";
  className: string;
  onPick: (template: MailTemplate) => void;
  onWrite: (template?: MailTemplate) => void;
  /** Something is written that could be kept. */
  written: boolean;
};

export function TemplatesButton({ side, className, ...props }: Props) {
  return (
    <Popover label="Réponses types" side={side} align="right" width="w-80" sheet="phone" className={className} trigger={<Icon name="copier" size={16} />}>
      {(close) => <TemplateList {...props} close={close} />}
    </Popover>
  );
}

/** Past the greeting, which they all share. */
const excerpt = (body: string) => plain(body).replace(/^[^\n]{0,40},\s*\n+(?=\S)/, "").replace(/\s+/g, " ");

function TemplateList({ mailboxId, onPick, onWrite, written, close }: Omit<Props, "side" | "className"> & { close: () => void }) {
  const { data: templates, isError } = useMailTemplates(mailboxId);
  const [query, setQuery] = useState("");
  const words = flat(query.trim());
  const shown = (templates ?? []).filter((t) => flat(`${t.name} ${plain(t.body)}`).includes(words));
  const pick = (template: MailTemplate) => {
    close();
    onPick(template);
  };
  const write = (template?: MailTemplate) => {
    close();
    onWrite(template);
  };
  return (
    <>
      {!templates ? (
        <div className="p-2.5">{isError ? <p className="m-0 text-courant text-encre">Les réponses types n'ont pas pu être chargées.</p> : <Skeleton lignes={3} label="Chargement des réponses types" />}</div>
      ) : templates.length === 0 ? (
        <p className="m-0 px-2.5 py-2 text-courant text-texte-discret">Garde ici les textes que tu envoies souvent depuis cette boîte.</p>
      ) : (
        <>
          <label className="relative mb-1.5 flex items-center">
            <span className="sr-only">Chercher une réponse type</span>
            <span aria-hidden="true" className="pointer-events-none absolute left-3 text-texte-discret"><Icon name="recherche" size={15} /></span>
            <input
              type="text"
              autoComplete="off"
              value={query}
              placeholder="Chercher une réponse type"
              onChange={(e) => setQuery(e.target.value)}
              onKeyDown={(e) => {
                if (e.key !== "Enter") return;
                e.preventDefault();
                if (shown[0]) pick(shown[0]);
              }}
              className="h-11 w-full rounded-[10px] border border-encre/14 bg-white pl-9 pr-3 text-base text-encre placeholder:text-texte-discret focus:border-prune focus:outline-1 focus:outline-prune md:h-9 md:text-courant"
            />
          </label>
          <ul aria-label="Réponses types" className="m-0 max-h-72 list-none overflow-y-auto overscroll-contain p-0">
            {shown.map((t) => (
              <li key={t.id} className="flex items-center rounded-[10px] hover:bg-survol-liste">
                <button type="button" onClick={() => pick(t)} className="min-w-0 flex-1 rounded-[10px] px-2.5 py-2 text-left focus-visible:outline-2 focus-visible:-outline-offset-2 focus-visible:outline-prune">
                  <span className="block truncate text-courant font-bold text-encre">{t.name}</span>
                  <span className="block truncate text-secondaire text-texte-discret">{excerpt(t.body)}</span>
                </button>
                <button type="button" aria-label={`Modifier ${t.name}`} data-hint="Modifier" onClick={() => write(t)} className="inline-flex h-11 w-11 flex-none items-center justify-center rounded-[10px] text-texte-discret hover:text-encre focus-visible:outline-2 focus-visible:-outline-offset-2 focus-visible:outline-prune md:h-9 md:w-9">
                  <Icon name="crayon" size={15} />
                </button>
              </li>
            ))}
            {shown.length === 0 && <li className="flex min-h-10 items-center px-2.5 text-courant text-texte-discret">Aucune réponse type trouvée</li>}
          </ul>
        </>
      )}
      <div className="mt-1.5 border-t border-encre/8 pt-1.5">
        <button type="button" onClick={() => write()} className="flex min-h-11 w-full items-center gap-2.5 rounded-[10px] px-2.5 text-left text-courant font-bold text-prune hover:bg-survol-liste hover:text-encre focus-visible:outline-2 focus-visible:-outline-offset-2 focus-visible:outline-prune md:min-h-9">
          <Icon name="ajouter" size={16} />
          {written ? "Garder mon texte comme réponse type" : "Nouvelle réponse type"}
        </button>
      </div>
    </>
  );
}

/** Writing one, or correcting it. */
export function TemplateSheet({ mailbox, template, onClose }: { mailbox: { id: number; name: string; personal: boolean }; template: TemplateForm; onClose: () => void }) {
  const [name, setName] = useState(template.name ?? "");
  const [body, setBody] = useState(template.body);
  const [tried, setTried] = useState(false);
  const [asking, setAsking] = useState(false);
  const text = useRef<BodyHandle>(null);
  const [here, setHere] = useState(NOWHERE);
  const askLink = useRef<(() => void) | null>(null);
  const save = useSaveMailTemplate(mailbox.id);
  const remove = useDeleteMailTemplate(mailbox.id);
  const toast = useToast();
  const ids = useId();
  const title = template.id ? "Modifier la réponse type" : "Nouvelle réponse type";
  const changed = name !== (template.name ?? "") || body !== template.body;

  const submit = (e: FormEvent) => {
    e.preventDefault();
    // The composer around it is not what is being sent.
    e.stopPropagation();
    setTried(true);
    if (!name.trim() || !body.trim() || save.isPending) return;
    save.mutate({ id: template.id, name, body }, { onSuccess: () => { toast("Réponse type enregistrée", undefined, "mail"); onClose(); } });
  };
  return (
    // A click beside it loses nothing that was written.
    <Sheet label={title} width="md:w-[520px]" onClose={() => !changed && onClose()}>
      <form noValidate onSubmit={submit} onKeyDown={(e) => { if (e.key === "Enter" && (e.metaKey || e.ctrlKey)) { e.stopPropagation(); submit(e); } }} className="max-h-[calc(100dvh-5rem)] overflow-y-auto px-1 pb-1 pt-1.5 md:px-[18px] md:pb-[18px] md:pt-5">
        <h2 className="m-0 text-h2 font-black leading-tight text-encre">{title}</h2>
        <p className="m-0 mt-1 text-courant text-texte-discret">{mailbox.personal ? "Pour ta boîte personnelle." : `Pour toute l'équipe, dans la boîte ${mailbox.name}.`}</p>
        <TextField label="Nom" className="mt-4" value={name} maxLength={80} autoComplete="off" onChange={(e) => setName(e.target.value)} erreur={tried && !name.trim() ? "Donne-lui un nom." : undefined} />
        <div className="mt-4 flex items-center justify-between gap-3">
          <span id={`${ids}-body`} className="text-libelle font-black text-encre">Texte</span>
          <button type="button" onClick={() => text.current?.type(FIRST_NAME)} className={`min-h-11 rounded text-secondaire font-bold text-prune underline hover:text-encre md:min-h-7 ${FOCUS}`}>Insérer le prénom</button>
        </div>
        <div className={`overflow-hidden rounded-champ border bg-white focus-within:border-prune focus-within:outline-1 focus-within:outline-prune ${tried && !body.trim() ? "border-alerte" : "border-filet-champ"}`}>
          <BodyEditor
            ref={text}
            labelledBy={`${ids}-body`}
            describedBy={`${ids}-help`}
            invalid={tried && !body.trim()}
            value={body}
            onChange={setBody}
            onHere={setHere}
            onLink={() => askLink.current?.()}
            className="max-h-[45dvh] min-h-[13.5rem] w-full overflow-y-auto px-3 py-2 text-base leading-normal text-encre md:text-courant"
          />
          <FormatBar boxed editor={text} here={here} asking={askLink} className="gap-0.5 border-t border-encre/8 py-0.5 md:px-1.5 md:py-1" look="h-11 w-11 rounded-full md:h-[29px] md:w-[29px] md:rounded-icone" />
        </div>
        <p id={`${ids}-help`} className={`m-0 mt-1.5 text-secondaire ${tried && !body.trim() ? "font-bold text-alerte" : "text-texte-discret"}`}>
          {tried && !body.trim() ? "Écris le texte." : `${FIRST_NAME} devient le prénom de la personne. Ta signature s'ajoute toute seule.`}
        </p>
        {save.isError && <p role="alert" className="m-0 mt-3 text-secondaire font-bold text-alerte">La réponse type n'a pas été enregistrée. Réessaie.</p>}
        <div className="mt-6 flex flex-wrap items-center gap-2">
          {template.id && (
            <button type="button" onClick={() => setAsking(true)} className={`inline-flex min-h-11 items-center gap-2 rounded text-secondaire font-bold text-alerte hover:underline md:min-h-9 ${FOCUS}`}>
              <Icon name="corbeille" size={16} />
              Supprimer
            </button>
          )}
          <span className="flex-1" />
          <Button className="max-md:h-11" onClick={onClose}>Annuler</Button>
          <Button type="submit" variant="primary" className="max-md:h-11" aria-disabled={save.isPending || undefined}>{save.isPending ? "Un instant…" : "Enregistrer"}</Button>
        </div>
      </form>
      {asking && template.id && (
        <ModaleConfirmation
          titre="Supprimer cette réponse type ?"
          libelle={remove.isPending ? "Suppression…" : "Supprimer"}
          danger
          envoi={remove.isPending}
          onAnnuler={() => setAsking(false)}
          onConfirmer={() => remove.mutate(template.id as number, {
            onSuccess: () => { toast("Réponse type supprimée", undefined, "mail"); onClose(); },
            onError: () => { setAsking(false); toast("La réponse type n'a pas été supprimée. Réessaie.", undefined, "mail"); },
          })}
        >
          <p className="m-0 text-courant text-encre-douce">{mailbox.personal ? "Elle disparaît de ta boîte." : "Elle disparaît pour toute l'équipe."} Les emails déjà envoyés ne changent pas.</p>
        </ModaleConfirmation>
      )}
    </Sheet>
  );
}
