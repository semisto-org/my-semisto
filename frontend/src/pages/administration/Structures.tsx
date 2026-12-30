import { useEffect, useId, useState, type FormEvent } from "react";
import { useSearchParams } from "react-router";
import { useQueryClient } from "@tanstack/react-query";
import { refusalMessage, refusalOf } from "../../api/administration";
import {
  createStructure,
  editStructure,
  deleteStructure,
  useStructures,
  type StructureInput,
  type Structure,
  type StructureView,
} from "../../api/administrationSettings";
import { card as cardClass, focus, AppLink } from "../academy/AcademyLayout";
import { AdministrationFrame, useAdministrationLens } from "./AdministrationLayout";
import { link as linkClass } from "./SharedRecords";
import { Announcement, dangerButton as dangerButtonClass, mainButton as mainButtonClass, secondaryButton as secondaryButtonClass, field as fieldClass, label as labelClass, Section, useAnnouncement, useError, usage } from "./SharedSettings";

// Administratif › Structures (v1 `administratio/structures`) : les structures
// juridiques du hub, leurs pièces et leur régime TVA ; modifier une structure
// (identité commerciale comprise), en ajouter une, supprimer celle qui ne
// porte rien.

// Le focus après un geste : l'élément nommé s'il existe encore, sinon le titre
// de la liste, une fois l'écran redessiné.
export function useFocusBack(fallback: string, data: unknown) {
  const [target, setTarget] = useState<string | null>(null);
  useEffect(() => {
    if (!target) return;
    (document.getElementById(target) ?? document.getElementById(fallback))?.focus();
    setTarget(null);
  }, [target, data, fallback]);
  return setTarget;
}

export function Structures() {
  const lens = useAdministrationLens();
  const [params] = useSearchParams();
  const query = useStructures(params, lens === true);
  const { texte: text, announce } = useAnnouncement();
  const [open, setOpen] = useState<number | null>(null);
  const back = useFocusBack("structures-liste", query.data);

  return (
    <AdministrationFrame<StructureView>
      titre="Structures"
      screen="structures"
      lentille={lens}
      query={query}
      notFilter
      subtitle={() => "Les structures juridiques du hub : chaque pièce comptable appartient à l'une d'elles, chacune avec son régime TVA."}
    >
      {(v) => (
        <div className="flex min-w-0 flex-col gap-8">
          <Announcement texte={text} />
          <Section titre="Structures" id="structures-liste" compte={v.structures.length}>
            <ul className="m-0 flex list-none flex-col gap-3 p-0">
              {v.structures.map((s) => (
                <li key={s.id}>
                  <StructureCard
                    s={s}
                    vue={v}
                    open={open === s.id}
                    toggle={() => setOpen(open === s.id ? null : s.id)}
                    fermer={(message) => {
                      setOpen(null);
                      if (message) announce(message);
                      back(`modifier-structure-${s.id}`);
                    }}
                    deleted={(message) => {
                      announce(message);
                      back("structures-liste");
                    }}
                  />
                </li>
              ))}
            </ul>
          </Section>
          <Section titre="Ajouter une structure" id="structures-ajout">
            <Addition vue={v} announce={announce} />
          </Section>
        </div>
      )}
    </AdministrationFrame>
  );
}

function StructureCard({
  s,
  vue: view,
  open,
  toggle,
  fermer: close,
  deleted,
}: {
  s: Structure;
  vue: StructureView;
  open: boolean;
  toggle: () => void;
  fermer: (message: string | null) => void;
  deleted: (message: string) => void;
}) {
  const form = useId();
  return (
    <article className={`${cardClass} flex flex-col gap-3 p-4`} data-testid="carte-structure">
      <div className="flex flex-wrap items-start justify-between gap-3">
        <div className="min-w-0">
          <h3 className="m-0 flex flex-wrap items-center gap-2 text-base font-black text-encre">
            <span className="min-w-0 break-words">{s.name}</span>
            {s.default && <span className="rounded-full bg-tuile-lavande px-2 py-0.5 text-xs font-bold text-prune">Par défaut</span>}
            <span
              className={`rounded-full px-2 py-0.5 text-xs font-bold ${s.vat_regime.cle === "franchise" ? "bg-tuile-ble text-ton-attention" : "bg-tuile-pousse text-ton-succes"}`}
            >
              {s.vat_regime.libelle}
            </span>
          </h3>
          <p className="mb-0 mt-1 text-sm text-texte-discret">
            {[s.enterprise_number && `BCE ${s.enterprise_number}`, usage(s.depenses, s.recettes)].filter(Boolean).join(" · ")}
          </p>
          {s.manquant.length > 0 && (
            <p className="mb-0 mt-2 rounded-lg bg-tuile-ble px-3 py-2 text-xs text-ton-attention" data-testid="incomplete">
              Incomplète pour émettre un devis : il manque {s.manquant.join(", ")}.
            </p>
          )}
        </div>
        <button
          id={`modifier-structure-${s.id}`}
          type="button"
          aria-expanded={open}
          aria-controls={form}
          aria-label={`Modifier « ${s.name} »`}
          onClick={toggle}
          className={secondaryButtonClass}
        >
          {open ? "Fermer" : "Modifier"}
        </button>
      </div>
      {open && (
        <div id={form}>
          <StructureForm s={s} vue={view} fermer={close} />
        </div>
      )}
      {s.supprimable && <StructureDeletion s={s} deleted={deleted} />}
    </article>
  );
}

const values = (s: Structure) => ({
  name: s.name,
  enterprise_number: s.enterprise_number ?? "",
  vat_regime: s.vat_regime.cle,
  default: s.default,
  address: s.address ?? "",
  email: s.email ?? "",
  phone: s.phone ?? "",
  iban: s.iban ?? "",
  website: s.website ?? "",
  terms_url: s.terms_url ?? "",
  next_invoice_number: String(s.next_invoice_number),
  recommand_company_id: s.recommand_company_id ?? "",
});

function StructureForm({ s, vue: view, fermer: close }: { s: Structure; vue: StructureView; fermer: (message: string | null) => void }) {
  const client = useQueryClient();
  const [v, setV] = useState(values(s));
  const [sending, setSending] = useState(false);
  const e = useError();
  const id = useId();
  const fieldText = (name: keyof typeof v, label: string, extra: Record<string, unknown> = {}) => (
    <label className={labelClass}>
      {label}
      <input
        {...e.attributes(name)}
        type="text"
        value={String(v[name])}
        onChange={(ev) => setV({ ...v, [name]: ev.target.value })}
        className={`${fieldClass} border-filet-champ`}
        {...extra}
      />
      {e.under(name)}
    </label>
  );
  // Le premier champ reçoit le focus à l'ouverture.
  useEffect(() => {
    document.getElementById(`${id}-nom`)?.focus();
  }, [id]);

  const send = (ev: FormEvent) => {
    ev.preventDefault();
    if (sending) return;
    if (!v.name.trim()) return e.set("Le nom doit être rempli.", { name: ["Le nom doit être rempli."] });
    setSending(true);
    e.set(null);
    const input: StructureInput = { ...v };
    editStructure(s.id, input).then(
      (r) => client.invalidateQueries({ queryKey: ["administratif"] }).then(() => close(r.message)),
      (err) => {
        setSending(false);
        const refusal = refusalOf(err);
        e.set(refusalMessage(refusal), refusal.champs);
      },
    );
  };

  return (
    <form onSubmit={send} noValidate className="flex flex-col gap-4 border-t border-encre/7 pt-4" aria-label={`Modifier « ${s.name} »`}>
      <div className="grid gap-3 sm:grid-cols-2">
        <label className={labelClass}>
          Nom
          <input
            {...e.attributes("name")}
            id={`${id}-nom`}
            type="text"
            value={v.name}
            onChange={(ev) => setV({ ...v, name: ev.target.value })}
            className={`${fieldClass} border-filet-champ`}
          />
          {e.under("name")}
        </label>
        {fieldText("enterprise_number", "N° d'entreprise", { placeholder: "0000.000.000" })}
        <label className={labelClass}>
          Régime TVA
          <select
            {...e.attributes("vat_regime")}
            value={v.vat_regime}
            onChange={(ev) => setV({ ...v, vat_regime: ev.target.value })}
            className={`${fieldClass} border-filet-champ`}
          >
            {view.regimes.map((r) => (
              <option key={r.cle} value={r.cle}>
                {r.libelle}
              </option>
            ))}
          </select>
          {e.under("vat_regime")}
        </label>
        <label className="flex min-h-11 items-center gap-2 self-end text-sm text-encre">
          <input type="checkbox" checked={v.default} onChange={(ev) => setV({ ...v, default: ev.target.checked })} className="h-5 w-5" />
          Structure par défaut
        </label>
      </div>
      <fieldset className="m-0 flex min-w-0 flex-col gap-3 border-0 border-t border-encre/7 p-0 pt-3">
        <legend className="p-0 text-sm font-black text-encre">Coordonnées pour les documents</legend>
        <p className="m-0 text-xs text-texte-discret">Ce que porteront les devis émis sous cette structure : à qui écrire, où payer, à quelles conditions.</p>
        <div className="grid gap-3 sm:grid-cols-2">
          <label className={`${labelClass} sm:col-span-2`}>
            Adresse
            <textarea
              {...e.attributes("address")}
              rows={3}
              value={v.address}
              onChange={(ev) => setV({ ...v, address: ev.target.value })}
              className={`${fieldClass} border-filet-champ`}
            />
            {e.under("address")}
          </label>
          {fieldText("email", "Courriel", { type: "email", inputMode: "email", autoComplete: "off" })}
          {fieldText("phone", "Téléphone", { type: "tel" })}
          {fieldText("iban", "IBAN", { placeholder: "BE00 0000 0000 0000" })}
          {fieldText("terms_url", "Conditions générales (adresse web)", { type: "url", inputMode: "url", placeholder: "https://" })}
          {fieldText("website", "Site web", { type: "url", inputMode: "url", placeholder: "https://" })}
          <label className={labelClass}>
            Prochain n° de facture
            <input
              {...e.attributes("next_invoice_number")}
              type="text"
              inputMode="numeric"
              value={v.next_invoice_number}
              onChange={(ev) => setV({ ...v, next_invoice_number: ev.target.value })}
              className={`${fieldClass} border-filet-champ`}
            />
            <span className="text-xs font-normal text-texte-discret">Il ne peut pas redescendre sous une facture déjà émise.</span>
            {e.under("next_invoice_number")}
          </label>
          <label className={labelClass}>
            Identifiant Recommand
            <input
              {...e.attributes("recommand_company_id")}
              type="text"
              value={v.recommand_company_id}
              onChange={(ev) => setV({ ...v, recommand_company_id: ev.target.value })}
              placeholder="c_…"
              className={`${fieldClass} border-filet-champ font-mono`}
            />
            <span className="text-xs font-normal text-texte-discret">
              Pour envoyer ses factures par Peppol. Vide : celui de la configuration, pour la structure par défaut.
            </span>
            {e.under("recommand_company_id")}
          </label>
        </div>
      </fieldset>
      {e.block}
      <div className="flex flex-wrap items-center gap-2">
        <button type="submit" aria-disabled={sending || undefined} className={mainButtonClass}>
          {sending ? "Enregistrement…" : "Enregistrer"}
        </button>
        <button type="button" onClick={() => close(null)} className={secondaryButtonClass}>
          Annuler
        </button>
        <AppLink url={view.liens.messages_factures} className={`${linkClass} inline-flex min-h-11 items-center text-sm`}>
          Le message des factures envoyées par courriel
        </AppLink>
      </div>
    </form>
  );
}

function StructureDeletion({ s, deleted }: { s: Structure; deleted: (message: string) => void }) {
  const client = useQueryClient();
  const [open, setOpen] = useState(false);
  const [sending, setSending] = useState(false);
  const e = useError();
  useEffect(() => {
    if (open) document.getElementById(`confirmer-suppression-${s.id}`)?.focus();
  }, [open, s.id]);

  if (!open)
    return (
      <div>
        <button
          id={`supprimer-structure-${s.id}`}
          type="button"
          onClick={() => setOpen(true)}
          aria-label={`Supprimer « ${s.name} »`}
          className={`inline-flex min-h-11 items-center rounded-full border-2 border-alerte bg-white px-4 text-sm font-bold text-alerte ${focus}`}
        >
          Supprimer
        </button>
      </div>
    );
  return (
    <div className="flex flex-col gap-2 rounded-xl border border-alerte/30 bg-tuile-rose p-3">
      <p className="m-0 text-sm text-encre">Supprimer « {s.name} » ? Elle ne porte aucune pièce.</p>
      {e.block}
      <div className="flex flex-wrap gap-2">
        <button
          id={`confirmer-suppression-${s.id}`}
          type="button"
          aria-disabled={sending || undefined}
          onClick={() => {
            if (sending) return;
            setSending(true);
            deleteStructure(s.id).then(
              (r) => client.invalidateQueries({ queryKey: ["administratif"] }).then(() => deleted(r.message)),
              (err) => {
                setSending(false);
                e.set(refusalMessage(refusalOf(err), "La suppression n'a pas abouti. Réessaie."));
              },
            );
          }}
          className={dangerButtonClass}
        >
          {sending ? "Suppression…" : "Supprimer définitivement"}
        </button>
        <button
          type="button"
          onClick={() => {
            setOpen(false);
            requestAnimationFrame(() => document.getElementById(`supprimer-structure-${s.id}`)?.focus());
          }}
          className={secondaryButtonClass}
        >
          Annuler
        </button>
      </div>
    </div>
  );
}

function Addition({ vue: view, announce }: { vue: StructureView; announce: (t: string) => void }) {
  const client = useQueryClient();
  const empty = { name: "", enterprise_number: "", vat_regime: "normal" };
  const [v, setV] = useState(empty);
  const [sending, setSending] = useState(false);
  const e = useError();

  const send = (ev: FormEvent) => {
    ev.preventDefault();
    if (sending) return;
    if (!v.name.trim()) return e.set("Le nom doit être rempli.", { name: ["Le nom doit être rempli."] });
    setSending(true);
    e.set(null);
    createStructure(v).then(
      (r) =>
        client.invalidateQueries({ queryKey: ["administratif"] }).then(() => {
          setSending(false);
          setV(empty);
          announce(`${r.message} « ${v.name.trim()} » rejoint la liste.`);
        }),
      (err) => {
        setSending(false);
        const refusal = refusalOf(err);
        e.set(refusalMessage(refusal), refusal.champs);
      },
    );
  };

  return (
    <form onSubmit={send} noValidate className={`${cardClass} flex flex-col gap-3 p-4`} aria-labelledby="structures-ajout">
      <div className="grid gap-3 sm:grid-cols-3">
        <label className={labelClass}>
          Nom
          <input
            {...e.attributes("name")}
            type="text"
            value={v.name}
            placeholder="ex. Asso Exemple"
            onChange={(ev) => setV({ ...v, name: ev.target.value })}
            className={`${fieldClass} border-filet-champ`}
          />
          {e.under("name")}
        </label>
        <label className={labelClass}>
          N° d'entreprise
          <input
            {...e.attributes("enterprise_number")}
            type="text"
            value={v.enterprise_number}
            placeholder="0000.000.000"
            onChange={(ev) => setV({ ...v, enterprise_number: ev.target.value })}
            className={`${fieldClass} border-filet-champ`}
          />
          {e.under("enterprise_number")}
        </label>
        <label className={labelClass}>
          Régime TVA
          <select value={v.vat_regime} onChange={(ev) => setV({ ...v, vat_regime: ev.target.value })} className={`${fieldClass} border-filet-champ`}>
            {view.regimes.map((r) => (
              <option key={r.cle} value={r.cle}>
                {r.libelle}
              </option>
            ))}
          </select>
        </label>
      </div>
      {e.block}
      <div>
        <button type="submit" aria-disabled={sending || undefined} className={mainButtonClass}>
          {sending ? "Création…" : "Créer la structure"}
        </button>
      </div>
    </form>
  );
}
