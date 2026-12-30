import { useEffect, useId, useMemo, useState, type FormEvent } from "react";
import { useSearchParams } from "react-router";
import { useQueryClient } from "@tanstack/react-query";
import { refusalMessage, refusalOf, type Option } from "../../api/administration";
import {
  createCategory,
  moveCategory,
  editCategory,
  attachLabel,
  deleteCategory,
  useCategories,
  type Category,
  type OutsideList,
  type CategoryView,
} from "../../api/administrationSettings";
import { card as cardClass, focus } from "../academy/AcademyLayout";
import { AdministrationFrame, useAdministrationLens } from "./AdministrationLayout";
import { Announcement, dangerButton as dangerButtonClass, mainButton as mainButtonClass, secondaryButton as secondaryButtonClass, field as fieldClass, label as labelClass, Section, useAnnouncement, useError, usage } from "./SharedSettings";
import { SearchedChoice, localSearcher } from "./SearchSelect";
import { useFocusBack } from "./Structures";

// Administratif › Catégories (v1 `administratio/finance_categories`) : le
// référentiel des catégories de dépenses et de recettes. Renommer ou
// supprimer une catégorie met à jour les pièces qui la portent (sauf dans un
// exercice clôturé) ; un libellé hors liste s'ajoute à la liste ou rejoint
// une catégorie.

const AUTOMATIC =
  "My Semisto pose ce libellé tout seul (frais km, Billit, Stripe, comptoir, inscriptions, devis) : il ne se renomme pas et ne se supprime pas. Tu peux changer son côté, son ordre, ou l'archiver.";

type Actions = { announce: (t: string) => void; retour: (id: string) => void; ouvrir: (id: number | null) => void };

export function Categories() {
  const lens = useAdministrationLens();
  const [params] = useSearchParams();
  const query = useCategories(params, lens === true);
  const { texte: text, announce } = useAnnouncement();
  const [open, setOpen] = useState<number | null>(null);
  const back = useFocusBack("categories-actives", query.data);
  const actions: Actions = { announce, retour: back, ouvrir: setOpen };

  return (
    <AdministrationFrame<CategoryView>
      titre="Catégories"
      screen="finance_categories"
      lentille={lens}
      query={query}
      notFilter
      subtitle={() =>
        "Les catégories proposées à la saisie des dépenses et des recettes. Renommer ou supprimer une catégorie met à jour les pièces qui la portent."
      }
    >
      {(v) => (
        <div className="flex min-w-0 flex-col gap-8">
          <Announcement texte={text} />
          <Section titre="Ajouter une catégorie" id="categories-ajout">
            <Addition cotes={v.cotes} announce={announce} />
          </Section>
          <Section
            titre="Catégories actives"
            id="categories-actives"
            compte={v.actives.length}
            aide="Dans cet ordre dans les listes de saisie. Les flèches montent ou descendent une catégorie ; « Modifier » la renomme, l'archive ou la supprime."
          >
            {v.actives.length === 0 ? (
              <p className={`${cardClass} m-0 p-4 text-sm text-encre-douce`}>Aucune catégorie pour l'instant. Ajoute la première ci-dessus.</p>
            ) : (
              <ol className="m-0 flex list-none flex-col gap-2 p-0" data-testid="actives">
                {v.actives.map((c) => (
                  <li key={c.id}>
                    <CategoryRow c={c} vue={v} open={open === c.id} gestes={actions} />
                  </li>
                ))}
              </ol>
            )}
          </Section>
          {v.hors_liste.length > 0 && (
            <Section
              titre="Hors liste"
              id="categories-hors-liste"
              compte={v.hors_liste.length}
              aide="Libellés tapés sur des pièces mais absents de la liste. Ajoute-les à la liste, ou rattache leurs pièces à une catégorie existante."
            >
              <ul className="m-0 flex list-none flex-col gap-2 p-0" data-testid="hors-liste">
                {v.hors_liste.map((h) => (
                  <li key={h.libelle}>
                    <RowOutsideList h={h} actives={v.actives} gestes={actions} />
                  </li>
                ))}
              </ul>
            </Section>
          )}
          {v.archivees.length > 0 && (
            <Section
              titre="Archivées"
              id="categories-archivees"
              compte={v.archivees.length}
              aide="Plus proposées à la saisie. Les pièces qui les portent restent telles quelles."
            >
              <ul className="m-0 flex list-none flex-col gap-2 p-0" data-testid="archivees">
                {v.archivees.map((c) => (
                  <li key={c.id}>
                    <CategoryRow c={c} vue={v} open={open === c.id} gestes={actions} />
                  </li>
                ))}
              </ul>
            </Section>
          )}
        </div>
      )}
    </AdministrationFrame>
  );
}

const TONES: Record<string, string> = { expense: "bg-tuile-ble text-ton-attention", revenue: "bg-tuile-lavande text-prune" };

function Arrow({ top }: { top: boolean }) {
  return (
    <svg
      width="16"
      height="16"
      viewBox="0 0 24 24"
      fill="none"
      stroke="currentColor"
      strokeWidth="2.4"
      strokeLinecap="round"
      strokeLinejoin="round"
      aria-hidden="true"
    >
      <path d={top ? "m18 15-6-6-6 6" : "m6 9 6 6 6-6"} />
    </svg>
  );
}

function CategoryRow({ c, vue: view, open, gestes: actions }: { c: Category; vue: CategoryView; open: boolean; gestes: Actions }) {
  const client = useQueryClient();
  const panel = useId();
  const [busy, setBusy] = useState(false);
  const move = (direction: "up" | "down") => {
    if (busy || (direction === "up" ? c.premier : c.dernier)) return;
    setBusy(true);
    moveCategory(c.id, direction).then(
      (r) =>
        client.invalidateQueries({ queryKey: ["administratif", "categories"] }).then(() => {
          setBusy(false);
          actions.announce(r.message);
        }),
      (err) => {
        setBusy(false);
        actions.announce(refusalMessage(refusalOf(err), "Le déplacement n'a pas abouti. Réessaie."));
      },
    );
  };
  const small = `inline-flex min-h-11 min-w-11 items-center justify-center rounded-full text-texte-discret hover:bg-survol-liste aria-disabled:opacity-30 ${focus}`;

  return (
    <article className={`${cardClass} flex flex-col gap-3 p-3`} data-testid="categorie" data-label={c.label}>
      <div className="flex flex-wrap items-center gap-2">
        {c.enabled && (
          <span className="flex flex-none">
            <button
              id={`monter-${c.id}`}
              type="button"
              aria-label={`Monter « ${c.label} »`}
              aria-disabled={c.premier || busy || undefined}
              onClick={() => move("up")}
              className={small}
            >
              <Arrow top />
            </button>
            <button
              id={`descendre-${c.id}`}
              type="button"
              aria-label={`Descendre « ${c.label} »`}
              aria-disabled={c.dernier || busy || undefined}
              onClick={() => move("down")}
              className={small}
            >
              <Arrow top={false} />
            </button>
          </span>
        )}
        <div className="min-w-0 flex-1 basis-44">
          <h3 className={`m-0 flex flex-wrap items-center gap-2 text-[15px] font-black ${c.enabled ? "text-encre" : "text-texte-discret"}`}>
            <span className="min-w-0 break-words">{c.label}</span>
            <span className={`rounded-full px-2 py-0.5 text-xs font-bold ${TONES[c.kind.cle] ?? "bg-encre/7 text-encre-douce"}`}>{c.kind.libelle}</span>
            {c.system && <span className="rounded-full bg-tuile-lavande px-2 py-0.5 text-xs font-bold text-encre-douce">Automatique</span>}
          </h3>
          <p className="m-0 mt-0.5 text-xs text-texte-discret">{usage(c.depenses, c.recettes)}</p>
        </div>
        <button
          id={`modifier-categorie-${c.id}`}
          type="button"
          aria-expanded={open}
          aria-controls={panel}
          aria-label={`Modifier « ${c.label} »`}
          onClick={() => actions.ouvrir(open ? null : c.id)}
          className={secondaryButtonClass}
        >
          {open ? "Fermer" : "Modifier"}
        </button>
      </div>
      {open && (
        <div id={panel} className="flex flex-col gap-4 border-t border-encre/7 pt-3">
          <Rename c={c} cotes={view.cotes} gestes={actions} />
          <div className="flex flex-wrap items-start justify-between gap-3 border-t border-encre/7 pt-3">
            <Archive c={c} gestes={actions} />
            {!c.system && <Delete c={c} autres={view.actives.filter((x) => x.id !== c.id)} gestes={actions} />}
          </div>
        </div>
      )}
    </article>
  );
}

function Rename({ c, cotes: sides, gestes: actions }: { c: Category; cotes: Option[]; gestes: Actions }) {
  const client = useQueryClient();
  const [label, setLabel] = useState(c.label);
  const [kind, setKind] = useState(c.kind.cle);
  const [sending, setSending] = useState(false);
  const e = useError();
  const id = useId();
  const records = c.depenses + c.recettes;
  useEffect(() => {
    document.getElementById(`${id}-libelle`)?.focus();
  }, [id]);

  const send = (ev: FormEvent) => {
    ev.preventDefault();
    if (sending) return;
    if (!label.trim()) return e.set("Le libellé doit être rempli.", { label: ["Le libellé doit être rempli."] });
    setSending(true);
    e.set(null);
    const fields = c.system ? { kind } : { label: label.trim(), kind };
    editCategory(c.id, fields).then(
      (r) =>
        client.invalidateQueries({ queryKey: ["administratif"] }).then(() => {
          actions.ouvrir(null);
          actions.announce(r.message);
          actions.retour(`modifier-categorie-${c.id}`);
        }),
      (err) => {
        setSending(false);
        const refusal = refusalOf(err);
        e.set(refusalMessage(refusal), refusal.champs);
      },
    );
  };

  return (
    <form onSubmit={send} noValidate className="flex flex-col gap-2" aria-label={`Renommer « ${c.label} »`}>
      <div className="grid gap-3 sm:grid-cols-[minmax(0,1fr)_16rem]">
        <label className={labelClass}>
          Libellé
          <input
            {...e.attributes("label")}
            id={`${id}-libelle`}
            type="text"
            value={label}
            readOnly={c.system}
            onChange={(ev) => setLabel(ev.target.value)}
            className={`${fieldClass} border-filet-champ ${c.system ? "bg-fond-vide text-texte-discret" : ""}`}
          />
          {e.under("label")}
        </label>
        <label className={labelClass}>
          S'applique aux
          <select {...e.attributes("kind")} value={kind} onChange={(ev) => setKind(ev.target.value)} className={`${fieldClass} border-filet-champ`}>
            {sides.map((o) => (
              <option key={o.cle} value={o.cle}>
                {o.libelle}
              </option>
            ))}
          </select>
          {e.under("kind")}
        </label>
      </div>
      <p className="m-0 text-xs text-texte-discret">
        {c.system
          ? AUTOMATIC
          : records === 0
            ? "Aucune pièce ne porte encore cette catégorie."
            : `Renommer met aussi à jour ${records === 1 ? "la pièce qui porte" : `les ${records} pièces qui portent`} cette catégorie (sauf dans un exercice clôturé).`}
      </p>
      {e.block}
      <div>
        <button type="submit" aria-disabled={sending || undefined} className={mainButtonClass}>
          {sending ? "Enregistrement…" : "Enregistrer"}
        </button>
      </div>
    </form>
  );
}

function Archive({ c, gestes: actions }: { c: Category; gestes: Actions }) {
  const client = useQueryClient();
  const [sending, setSending] = useState(false);
  const e = useError();
  return (
    <div className="flex flex-col gap-2">
      <button
        type="button"
        aria-disabled={sending || undefined}
        onClick={() => {
          if (sending) return;
          setSending(true);
          editCategory(c.id, { enabled: !c.enabled }).then(
            (r) =>
              client.invalidateQueries({ queryKey: ["administratif"] }).then(() => {
                actions.ouvrir(null);
                actions.announce(r.message);
                actions.retour(`modifier-categorie-${c.id}`);
              }),
            (err) => {
              setSending(false);
              e.set(refusalMessage(refusalOf(err)));
            },
          );
        }}
        className={secondaryButtonClass}
      >
        {c.enabled ? "Archiver" : "Réactiver"}
      </button>
      {e.block}
    </div>
  );
}

function Delete({ c, autres: other, gestes: actions }: { c: Category; autres: Category[]; gestes: Actions }) {
  const client = useQueryClient();
  const records = c.depenses + c.recettes;
  const [open, setOpen] = useState(false);
  const [replacement, setReplacement] = useState(other[0]?.id ?? 0);
  const [sending, setSending] = useState(false);
  const e = useError();
  const id = useId();
  const searchOther = useMemo(() => localSearcher(other.map((a) => ({ cle: String(a.id), libelle: a.label }))), [other]);
  useEffect(() => {
    if (open) (records ? document.querySelector<HTMLElement>(`[id="${id}-remplacante"] input`) : document.getElementById(`${id}-confirmer`))?.focus();
  }, [open, records, id]);

  if (records > 0 && other.length === 0)
    return (
      <p className="m-0 max-w-sm text-xs text-texte-discret">Des pièces la portent et aucune autre catégorie active ne peut les recevoir : archive-la plutôt.</p>
    );

  const confirm = () => {
    if (sending) return;
    setSending(true);
    deleteCategory(c.id, records ? replacement : null).then(
      (r) =>
        client.invalidateQueries({ queryKey: ["administratif"] }).then(() => {
          actions.ouvrir(null);
          actions.announce(r.message);
          actions.retour(r.resultat === "archived" ? `modifier-categorie-${c.id}` : "categories-actives");
        }),
      (err) => {
        setSending(false);
        e.set(refusalMessage(refusalOf(err), "La suppression n'a pas abouti. Réessaie."));
      },
    );
  };

  if (!open)
    return (
      <button
        id={`${id}-ouvrir`}
        type="button"
        onClick={() => setOpen(true)}
        className={`inline-flex min-h-11 items-center rounded-full border-2 border-alerte bg-white px-4 text-sm font-bold text-alerte ${focus}`}
      >
        Supprimer
      </button>
    );
  return (
    <div className="flex w-full flex-col gap-2 rounded-xl border border-alerte/30 bg-tuile-rose p-3">
      {records ? (
        <label className={labelClass}>
          Supprimer « {c.label} » et déplacer {records === 1 ? "sa pièce" : `ses ${records} pièces`} vers
          <div id={`${id}-remplacante`}>
            <SearchedChoice
              valeur={String(replacement)}
              libelle={other.find((a) => a.id === replacement)?.label ?? null}
              search={searchOther}
              etiquette={`Catégorie qui reçoit les pièces de « ${c.label} »`}
              onChoose={(key) => setReplacement(Number(key))}
            />
          </div>
        </label>
      ) : (
        <p className="m-0 text-sm text-encre">Supprimer la catégorie « {c.label} » ?</p>
      )}
      {e.block}
      <div className="flex flex-wrap gap-2">
        <button id={`${id}-confirmer`} type="button" aria-disabled={sending || undefined} onClick={confirm} className={dangerButtonClass}>
          {sending ? "Suppression…" : records ? "Supprimer et déplacer" : "Supprimer définitivement"}
        </button>
        <button
          type="button"
          onClick={() => {
            setOpen(false);
            requestAnimationFrame(() => document.getElementById(`${id}-ouvrir`)?.focus());
          }}
          className={secondaryButtonClass}
        >
          Annuler
        </button>
      </div>
    </div>
  );
}

function RowOutsideList({ h, actives: active, gestes: actions }: { h: OutsideList; actives: Category[]; gestes: Actions }) {
  const client = useQueryClient();
  const [target, setTarget] = useState(active[0]?.id ?? 0);
  const searchActive = useMemo(() => localSearcher(active.map((a) => ({ cle: String(a.id), libelle: a.label }))), [active]);
  const [sending, setSending] = useState(false);
  const e = useError();
  const after = (p: Promise<{ message: string }>) => {
    if (sending) return;
    setSending(true);
    p.then(
      (r) =>
        client.invalidateQueries({ queryKey: ["administratif"] }).then(() => {
          actions.announce(r.message);
          actions.retour(document.getElementById("categories-hors-liste") ? "categories-hors-liste" : "categories-actives");
        }),
      (err) => {
        setSending(false);
        e.set(refusalMessage(refusalOf(err)));
      },
    );
  };
  return (
    <article className={`${cardClass} flex flex-col gap-2 p-3`} data-testid="hors-liste-ligne">
      <div className="flex flex-wrap items-center justify-between gap-3">
        <div className="min-w-0">
          <h3 className="m-0 break-words text-[15px] font-black text-encre">{h.libelle}</h3>
          <p className="m-0 mt-0.5 text-xs text-texte-discret">{usage(h.depenses, h.recettes)}</p>
        </div>
        <div className="flex flex-wrap items-end gap-2">
          <button
            type="button"
            aria-label={`Ajouter « ${h.libelle} » à la liste`}
            aria-disabled={sending || undefined}
            onClick={() => after(createCategory(h.libelle, h.cote))}
            className={secondaryButtonClass}
          >
            Ajouter à la liste
          </button>
          {active.length > 0 && (
            <>
              <SearchedChoice
                valeur={String(target)}
                libelle={active.find((a) => a.id === target)?.label ?? null}
                search={searchActive}
                etiquette={`Rattacher « ${h.libelle} » à la catégorie`}
                onChoose={(key) => setTarget(Number(key))}
                className="w-56 max-w-full"
              />
              <button
                type="button"
                aria-label={`Rattacher « ${h.libelle} » à la catégorie choisie`}
                aria-disabled={sending || undefined}
                onClick={() => after(attachLabel(h.libelle, target))}
                className={secondaryButtonClass}
              >
                Rattacher
              </button>
            </>
          )}
        </div>
      </div>
      {e.block}
    </article>
  );
}

function Addition({ cotes: sides, announce }: { cotes: Option[]; announce: (t: string) => void }) {
  const client = useQueryClient();
  const [label, setLabel] = useState("");
  const [kind, setKind] = useState("both");
  const [sending, setSending] = useState(false);
  const e = useError();
  const send = (ev: FormEvent) => {
    ev.preventDefault();
    if (sending) return;
    if (!label.trim()) return e.set("Le libellé doit être rempli.", { label: ["Le libellé doit être rempli."] });
    setSending(true);
    e.set(null);
    createCategory(label.trim(), kind).then(
      (r) =>
        client.invalidateQueries({ queryKey: ["administratif"] }).then(() => {
          setSending(false);
          announce(`${r.message} « ${label.trim()} » rejoint la fin de la liste.`);
          setLabel("");
        }),
      (err) => {
        setSending(false);
        const refusal = refusalOf(err);
        e.set(refusalMessage(refusal), refusal.champs);
      },
    );
  };
  return (
    <form onSubmit={send} noValidate className={`${cardClass} flex flex-col gap-3 p-4`} aria-labelledby="categories-ajout">
      <div className="grid gap-3 sm:grid-cols-[minmax(0,1fr)_16rem]">
        <label className={labelClass}>
          Nouvelle catégorie
          <input
            {...e.attributes("label")}
            type="text"
            value={label}
            placeholder="ex. Matériel de pépinière"
            onChange={(ev) => setLabel(ev.target.value)}
            className={`${fieldClass} border-filet-champ`}
          />
          {e.under("label")}
        </label>
        <label className={labelClass}>
          S'applique aux
          <select value={kind} onChange={(ev) => setKind(ev.target.value)} className={`${fieldClass} border-filet-champ`}>
            {sides.map((o) => (
              <option key={o.cle} value={o.cle}>
                {o.libelle}
              </option>
            ))}
          </select>
        </label>
      </div>
      {e.block}
      <div>
        <button type="submit" aria-disabled={sending || undefined} className={mainButtonClass}>
          {sending ? "Ajout…" : "Ajouter"}
        </button>
      </div>
    </form>
  );
}
