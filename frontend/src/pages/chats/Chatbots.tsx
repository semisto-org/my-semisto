import { useId, useRef, useState, type FormEvent } from "react";
import { Link, useParams } from "react-router";
import { useAddChatbot, useChatbots, useEditChatbot, useRegenerateChatbot, useDeleteChatbot, type Chatbot } from "../../api/chatbots";
import { ApiError } from "../../api/client";
import { useAlertText, useAnnouncer } from "../../lib/announce";
import { ConfirmationOnline } from "../../ui/InlineConfirmation";
import { button as buttonClass, card as cardClass, focus } from "../academy/AcademyLayout";
import { useFocusToArrival } from "../project/arrivalAnnouncement";
import { Failure, initialFailure } from "../../ui/Failure";
import { arianeLink as arianeLinkClass, toApp } from "../tools/Polls";

// Les chatbots d'un chat, d'après l'écran v1 `campfires/:id/chatbots` (#49) :
// un chatbot poste dans le chat par une URL de webhook secrète. On en ajoute
// un (nom, service), on copie son URL, on le renomme, on le met en pause, on
// régénère son jeton (l'ancienne URL cesse de fonctionner) ou on le supprime.

const fieldClass = `mt-1 block min-h-11 w-full rounded-lg border border-filet-champ bg-white px-3 py-2 text-sm text-encre ${focus}`;
const secondaryClass = `${buttonClass} border border-encre/20 bg-white text-sm text-encre`;

function sentenceOf(err: unknown, fallback: string) {
  if (err instanceof ApiError) {
    const e = err.details.error as { message?: unknown; messages?: unknown } | undefined;
    if (Array.isArray(e?.messages) && e.messages.length) return (e.messages as string[]).join(" ");
    if (typeof e?.message === "string") return e.message;
    if (err.status === 403) return "Ce chat est en lecture seule : ses chatbots ne se modifient plus.";
    if (err.status === 404) return "Ce chatbot n'existe plus. Recharge la page.";
  }
  return fallback;
}

// Les champs qu'un 422 du serveur nomme (`fields`), parmi ceux de l'écran.
function fieldsOf(err: unknown, known: string[]) {
  if (!(err instanceof ApiError) || err.status !== 422) return [];
  const f = (err.details.error as { fields?: unknown } | undefined)?.fields;
  return Array.isArray(f) ? known.filter((c) => f.includes(c)) : [];
}

export function Chatbots() {
  const { id } = useParams();
  const query = useChatbots(id);
  const title = useRef<HTMLHeadingElement>(null);
  const d = query.data;
  const failure = initialFailure(query);
  const [announcement, announce] = useAnnouncer();
  useFocusToArrival(d ? `chatbots-${id}` : failure ? "erreur" : null, title);

  // 404 : le salon n'existe plus pour moi (autre hub, corbeille, outil Chat coupé).
  // Réessayer n'y changerait rien : la page le dit, sans bouton.
  const inaccessible = query.error instanceof ApiError && query.error.status === 404 && !d;

  const chat = d?.campfire;
  return (
    <div className="flex min-w-0 max-w-[960px] flex-col gap-6" data-testid="chatbots">
      {chat && (
        <nav aria-label="Fil d'Ariane" className="text-sm text-texte-discret">
          <ol className="m-0 flex list-none flex-wrap items-center gap-x-2 p-0">
            <li>
              <Link to={toApp(chat.project.href)} className={arianeLinkClass}>
                {chat.project.name}
              </Link>
            </li>
            <li aria-hidden="true">›</li>
            <li>
              <a href={chat.href} className={arianeLinkClass}>
                {chat.title}
              </a>
            </li>
            <li aria-hidden="true">›</li>
            <li>
              <span aria-current="page">Chatbots</span>
            </li>
          </ol>
        </nav>
      )}
      <header className="flex flex-col gap-1">
        <h1 ref={title} tabIndex={-1} className="m-0 text-[clamp(2rem,6vw,2.9rem)] font-black leading-tight text-encre focus:outline-none">
          Chatbots
        </h1>
        <p className="m-0 max-w-2xl text-encre-douce">
          Un chatbot poste des messages dans ce chat via une URL de webhook. Colle cette URL dans le service émetteur (GitHub, Sentry, un script…).
        </p>
      </header>

      {inaccessible ? (
        <p role="alert" className="m-0 text-encre" data-testid="chatbots-inaccessible">
          Ce chat n'est pas accessible.
        </p>
      ) : failure ? (
        <Failure what="les chatbots" query={query} testId="chatbots-echec" />
      ) : query.isPending ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement…
        </p>
      ) : d ? (
        <>
          <Add announce={announce} />
          {d.chatbots.length > 0 ? (
            <ul className="m-0 flex list-none flex-col gap-3 p-0" aria-label="Chatbots de ce chat">
              {d.chatbots.map((bot) => (
                <Row key={bot.id} bot={bot} announce={announce} title={title} />
              ))}
            </ul>
          ) : (
            <p className="m-0 text-sm text-texte-discret">Aucun chatbot pour l'instant.</p>
          )}
        </>
      ) : null}
      <p role="status" className="sr-only" data-testid="chatbots-annonce">
        {announcement}
      </p>
    </div>
  );
}

function Add({ announce }: { announce: (t: string) => void }) {
  const { id } = useParams();
  const uid = useId();
  const name = useRef<HTMLInputElement>(null);
  const service = useRef<HTMLInputElement>(null);
  const addButton = useRef<HTMLButtonElement>(null);
  const [v, setV] = useState({ name: "", service: "" });
  const [invalid, setInvalid] = useState<string[]>([]);
  const [error, setError, nError] = useAlertText();
  const add = useAddChatbot(id);

  const send = async (ev: FormEvent) => {
    ev.preventDefault();
    if (add.isPending) return;
    const missing = [!v.name.trim() && "name", !v.service.trim() && "service"].filter(Boolean) as string[];
    if (missing.length) {
      setInvalid(missing);
      setError(
        [missing.includes("name") && "Donne un nom au chatbot.", missing.includes("service") && "Indique le service émetteur."].filter(Boolean).join(" "),
      );
      (missing.includes("name") ? name : service).current?.focus();
      return;
    }
    setInvalid([]);
    setError(null);
    try {
      await add.mutateAsync({ name: v.name.trim(), service: v.service.trim() });
      setV({ name: "", service: "" });
      announce("Chatbot créé.");
      name.current?.focus();
    } catch (err) {
      setError(sentenceOf(err, "Le chatbot n'est pas créé : réessaie dans un instant."));
      const faulty = fieldsOf(err, ["name", "service"]);
      setInvalid(faulty);
      if (faulty.length) (faulty.includes("name") ? name : service).current?.focus();
      else addButton.current?.focus();
    }
  };

  const described = (n: string) => (invalid.includes(n) && error ? `${uid}-erreur` : undefined);
  return (
    <section className={`${cardClass} p-5`} aria-labelledby={`${uid}-titre`} data-testid="chatbot-ajouter">
      <h2 id={`${uid}-titre`} className="m-0 text-lg font-black text-encre">
        Ajouter un chatbot
      </h2>
      <form onSubmit={send} noValidate className="mt-3 flex flex-col gap-4">
        <div className="grid gap-4 sm:grid-cols-2">
          <div>
            <label htmlFor={`${uid}-nom`} className="text-sm font-medium text-encre-douce">
              Nom
            </label>
            <input
              ref={name}
              id={`${uid}-nom`}
              value={v.name}
              onChange={(e) => setV({ ...v, name: e.target.value })}
              placeholder="ex. GitHub"
              required
              aria-invalid={invalid.includes("name") || undefined}
              aria-describedby={described("name")}
              className={fieldClass}
            />
          </div>
          <div>
            <label htmlFor={`${uid}-service`} className="text-sm font-medium text-encre-douce">
              Service
            </label>
            <input
              ref={service}
              id={`${uid}-service`}
              value={v.service}
              onChange={(e) => setV({ ...v, service: e.target.value })}
              placeholder="ex. github, sentry, script…"
              required
              aria-invalid={invalid.includes("service") || undefined}
              aria-describedby={[`${uid}-aide`, described("service")].filter(Boolean).join(" ")}
              className={fieldClass}
            />
            <p id={`${uid}-aide`} className="m-0 mt-1 text-xs text-texte-discret">
              Le système émetteur, à titre indicatif.
            </p>
          </div>
        </div>
        {error && (
          <p key={nError} id={`${uid}-erreur`} role="alert" className="m-0 text-sm font-semibold text-alerte">
            {error}
          </p>
        )}
        <div>
          <button ref={addButton} type="submit" aria-disabled={add.isPending || undefined} className={`${buttonClass} bg-encre text-white`}>
            Ajouter un chatbot
          </button>
        </div>
      </form>
    </section>
  );
}

function Row({ bot, announce, title: title }: { bot: Chatbot; announce: (t: string) => void; title: React.RefObject<HTMLHeadingElement | null> }) {
  const { id } = useParams();
  const uid = useId();
  const [name, setName] = useState(bot.name);
  const [open, setOpen] = useState<"regenerer" | "supprimer" | null>(null);
  const [error, setError, nError] = useAlertText();
  // Une copie répétée se redit : la région reste montée et l'annonceur la vide puis la remplit.
  const [copied, announceCopy] = useAnnouncer();
  const [invalidName, setInvalidName] = useState(false);
  const buttons = { regenerate: useRef<HTMLButtonElement>(null), delete_item: useRef<HTMLButtonElement>(null), enable: useRef<HTMLButtonElement>(null) };
  const nameField = useRef<HTMLInputElement>(null);
  const edit = useEditChatbot(id);
  const regenerate = useRegenerateChatbot(id);
  const remove = useDeleteChatbot(id);

  const action = async (perform: () => Promise<unknown>, successful: string, back: React.RefObject<HTMLElement | null>) => {
    setError(null);
    try {
      await perform();
      announce(successful);
      return true;
    } catch (err) {
      setError(sentenceOf(err, "Ça n'a pas abouti : réessaie dans un instant."));
      back.current?.focus();
      return false;
    }
  };

  const rename = async (ev: FormEvent) => {
    ev.preventDefault();
    if (edit.isPending || name.trim() === bot.name) return;
    if (!name.trim()) {
      setInvalidName(true);
      setError("Donne un nom au chatbot.");
      nameField.current?.focus();
      return;
    }
    setInvalidName(false);
    setError(null);
    try {
      await edit.mutateAsync({ bot: bot.id, name: name.trim() });
      announce("Chatbot renommé.");
    } catch (err) {
      setInvalidName(fieldsOf(err, ["name"]).length > 0);
      setError(sentenceOf(err, "Ça n'a pas abouti : réessaie dans un instant."));
    }
    // « Renommer » disparaît avec le succès : le focus reste au champ du nom.
    nameField.current?.focus();
  };

  const copy = async () => {
    try {
      await navigator.clipboard.writeText(bot.webhook_url ?? "");
      announceCopy("URL copiée.");
    } catch {
      announceCopy("La copie n'a pas abouti : sélectionne l'URL pour la copier.");
    }
  };

  return (
    <li className={`${cardClass} flex flex-col gap-3 p-4`} data-testid="chatbot-ligne" aria-labelledby={`${uid}-nom-lu`}>
      <span id={`${uid}-nom-lu`} className="sr-only">
        {bot.name}
      </span>
      <div className="flex flex-wrap items-end justify-between gap-3">
        <form onSubmit={rename} className="flex min-w-0 flex-1 flex-wrap items-end gap-2">
          <div className="min-w-0 flex-1">
            <label htmlFor={`${uid}-nom`} className="text-xs font-semibold text-texte-discret">
              Nom
            </label>
            <input
              ref={nameField}
              id={`${uid}-nom`}
              value={name}
              onChange={(e) => setName(e.target.value)}
              aria-invalid={invalidName || undefined}
              aria-describedby={invalidName && error ? `${uid}-erreur` : undefined}
              className={`${fieldClass} max-w-xs font-semibold`}
            />
          </div>
          {name.trim() !== bot.name && (
            <button type="submit" aria-disabled={edit.isPending || undefined} className={secondaryClass}>
              Renommer
            </button>
          )}
        </form>
        <div className="flex flex-none items-center gap-2">
          <span
            className={`rounded-full px-2 py-0.5 text-xs font-semibold ${bot.active ? "bg-tuile-pousse text-ton-succes" : "bg-encre/7 text-encre-douce"}`}
            data-testid="chatbot-etat"
          >
            {bot.active ? "Actif" : "Inactif"}
          </span>
          <span className="text-xs text-texte-discret">{bot.service}</span>
        </div>
      </div>

      {bot.webhook_url && (
        <div>
          <label htmlFor={`${uid}-url`} className="text-xs font-semibold uppercase tracking-[0.12em] text-texte-discret">
            URL du webhook
          </label>
          <div className="mt-1 flex flex-wrap items-center gap-2">
            <input
              id={`${uid}-url`}
              readOnly
              value={bot.webhook_url}
              onFocus={(e) => e.currentTarget.select()}
              className={`${fieldClass.replace("bg-white px-3 py-2 text-sm text-encre", "bg-fond-vide px-3 py-2 text-sm text-encre-douce")} mt-0 min-w-0 flex-1`}
              data-testid="chatbot-webhook"
            />
            <button type="button" onClick={() => void copy()} className={secondaryClass} aria-label={`Copier l'URL du webhook de ${bot.name}`}>
              Copier
            </button>
          </div>
          <p role="status" className="m-0 mt-1 text-xs text-encre-douce empty:hidden" data-testid="chatbot-copie">
            {copied}
          </p>
        </div>
      )}

      {error && (
        <p key={nError} id={`${uid}-erreur`} role="alert" className="m-0 text-sm font-semibold text-alerte">
          {error}
        </p>
      )}

      <div className="flex flex-wrap items-center gap-2 border-t border-encre/7 pt-3">
        <button
          ref={buttons.enable}
          type="button"
          aria-disabled={edit.isPending || undefined}
          onClick={() => {
            if (edit.isPending) return;
            void action(() => edit.mutateAsync({ bot: bot.id, active: !bot.active }), "Chatbot mis à jour.", buttons.enable);
          }}
          className={secondaryClass}
        >
          {bot.active ? "Désactiver" : "Activer"}
        </button>
        <button
          ref={buttons.regenerate}
          type="button"
          aria-expanded={open === "regenerer"}
          onClick={() => setOpen(open === "regenerer" ? null : "regenerer")}
          className={secondaryClass}
        >
          Régénérer le token
        </button>
        <button
          ref={buttons.delete_item}
          type="button"
          aria-expanded={open === "supprimer"}
          onClick={() => setOpen(open === "supprimer" ? null : "supprimer")}
          className={`${buttonClass} text-sm text-alerte hover:bg-tuile-rose hover:text-ton-erreur`}
        >
          Supprimer
        </button>
      </div>
      {open === "regenerer" && (
        <ConfirmationOnline
          text="Régénérer le token ? L'ancienne URL de webhook cessera immédiatement de fonctionner."
          label="Régénérer le token"
          sending={regenerate.isPending}
          namedByQuestion
          onConfirm={() =>
            void action(() => regenerate.mutateAsync(bot.id), "Nouveau token généré : l'ancienne URL de webhook ne fonctionne plus.", buttons.regenerate).then(
              () => {
                setOpen(null);
                buttons.regenerate.current?.focus();
              },
            )
          }
          onCancel={() => {
            setOpen(null);
            buttons.regenerate.current?.focus();
          }}
          testId="chatbot-confirmer-regenerer"
        />
      )}
      {open === "supprimer" && (
        <ConfirmationOnline
          text="Supprimer ce chatbot ? Son URL de webhook cessera de fonctionner."
          label="Supprimer"
          danger
          sending={remove.isPending}
          namedByQuestion
          onConfirm={() =>
            void action(() => remove.mutateAsync(bot.id), "Chatbot supprimé.", buttons.delete_item).then((ok) => {
              setOpen(null);
              // La ligne s'en va avec le chatbot : le focus va au titre de la page.
              if (ok) title.current?.focus();
              else buttons.delete_item.current?.focus();
            })
          }
          onCancel={() => {
            setOpen(null);
            buttons.delete_item.current?.focus();
          }}
          testId="chatbot-confirmer-supprimer"
        />
      )}
    </li>
  );
}
