import { useEffect, useId, useRef, useState } from "react";
import { Link, useNavigate, useParams } from "react-router";
import { ApiError } from "../../api/client";
import {
  useCollectiveComposer,
  useCollectiveMessage,
  useEditCollectiveMessage,
  usePublishInCollective,
  type HubGroup,
  type CollectiveMessage,
} from "../../api/hubMessages";
import { sendFile } from "../../api/directUpload";
import { type EditorHandle } from "../messaging/RichEditor";
import { emptyBody, textOf } from "../messaging/rich";
import { NEWS_TEXT, NEWS_TITLE } from "../project/MessageEditor";
import type { ProposedCategory } from "../../api/projectMessage";
import { Icon } from "../../ui/Icon";
import { Loading, TitleField, Body, Header, NotFound, button as buttonClass, card as cardClass, label as labelClass, focus, subtleLink as subtleLinkClass, serverRefusal, missingTitle, useAlert, type Errors } from "../project/editing";

// « Nouveau message » et « Modifier » de la section « Discussions » du collectif
// (Michael, 2026-12-15). Le titre, la catégorie, le corps, puis « Qui peut le
// lire » : tous les membres actifs (par défaut) ou un ou plusieurs groupes.
// Publier prévient TOUJOURS toute l'audience : pas de choix « prévenir », pas de
// brouillon, pas de publication programmée, pas de note vocale.

const PUBLISH_DEFAULT = "Le message n'a pas pu être publié. Ton texte est gardé.";
const SAVE_DEFAULT = "Le message n'a pas pu être enregistré. Ton texte est gardé.";

const refusal = (e: unknown, defaultValue: string) => {
  if (e instanceof ApiError && e.code === "news_must_be_public") return "« Nouvelles du mois » s'adresse à tous les membres : elle ne se réserve pas à des groupes.";
  if (e instanceof ApiError && e.code === "unknown_group") return "Un des groupes choisis n'existe plus. Recharge la page et choisis de nouveau.";
  return serverRefusal(e, defaultValue, "message");
};

// Une pastille par catégorie (radio), plus lisible qu'une liste déroulante pour
// sept choix ; recliquer la catégorie choisie la retire (facultative).
function CategoryChoice({
  ids,
  categories,
  categorie: category,
  setCategory,
  busy,
}: {
  ids: string;
  categories: ProposedCategory[];
  categorie: string;
  setCategory: (c: string) => void;
  busy: boolean;
}) {
  const news = categories.find((c) => String(c.id) === category)?.news;
  return (
    <fieldset className="m-0 flex flex-col gap-2 border-0 p-0" aria-describedby={news ? `${ids}-news` : undefined}>
      <legend className={`${labelClass} mb-2`}>
        Catégorie <span className="font-normal text-texte-discret">(facultative)</span>
      </legend>
      <div className="flex flex-wrap gap-2">
        {categories.map((c) => {
          const on = String(c.id) === category;
          return (
            <label
              key={c.id}
              className={`inline-flex min-h-9 cursor-pointer items-center rounded-full px-3.5 text-sm font-bold has-[:focus-visible]:outline-2 has-[:focus-visible]:outline-prune ${
                on ? "bg-encre text-white" : "bg-white text-encre-douce ring-1 ring-inset ring-encre/15 hover:bg-survol-liste"
              }`}
            >
              <input
                type="radio"
                name={`${ids}-categorie`}
                value={c.id}
                checked={on}
                disabled={busy}
                onChange={() => setCategory(String(c.id))}
                onClick={() => on && setCategory("")}
                className="sr-only"
              />
              {c.label}
            </label>
          );
        })}
      </div>
      {news && (
        <div id={`${ids}-news`} role="note" className="mt-1 flex gap-3 rounded-xl border border-prune/20 bg-tuile-lavande px-4 py-3 text-sm text-encre-douce">
          <span aria-hidden="true" className="text-lg leading-none">
            📣
          </span>
          <div>
            <p className="m-0 font-bold text-encre">{NEWS_TITLE}</p>
            <p className="m-0 mt-0.5 text-encre-douce">{NEWS_TEXT}</p>
          </div>
        </div>
      )}
    </fieldset>
  );
}

// « Qui peut le lire ? » : deux cartes à choisir, puis les groupes en pastilles.
function AudienceField({
  ids,
  groupes: groups,
  restricted,
  setRestricted,
  chosen,
  setChosen,
  activeMembers,
  news,
  erreur: error,
  busy,
}: {
  ids: string;
  groupes: HubGroup[];
  restricted: boolean;
  setRestricted: (r: boolean) => void;
  chosen: number[];
  setChosen: (ids: number[]) => void;
  activeMembers?: number;
  news: boolean;
  erreur?: string;
  busy: boolean;
}) {
  const [searched, setSearched] = useState("");
  const visible = groups.filter((g) => g.name.toLowerCase().includes(searched.trim().toLowerCase()));
  const toggle = (id: number) => setChosen(chosen.includes(id) ? chosen.filter((x) => x !== id) : [...chosen, id]);
  const closed = news || groups.length === 0;
  const options = [
    {
      on: !restricted,
      choose: () => setRestricted(false),
      titre: "Tous les membres actifs",
      detail: activeMembers !== undefined ? `${activeMembers} personne${activeMembers > 1 ? "s" : ""}, toi compris.` : "Toute personne active du collectif.",
      disabled: false,
    },
    {
      on: restricted,
      choose: () => setRestricted(true),
      titre: "Seulement certains groupes",
      detail: news
        ? "« Nouvelles du mois » s'adresse toujours à tous les membres."
        : groups.length === 0
          ? "Aucun groupe dans ce hub : ils se créent dans les réglages du hub."
          : "Le message porte un cadenas et le nom des groupes.",
      disabled: closed,
    },
  ];
  return (
    <fieldset className="m-0 flex flex-col gap-3 border-0 p-0">
      <legend className={`${labelClass} mb-2`}>Qui peut le lire ?</legend>
      <div className="grid gap-3 sm:grid-cols-2">
        {options.map((o) => (
          <label
            key={o.titre}
            className={`flex items-start gap-3 rounded-2xl p-4 has-[:focus-visible]:outline-2 has-[:focus-visible]:outline-prune ${
              o.disabled ? "cursor-not-allowed opacity-60" : "cursor-pointer"
            } ${o.on ? "bg-tuile-lavande ring-2 ring-inset ring-prune" : "bg-white ring-1 ring-inset ring-encre/15 hover:bg-survol-liste"}`}
          >
            <input
              type="radio"
              name={`${ids}-audience`}
              checked={o.on}
              onChange={o.choose}
              disabled={busy || o.disabled}
              className="mt-0.5 size-4 flex-none accent-prune"
            />
            <span className="flex flex-col gap-0.5">
              <span className="text-[15px] font-bold text-encre">{o.titre}</span>
              <span className="text-[13px] text-encre-douce">{o.detail}</span>
            </span>
          </label>
        ))}
      </div>
      {restricted && (
        <div className="flex flex-col gap-2">
          {groups.length > 8 && (
            <input
              type="search"
              value={searched}
              onChange={(e) => setSearched(e.target.value)}
              placeholder="Chercher un groupe…"
              aria-label="Chercher un groupe"
              className={`min-h-10 w-full rounded-lg border border-filet-champ bg-white px-3 text-[15px] sm:max-w-sm ${focus}`}
            />
          )}
          <ul className="m-0 flex list-none flex-wrap gap-2 p-0" aria-label="Groupes qui peuvent le lire">
            {visible.map((g) => {
              const on = chosen.includes(g.id);
              return (
                <li key={g.id}>
                  <label
                    className={`inline-flex min-h-9 cursor-pointer items-center gap-1.5 rounded-full px-3.5 text-sm font-bold has-[:focus-visible]:outline-2 has-[:focus-visible]:outline-prune ${
                      on ? "bg-encre text-white" : "bg-white text-encre-douce ring-1 ring-inset ring-encre/15 hover:bg-survol-liste"
                    }`}
                  >
                    <input type="checkbox" checked={on} onChange={() => toggle(g.id)} disabled={busy} className="sr-only" />
                    {on && <span aria-hidden="true">✓</span>}
                    {g.name}
                    {g.mine && <span className={`font-normal ${on ? "text-white/70" : "text-texte-discret"}`}>· le tien</span>}
                  </label>
                </li>
              );
            })}
          </ul>
        </div>
      )}
      {error && (
        <p role="alert" className="m-0 text-sm font-bold text-alerte">
          {error}
        </p>
      )}
    </fieldset>
  );
}

// Qui sera prévenu en publiant, en clair, dans la bande du bas.
const listInLight = (names: string[]) => (names.length <= 1 ? (names[0] ?? "") : `${names.slice(0, -1).join(", ")} et ${names[names.length - 1]}`);
const notifiedInLight = (restricted: boolean, chosen: number[], groups: HubGroup[], activeMembers?: number) => {
  if (!restricted) return activeMembers !== undefined ? `En publiant, les ${activeMembers} membres actifs sont prévenus.` : "En publiant, tous les membres actifs sont prévenus.";
  const names = groups.filter((g) => chosen.includes(g.id)).map((g) => g.name);
  if (names.length === 0) return "Choisis au moins un groupe.";
  return `En publiant, les membres de ${listInLight(names)} sont prévenus.`;
};

function Footer({ texte: text, cancel, libelle: label, busy, alerte: alert, nAlert }: { texte: string; cancel: string; libelle: string; busy: boolean; alerte: string | null; nAlert: number }) {
  return (
    <div className="-mx-5 -mb-5 mt-1 flex flex-col gap-2 rounded-b-2xl border-t border-encre/10 bg-fond-vide px-5 py-4 sm:-mx-7 sm:-mb-7 sm:px-7">
      <div className="flex flex-wrap items-center gap-3">
        <p className="m-0 flex min-w-0 flex-1 items-center gap-2 text-sm text-encre-douce">
          <span className="flex-none text-texte-discret"><Icon name="bell" size={16} /></span>
          {text}
        </p>
        <Link to={cancel} className={subtleLinkClass}>
          Annuler
        </Link>
        <button type="submit" aria-disabled={busy || undefined} className={`${buttonClass} bg-vert-action text-white aria-disabled:opacity-60`}>
          {label}
        </button>
      </div>
      {alert && (
        <p key={nAlert} role="alert" className="m-0 text-sm font-bold text-alerte">
          {alert}
        </p>
      )}
    </div>
  );
}

const NO_GROUP = "Choisis au moins un groupe, ou ouvre le message à tous les membres actifs.";

export function NewCollectiveMessage() {
  const query = useCollectiveComposer();
  const h1 = useRef<HTMLHeadingElement>(null);
  useEffect(() => h1.current?.focus(), []);
  const c = query.data;
  const loadingRefusal = query.error instanceof ApiError ? query.error : null;
  return (
    <div className="flex max-w-page flex-col gap-sections pb-reserve-bas pt-page-haut">
      {!c && loadingRefusal && [403, 404].includes(loadingRefusal.status) ? (
        <NotFound h1={h1} lien="/messages" labelLink="Voir les discussions" texte="Cette section est réservée aux membres actifs du collectif." />
      ) : c ? (
        <>
          <Header retour="/messages" labelBack="Discussions" titre="Nouveau message" h1={h1} fullPage />
          <NewForm composer={c} />
        </>
      ) : (
        <>
          <Header retour="/messages" labelBack="Discussions" titre="Nouveau message" h1={h1} fullPage />
          <Loading texte="Chargement du composeur…" erreur={query.isError} retry={() => void query.refetch()} />
        </>
      )}
    </div>
  );
}

function NewForm({ composer }: { composer: NonNullable<ReturnType<typeof useCollectiveComposer>["data"]> }) {
  const ids = useId();
  const navigate = useNavigate();
  const publish = usePublishInCollective();
  const editor = useRef<EditorHandle>(null);
  const titleField = useRef<HTMLInputElement>(null);
  const [title, setTitle] = useState("");
  const [category, setCategory] = useState("");
  const [body, setBody] = useState("");
  const [restricted, setRestricted] = useState(false);
  const [chosen, setChosen] = useState<number[]>([]);
  const [errors, setErrors] = useState<Errors & { audience?: string }>({});
  const [nErrors, setNErrors] = useState(0);
  const [alert, setAlert, nAlert] = useAlert();
  const busy = publish.isPending;
  const news = Boolean(composer.categories.find((x) => String(x.id) === category)?.news);

  useEffect(() => {
    if (news) setRestricted(false);
  }, [news]);

  const send = () => {
    if (busy) return;
    const html = editor.current?.html() ?? body;
    const e: Errors & { audience?: string } = {};
    if (!title.trim()) e.titre = missingTitle("message");
    if (restricted && chosen.length === 0) e.audience = NO_GROUP;
    setErrors(e);
    setAlert(null);
    if (Object.keys(e).length > 0) {
      setNErrors((n) => n + 1);
      if (e.titre) titleField.current?.focus();
      return;
    }
    if (editor.current?.inProgress()) return setAlert("Un fichier est encore en cours d'envoi : attends qu'il soit joint avant de publier.");
    publish.mutate(
      { title: title.trim(), body: textOf(html) ? html : "", categoryId: category ? Number(category) : null, groupIds: restricted ? chosen : [] },
      {
        onSuccess: (r) => navigate(`/messages/${r.message.id}`, { state: { annonce: "Message publié." } }),
        onError: (err) => setAlert(refusal(err, PUBLISH_DEFAULT)),
      },
    );
  };

  return (
    <form
      noValidate
      onSubmit={(e) => {
        e.preventDefault();
        send();
      }}
      className={`${cardClass} flex max-w-[820px] flex-col gap-6`}
    >
      <TitleField ids={ids} titre={title} setTitle={setTitle} erreur={errors.titre} cle={nErrors} busy={busy} titleField={titleField} />
      <CategoryChoice ids={ids} categories={composer.categories} categorie={category} setCategory={setCategory} busy={busy} />
      <Body ids={ids} editor={editor} initial="" onChange={setBody} upload={(f) => sendFile(f, { hubId: composer.projet.hub_id })} />
      <AudienceField
        ids={ids}
        groupes={composer.groupes}
        restricted={restricted}
        setRestricted={setRestricted}
        chosen={chosen}
        setChosen={setChosen}
        activeMembers={composer.active_members}
        news={news}
        erreur={errors.audience}
        busy={busy}
      />
      <Footer
        texte={notifiedInLight(restricted, chosen, composer.groupes, composer.active_members)}
        cancel="/messages"
        libelle={busy ? "Publication…" : "Publier"}
        busy={busy}
        alerte={alert}
        nAlert={nAlert}
      />
    </form>
  );
}

export function EditCollectiveMessage() {
  const { messageId } = useParams();
  const id = Number(messageId);
  const valid = Number.isInteger(id) && id > 0;
  const query = useCollectiveMessage(id);
  const h1 = useRef<HTMLHeadingElement>(null);
  useEffect(() => h1.current?.focus(), []);
  const d = query.data;
  const page = `/messages/${id}`;
  const notFound = !valid || (!d && query.error instanceof ApiError && [403, 404].includes(query.error.status));
  return (
    <div className="flex max-w-page flex-col gap-sections pb-reserve-bas pt-page-haut">
      {notFound ? (
        <NotFound h1={h1} lien="/messages" labelLink="Voir les discussions" texte="Ce message est introuvable, ou tu n'y as pas accès." />
      ) : d ? (
        <>
          <Header retour={page} labelBack={d.message.title} titre="Modifier le message" h1={h1} fullPage />
          {d.edit ? (
            <EditForm data={d} edit={d.edit} />
          ) : (
            <p className="m-0 text-encre-douce">
              Seul·e l'auteur·rice du message, ou un·e admin du hub, peut le modifier.{" "}
              <Link to={page} className={`font-bold text-prune underline ${focus}`}>
                Revenir au message
              </Link>
            </p>
          )}
        </>
      ) : (
        <>
          <Header retour={page} labelBack="Le message" titre="Modifier le message" h1={h1} fullPage />
          <Loading texte="Chargement du message…" erreur={query.isError} retry={() => void query.refetch()} />
        </>
      )}
    </div>
  );
}

function EditForm({ data, edit }: { data: CollectiveMessage; edit: NonNullable<CollectiveMessage["edit"]> }) {
  const ids = useId();
  const navigate = useNavigate();
  const id = data.message.id;
  const applyEdit = useEditCollectiveMessage(id);
  const editor = useRef<EditorHandle>(null);
  const titleField = useRef<HTMLInputElement>(null);
  const [title, setTitle] = useState(data.message.title);
  const [category, setCategory] = useState(data.message.category?.id ? String(data.message.category.id) : "");
  const [initial] = useState(edit.body_source_html ?? "");
  const [restricted, setRestricted] = useState(data.message.groupes.length > 0);
  const [chosen, setChosen] = useState<number[]>(data.message.groupes.map((g) => g.id));
  const [errors, setErrors] = useState<Errors & { audience?: string }>({});
  const [nErrors, setNErrors] = useState(0);
  const [alert, setAlert, nAlert] = useAlert();
  const busy = applyEdit.isPending;
  const news = Boolean(edit.categories.find((x) => String(x.id) === category)?.news);

  useEffect(() => {
    if (news) setRestricted(false);
  }, [news]);

  const save = (e: React.FormEvent) => {
    e.preventDefault();
    if (busy) return;
    const er: Errors & { audience?: string } = {};
    if (!title.trim()) er.titre = missingTitle("message");
    if (restricted && chosen.length === 0) er.audience = NO_GROUP;
    setErrors(er);
    setAlert(null);
    if (Object.keys(er).length > 0) {
      setNErrors((n) => n + 1);
      if (er.titre) titleField.current?.focus();
      return;
    }
    if (editor.current?.inProgress()) return setAlert("Un fichier est encore en cours d'envoi : attends qu'il soit joint avant d'enregistrer.");
    const html = edit.body_editable ? (editor.current?.html() ?? initial) : undefined;
    applyEdit.mutate(
      {
        title: title.trim(),
        categoryId: category ? Number(category) : null,
        body: html === undefined ? undefined : emptyBody(html) ? "" : html,
        groupIds: restricted ? chosen : [],
      },
      {
        onSuccess: () => navigate(`/messages/${id}`, { state: { annonce: "Message mis à jour." } }),
        onError: (err) => setAlert(refusal(err, SAVE_DEFAULT)),
      },
    );
  };

  return (
    <form noValidate onSubmit={save} className={`${cardClass} flex max-w-[820px] flex-col gap-6`}>
      <TitleField ids={ids} titre={title} setTitle={setTitle} erreur={errors.titre} cle={nErrors} busy={busy} titleField={titleField} />
      <CategoryChoice ids={ids} categories={edit.categories} categorie={category} setCategory={setCategory} busy={busy} />
      {edit.body_editable ? (
        <Body ids={ids} editor={editor} initial={initial} upload={(f) => sendFile(f, { hubId: data.projet.hub_id })} />
      ) : (
        <p className="m-0 rounded-xl border border-encre/10 bg-fond-vide px-4 py-3 text-sm text-encre-douce">
          Ce message porte un élément que cet éditeur ne sait pas garder (une vidéo ou un cadre intégré) : son texte reste tel quel, le reste se modifie quand même.
        </p>
      )}
      <AudienceField
        ids={ids}
        groupes={edit.groupes}
        restricted={restricted}
        setRestricted={setRestricted}
        chosen={chosen}
        setChosen={setChosen}
        news={news}
        erreur={errors.audience}
        busy={busy}
      />
      <Footer
        texte="Ouvrir le message à plus de personnes les prévient une fois. Le restreindre ne prévient personne."
        cancel={`/messages/${id}`}
        libelle={busy ? "Enregistrement…" : "Enregistrer"}
        busy={busy}
        alerte={alert}
        nAlert={nAlert}
      />
    </form>
  );
}
