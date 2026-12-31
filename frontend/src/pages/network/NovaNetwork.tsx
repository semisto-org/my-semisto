import { useEffect, useRef, useState, type FormEvent } from "react";
import { Link } from "react-router";
import { ApiError } from "../../api/client";
import {
  useAddNetworkUpload,
  useSaveKnowNetwork,
  useNovaNetwork,
  useRemoveNetworkUpload,
  useRemoveKnowNetwork,
  type NetworkUpload,
  type NovaNetwork as Data,
  type KnowNetwork,
} from "../../api/networkNova";
import { Failure, initialFailure } from "../../ui/Failure";
import { buttonClass, createButtonClass, cardClass, field as fieldClass, label as labelClass, focus, useFocusAfter, useRefusal } from "../hub/SettingsLayout";
import { Confirm } from "../hub/NovaSettings";
import { Announcement, errorReason, useAnnouncement } from "../hub/SimpleSettings";
import { sendFile } from "../../api/directUpload";
import { DocumentEditor, type EditorHandle } from "../messaging/RichEditor";
import { sanitize } from "../messaging/rich";
import { useFocusToArrival } from "../project/arrivalAnnouncement";

// Les savoirs GLOBAUX de Nova (v1 /network/nova_skills), réservés aux
// superadmins : ce qu'on écrit ici part avec Nova dans chaque conversation,
// dans TOUS les hubs ; un hub peut le nuancer chez lui, jamais le réécrire
// d'ici. Et les dépôts GitHub du réseau, dont le jeton s'écrit et ne se relit
// pas. Un seul formulaire à la fois, dans la page.

type Announce = (text: string, refusal?: boolean) => void;
type Editing = { know: KnowNetwork | null; return_to: HTMLElement | null } | null;

const day = (iso: string) => new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "long", year: "numeric" }).format(new Date(`${iso}T12:00:00`));

export function NovaNetwork() {
  const query = useNovaNetwork();
  const d = query.data;
  const failure = initialFailure(query);
  const refuse = query.error instanceof ApiError && query.error.status === 403 && !d;
  const title = useRef<HTMLHeadingElement>(null);
  useFocusToArrival(d ? "nova-reseau" : failure || refuse ? "erreur" : null, title);
  const [message, announce, alert] = useAnnouncement();
  const [editing, setEditing] = useState<Editing>(null);
  const focusAfter = useFocusAfter();
  const close = (target?: () => HTMLElement | null) => {
    const back = editing?.return_to;
    setEditing(null);
    focusAfter(target ?? (() => (back?.isConnected ? back : document.querySelector<HTMLElement>('[data-testid="network-nova-skill-new"]'))));
  };

  return (
    <div className="flex min-w-0 max-w-4xl flex-col gap-6" data-testid="network-nova-skills">
      <header className="flex flex-col gap-2">
        <nav aria-label="Fil d'Ariane" className="text-sm text-texte-discret">
          <ol className="m-0 flex list-none flex-wrap items-center gap-x-2 p-0">
            <li className="flex items-center gap-x-2">
              <Link to="/network/hubs" className={`inline-flex min-h-11 items-center font-bold text-prune underline ${focus}`}>
                Réseau des hubs
              </Link>
              <span aria-hidden="true">›</span>
            </li>
            <li>
              <span aria-current="page">Savoirs de Nova</span>
            </li>
          </ol>
        </nav>
        <h1 ref={title} tabIndex={-1} className="m-0 text-[clamp(2rem,6vw,2.9rem)] font-black leading-tight text-encre focus:outline-none">
          Savoirs de Nova
        </h1>
        <p className="m-0 max-w-2xl text-encre-douce">
          Ce que Nova sait dans TOUS les hubs du réseau. Un savoir écrit ici part avec elle dans chaque conversation, partout : un hub peut le nuancer chez lui,
          jamais le réécrire d'ici.
        </p>
      </header>

      {refuse ? (
        <p role="alert" className="m-0 text-encre" data-testid="network-nova-refus">
          Cette page est réservée aux superadmins.
        </p>
      ) : failure ? (
        <Failure what="les savoirs du réseau" query={query} testId="network-nova-echec" />
      ) : query.isPending ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement…
        </p>
      ) : d ? (
        <>
          <Announcement message={message} alertRef={alert} />
          {editing ? (
            <KnowForm d={d} edition={editing} announce={announce} close={close} />
          ) : (
            <button
              type="button"
              onClick={(e) => setEditing({ know: null, return_to: e.currentTarget })}
              className={`${createButtonClass} self-start`}
              data-testid="network-nova-skill-new"
            >
              Ajouter un savoir global
            </button>
          )}
          <Knowledge d={d} open_action={(know, back) => setEditing({ know, return_to: back })} />
          <Uploads d={d} announce={announce} />
        </>
      ) : null}
    </div>
  );
}

function Knowledge({ d, open_action: open }: { d: Data; open_action: (s: KnowNetwork, back: HTMLElement) => void }) {
  return (
    <section aria-labelledby="network-nova-savoirs" className="flex flex-col gap-2">
      <h2 id="network-nova-savoirs" className="m-0 text-lg font-bold text-encre">
        Savoirs du réseau
      </h2>
      {d.skills.length === 0 ? (
        <p className="m-0 rounded-vide bg-fond-vide px-5 py-6 text-center text-secondaire text-texte-discret" data-testid="network-nova-skills-empty">
          Aucun savoir global : chaque hub n'a que les siens.
        </p>
      ) : (
        <ul className="m-0 flex list-none flex-col gap-2 p-0" data-testid="network-nova-skills-list">
          {d.skills.map((s) => (
            <li key={s.id} className={`${cardClass} flex flex-wrap items-center justify-between gap-3 px-4 py-3`} data-testid="network-nova-skill">
              <div className="min-w-0 flex-1">
                <p className="m-0 break-words font-bold text-encre">
                  {s.title}{" "}
                  <span className={`text-sm font-normal ${s.enabled ? "text-texte-discret" : "text-ton-erreur"}`} data-testid="network-nova-skill-state">
                    {s.enabled ? "Actif" : "Désactivé"}
                  </span>
                </p>
                {s.usage && <p className="m-0 break-words text-sm text-encre-douce">{s.usage}</p>}
                <p className="m-0 text-sm text-texte-discret">Modifié le {day(s.updated_on)}</p>
              </div>
              <button
                type="button"
                onClick={(e) => open(s, e.currentTarget)}
                className={`${buttonClass} border border-encre/20 text-encre`}
                aria-label={`Modifier « ${s.title} »`}
                data-testid="network-nova-skill-edit"
              >
                Modifier
              </button>
            </li>
          ))}
        </ul>
      )}
    </section>
  );
}

function KnowForm({
  d,
  edition: editing,
  announce,
  close: close,
}: {
  d: Data;
  edition: NonNullable<Editing>;
  announce: Announce;
  close: (target?: () => HTMLElement | null) => void;
}) {
  const s = editing.know;
  const [title, setTitle] = useState(s?.title ?? "");
  const [usage, setUsage] = useState(s?.usage ?? "");
  const [active, setActive] = useState(s ? s.enabled : true);
  // Un corps que l'éditeur ne sait pas garder (une vidéo, un cadre) reste tel quel : il ne se réécrit pas.
  const bodyInReading = Boolean(s) && s?.body_source_html == null;
  const body = useRef(s?.body_source_html ?? "");
  const editor = useRef<EditorHandle>(null);
  const [confirm, setConfirm] = useState(false);
  const save = useSaveKnowNetwork();
  const remove = useRemoveKnowNetwork();
  const refusal = useRefusal("network-nova-form-error");
  const focusAfter = useFocusAfter();
  const header = useRef<HTMLHeadingElement>(null);
  useEffect(() => header.current?.focus(), []);

  const submit = (e: FormEvent) => {
    e.preventDefault();
    if (save.isPending) return;
    if (!title.trim()) return refusal.set("Donne un titre.", "network-nova-title");
    if (editor.current?.inProgress()) return refusal.set("Un fichier est encore en cours d'envoi : attends qu'il soit joint avant d'enregistrer.");
    refusal.set(null);
    save.mutate(
      { id: s?.id ?? null, fields: { title: title.trim(), usage: usage.trim(), enabled: active, ...(bodyInReading ? {} : { body: body.current }) } },
      {
        onSuccess: () => {
          announce(s ? `« ${title.trim()} » enregistré.` : `Savoir « ${title.trim()} » ajouté pour tout le réseau.`);
          close();
        },
        onError: (x) => refusal.set(errorReason(x, "Rien n'a été enregistré. Réessaie.")),
      },
    );
  };

  return (
    <form
      onSubmit={submit}
      className={`${cardClass} flex flex-col gap-4 p-5`}
      aria-labelledby="network-nova-form-heading"
      noValidate
      data-testid="network-nova-form"
    >
      <h2 id="network-nova-form-heading" ref={header} tabIndex={-1} className="m-0 break-words text-lg font-bold text-encre focus:outline-none">
        {s ? `Modifier « ${s.title} »` : "Nouveau savoir du réseau"}
      </h2>
      <p className="m-0 text-sm text-encre-douce">Ce savoir vaudra pour tous les hubs.</p>
      <div className="flex flex-col gap-1">
        <label htmlFor="network-nova-title" className={labelClass}>
          Titre
        </label>
        <input
          id="network-nova-title"
          value={title}
          onChange={(e) => setTitle(e.target.value)}
          {...refusal.mark("network-nova-title")}
          className={fieldClass}
          data-testid="network-nova-skill-title"
        />
        {refusal.faulty("network-nova-title") && refusal.message}
      </div>
      <div className="flex flex-col gap-1">
        <label htmlFor="network-nova-usage" className={labelClass}>
          Quand l'utiliser (facultatif)
        </label>
        <input id="network-nova-usage" value={usage} onChange={(e) => setUsage(e.target.value)} className={fieldClass} data-testid="network-nova-skill-usage" />
      </div>
      <div className="flex flex-col gap-1">
        <span id="network-nova-body-label" className={labelClass}>
          Le savoir
        </span>
        <p id="network-nova-body-help" className="m-0 text-sm text-texte-discret">
          {d.max_body.toLocaleString("fr-BE")} caractères au plus ; au-delà, découpe en plusieurs savoirs.
        </p>
        {bodyInReading && s ? (
          <>
            <div className="break-words rounded-xl border border-encre/20 bg-fond-vide p-3 text-encre" data-testid="network-nova-body-readonly" dangerouslySetInnerHTML={{ __html: sanitize(s.body_html) }} />
            <p className="m-0 text-sm text-texte-discret">Ce texte porte un élément que l'éditeur ne sait pas garder (une vidéo ou un cadre intégré) : il reste tel quel.</p>
          </>
        ) : (
          <div className="min-w-0" data-testid="network-nova-skill-body">
            <DocumentEditor
              ref={editor}
              id="network-nova-body"
              label="Le savoir"
              labelledBy="network-nova-body-label"
              describedBy="network-nova-body-help"
              initial={s?.body_source_html ?? ""}
              upload={(f) => sendFile(f, { hubId: null })}
              onChange={(html) => {
                body.current = html;
              }}
            />
          </div>
        )}
      </div>
      <label className="inline-flex min-h-11 items-center gap-2 self-start text-encre">
        <input type="checkbox" checked={active} onChange={(e) => setActive(e.target.checked)} className={`h-5 w-5 accent-prune ${focus}`} />
        Actif
      </label>
      {refusal.refusal && !refusal.refusal.field && <div data-testid="network-nova-error">{refusal.message}</div>}
      {confirm && s ? (
        <Confirm
          text={`Retirer « ${s.title} » de tous les hubs ? Nova ne le saura plus nulle part.`}
          yes="Retirer de tous les hubs"
          pending={remove.isPending}
          onYes={() =>
            remove.mutate(s.id, {
              onSuccess: () => {
                announce(`« ${s.title} » retiré de tous les hubs.`);
                close(() => document.querySelector<HTMLElement>('[data-testid="network-nova-skill-new"]'));
              },
              onError: (x) => {
                setConfirm(false);
                refusal.set(errorReason(x, "Rien n'a changé. Réessaie."));
              },
            })
          }
          onNo={() => {
            setConfirm(false);
            focusAfter(() => document.querySelector<HTMLElement>('[data-testid="network-nova-skill-remove"]'));
          }}
          testId="network-nova-skill-confirm"
        />
      ) : (
        <div className="flex flex-wrap items-center gap-2">
          <button
            type="submit"
            aria-disabled={save.isPending}
            className={`${buttonClass} bg-encre text-white aria-disabled:opacity-60`}
            data-testid="network-nova-skill-submit"
          >
            {save.isPending ? "Enregistrement…" : s ? "Enregistrer" : "Ajouter"}
          </button>
          <button type="button" onClick={() => close()} className={`${buttonClass} border border-encre/20 text-encre`}>
            Annuler
          </button>
          {s && (
            <button type="button" onClick={() => setConfirm(true)} className={`${buttonClass} ml-auto text-alerte`} data-testid="network-nova-skill-remove">
              Retirer
            </button>
          )}
        </div>
      )}
    </form>
  );
}

function Uploads({ d, announce }: { d: Data; announce: Announce }) {
  const [url, setUrl] = useState("");
  const [token, setToken] = useState("");
  const add = useAddNetworkUpload();
  const refusal = useRefusal("network-nova-repo-url-error");
  const focusAfter = useFocusAfter();
  const submit = (e: FormEvent) => {
    e.preventDefault();
    if (add.isPending) return;
    if (!/^https:\/\/github\.com\/[\w.-]+\/[\w.-]+\/?$/.test(url.trim()))
      return refusal.set("Indique l'adresse GitHub du dépôt, sous la forme https://github.com/organisation/depot.", "network-nova-repo-url");
    refusal.set(null);
    add.mutate(
      { repo_url: url.trim(), access_token: token },
      {
        onSuccess: () => {
          announce("Dépôt ajouté pour tout le réseau.");
          setUrl("");
          setToken("");
        },
        onError: (x) => {
          const reason = errorReason(x, "Le dépôt n'a pas été ajouté. Réessaie.");
          // Un refus de validation (422) parle de l'adresse : il se lit sur le champ.
          if (x instanceof ApiError && x.status === 422) refusal.set(reason, "network-nova-repo-url");
          else announce(reason, true);
        },
      },
    );
  };
  return (
    <section aria-labelledby="network-nova-repos" className="flex flex-col gap-3">
      <h2 id="network-nova-repos" tabIndex={-1} className="m-0 text-lg font-bold text-encre focus:outline-none">
        Dépôts GitHub du réseau
      </h2>
      <p className="m-0 text-sm text-texte-discret">
        Des savoirs chargés depuis un dépôt, après ceux écrits ci-dessus. Un dépôt ajouté ici apparaît dans la section « Globaux réseau » de chaque hub.
      </p>
      {d.repos.length === 0 ? (
        <p className="m-0 text-encre-douce" data-testid="network-nova-repos-empty">
          Aucun dépôt global.
        </p>
      ) : (
        <ul className="m-0 flex list-none flex-col gap-2 p-0" aria-label="Dépôts du réseau" data-testid="network-nova-repos-list">
          {d.repos.map((r) => (
            <UploadRow key={r.id} upload={r} announce={announce} focusAfter={focusAfter} />
          ))}
        </ul>
      )}
      <form onSubmit={submit} className={`${cardClass} flex flex-col gap-3 p-4 sm:flex-row sm:items-end`} aria-label="Ajouter un dépôt global" noValidate>
        <div className="flex min-w-0 flex-1 flex-col gap-1">
          <label htmlFor="network-nova-repo-url" className={labelClass}>
            Adresse du dépôt
          </label>
          <input
            id="network-nova-repo-url"
            type="url"
            value={url}
            onChange={(e) => setUrl(e.target.value)}
            placeholder="https://github.com/organisation/nova-skills"
            {...refusal.mark("network-nova-repo-url")}
            className={fieldClass}
            data-testid="network-nova-repo-url"
          />
          {refusal.faulty("network-nova-repo-url") && refusal.message}
        </div>
        <div className="flex min-w-0 flex-col gap-1 sm:w-56">
          <label htmlFor="network-nova-repo-token" className={labelClass}>
            Jeton (dépôt privé)
          </label>
          <input
            id="network-nova-repo-token"
            type="password"
            autoComplete="off"
            value={token}
            onChange={(e) => setToken(e.target.value)}
            className={fieldClass}
            data-testid="network-nova-repo-token"
          />
        </div>
        <button
          type="submit"
          aria-disabled={add.isPending}
          className={`${buttonClass} bg-encre text-white aria-disabled:opacity-60`}
          data-testid="network-nova-repo-add"
        >
          Ajouter
        </button>
      </form>
    </section>
  );
}

function UploadRow({ upload: r, announce, focusAfter }: { upload: NetworkUpload; announce: Announce; focusAfter: ReturnType<typeof useFocusAfter> }) {
  const remove = useRemoveNetworkUpload();
  const [confirm, setConfirm] = useState(false);
  const trigger = useRef<HTMLButtonElement>(null);
  return (
    <li className={`${cardClass} flex flex-col gap-2 px-4 py-3`} data-testid="network-nova-repo">
      <div className="flex flex-wrap items-center justify-between gap-3">
        <p className="m-0 min-w-0 flex-1 break-all text-encre">
          {r.url}
          {!r.enabled && <span className="ml-2 text-sm text-texte-discret">(désactivé)</span>}
          {r.has_token && <span className="ml-2 text-sm text-texte-discret">(avec jeton)</span>}
        </p>
        {!confirm && (
          <button
            ref={trigger}
            type="button"
            onClick={() => setConfirm(true)}
            className={`${buttonClass} border border-encre/20 text-encre`}
            aria-label={`Retirer le dépôt ${r.url}`}
            data-testid="network-nova-repo-remove"
          >
            Retirer
          </button>
        )}
      </div>
      {confirm && (
        <Confirm
          text={`Retirer le dépôt ${r.url} de tous les hubs ? Nova n'y chargera plus de savoirs.`}
          yes="Retirer le dépôt"
          pending={remove.isPending}
          onYes={() =>
            remove.mutateAsync(r.id).then(
              () => {
                announce("Dépôt retiré de tous les hubs.");
                focusAfter("network-nova-repos");
              },
              (x: unknown) => {
                setConfirm(false);
                announce(errorReason(x, "Rien n'a changé. Réessaie."), true);
              },
            )
          }
          onNo={() => {
            setConfirm(false);
            focusAfter(() => trigger.current);
          }}
          testId="network-nova-repo-confirm"
        />
      )}
    </li>
  );
}
