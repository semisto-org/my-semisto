import { useEffect, useRef, useState, type FormEvent } from "react";
import {
  useCancelRedemption,
  useCreateSemosOutlet,
  useHonorRedemption,
  useSeedSemosOutlets,
  useSemosOutletsSettings,
  useUpdateSemosOutlet,
  type SemosOutlet,
  type SemosOutletFields,
  type SemosOutletsSettings,
  type SemosRedemption,
} from "../../api/hubSettingsScreens";
import { ApiError } from "../../api/client";
import { readPositifAmount } from "../../lib/enteredAmount";
import { SearchableList } from "../../ui/SearchableList";
import { buttonClass, SettingsFrame, cardClass, field as fieldClass, label as labelClass, subtleLink as subtleLinkClass, reason, useHubAdmin, useFocusAfter, useRefusal } from "./SettingsLayout";

// Semos outlets, after v1 `/hub_settings/semos_outlets`: the vouchers to hand
// over (honor, or cancel: the purchase is reversed and the stock restored), the
// catalogue of each pole, adding or editing an outlet, the last closed vouchers.
//
// Amounts. Every amount and label on this screen comes formatted by the server
// (`Semos.amount`, as v1). The form sends the amounts AS TYPED (« 1,5 ») and the
// server reads them with the project's one reader of typed amounts
// (`EnteredAmount`, through `Semos.cents_from_text`). The screen checks them
// first with its twin, `readPositifAmount`, so what the server would refuse
// (« 1,555 », « 1e9 », a word, zero) is refused on its field before the round
// trip. Every other rule (the upper bound, an activity needs an amount, the
// sale window in order) is the model's, and its message comes back on the
// faulty field.
//
// The description stays plain text, as in v1: the column stores it as typed.

const WHOLE = /^\d+$/;

const pluralVouchers = (n: number) => (n === 1 ? "1 bon" : `${n} bons`);

export function SemosOutlets() {
  const admin = useHubAdmin();
  const query = useSemosOutletsSettings(admin === true);
  const [announcement, setAnnouncement] = useState("");

  return (
    <SettingsFrame titre="Débouchés Semos" screen="debouches" admin={admin} query={query}>
      {(d) => (
        <>
          <p role="status" className="m-0 font-bold text-encre empty:sr-only">
            {announcement}
          </p>
          {!d.open && (
            <p className="m-0 rounded-xl bg-fond-vide px-3 py-2 text-sm text-encre-douce">
              Les Semos ne sont pas encore ouverts dans ce hub : tu peux préparer le catalogue, personne ne peut encore acheter.
            </p>
          )}
          <PendingVouchers vouchers={d.pending} announce={setAnnouncement} />
          <Catalogue settings={d} announce={setAnnouncement} />
          <AddOutlet settings={d} announce={setAnnouncement} />
          <ClosedVouchers vouchers={d.closed} />
        </>
      )}
    </SettingsFrame>
  );
}

function PendingVouchers({ vouchers, announce }: { vouchers: SemosRedemption[]; announce: (t: string) => void }) {
  // A voucher that leaves the list unmounts: the list, which stays, moves the
  // focus after the render that removed it (post-commit effect).
  const focusAfter = useFocusAfter();
  return (
    <section aria-labelledby="vouchers-pending" className="flex flex-col gap-3">
      <h2 id="vouchers-pending" tabIndex={-1} className="m-0 text-lg font-bold text-encre focus:outline-none">
        Bons à remettre <span className="font-normal text-texte-discret">({vouchers.length})</span>
      </h2>
      <p className="m-0 text-sm text-texte-discret">
        Le membre présente son code quand il vient chercher ce qu'il a acheté. Marque le bon remis une fois la chose donnée. Annuler un bon non remis rend ses
        Semos au membre et remet le stock.
      </p>
      {vouchers.length === 0 ? (
        <p className={`${cardClass} m-0 px-4 py-3 text-sm text-texte-discret`}>Aucun bon en attente.</p>
      ) : (
        <ul className="m-0 flex list-none flex-col gap-3 p-0">
          {vouchers.map((v, i) => (
            <PendingVoucher
              key={v.id}
              voucher={v}
              next={vouchers[i + 1] ?? vouchers[i - 1]}
              announce={announce}
              leave={(next) => focusAfter(() => (next && document.getElementById(`voucher-${next.id}-title`)) ?? document.getElementById("vouchers-pending"))}
            />
          ))}
        </ul>
      )}
    </section>
  );
}

function PendingVoucher({
  voucher,
  next,
  announce,
  leave,
}: {
  voucher: SemosRedemption;
  next?: SemosRedemption;
  announce: (t: string) => void;
  leave: (next?: SemosRedemption) => void;
}) {
  const honor = useHonorRedemption();
  const cancel = useCancelRedemption();
  const [confirming, setConfirming] = useState(false);
  const question = useRef<HTMLParagraphElement>(null);
  const prefix = `voucher-${voucher.id}`;
  const refusal = useRefusal(`${prefix}-error`);
  const focusAfter = useFocusAfter();
  const busy = honor.isPending || cancel.isPending;

  useEffect(() => {
    if (confirming) question.current?.focus();
  }, [confirming]);

  // The voucher leaves the list once read again (mutateAsync waits for it):
  // the focus goes to the next voucher, or to the section title.
  const afterLeaving = () => leave(next);

  const markHonored = () => {
    if (busy) return;
    refusal.set(null);
    announce("");
    honor.mutateAsync(voucher.id).then(
      () => {
        announce(`Bon ${voucher.code} marqué remis.`);
        afterLeaving();
      },
      (x) => refusal.set(`Pas marqué remis : ${reason(x, "réessaie.")}`),
    );
  };

  const confirmCancel = () => {
    if (busy) return;
    refusal.set(null);
    announce("");
    cancel.mutateAsync(voucher.id).then(
      () => {
        announce(`Bon ${voucher.code} annulé : ses Semos sont rendus.`);
        afterLeaving();
      },
      (x) => {
        setConfirming(false);
        refusal.set(`Pas annulé : ${reason(x, "réessaie.")}`);
      },
    );
  };

  return (
    <li aria-labelledby={`${prefix}-title`} className={`${cardClass} flex flex-col gap-2 px-4 py-3`}>
      <h3 id={`${prefix}-title`} tabIndex={-1} className="m-0 flex flex-wrap items-baseline gap-x-3 text-base font-bold text-encre focus:outline-none">
        <span className="font-mono tracking-widest">{voucher.code}</span>
        <span className="min-w-0 break-words font-normal text-encre">
          {voucher.quantity} × {voucher.title} · {voucher.pole}
        </span>
      </h3>
      <p className="m-0 text-sm text-texte-discret">
        {voucher.member} · {voucher.created_on} · <span className="font-bold tabular-nums text-encre">{voucher.amount_label}</span>
      </p>
      {confirming ? (
        <div className="flex flex-wrap items-center gap-3 rounded-xl bg-fond-vide p-3">
          <p ref={question} tabIndex={-1} className="m-0 basis-full text-sm font-bold text-encre focus:outline-none">
            {voucher.cancel_confirm}
          </p>
          <button
            type="button"
            onClick={confirmCancel}
            aria-disabled={busy || undefined}
            className={`${buttonClass} bg-encre text-white aria-disabled:opacity-60`}
          >
            {cancel.isPending ? "Annulation…" : "Annuler le bon"}
          </button>
          <button
            type="button"
            onClick={() => {
              setConfirming(false);
              focusAfter(`${prefix}-cancel`);
            }}
            className={subtleLinkClass}
          >
            Garder le bon
          </button>
        </div>
      ) : (
        <div className="flex flex-wrap items-center gap-3">
          <button
            type="button"
            onClick={markHonored}
            aria-disabled={busy || undefined}
            aria-label={`Marquer remis le bon ${voucher.code}`}
            className={`${buttonClass} bg-encre text-white aria-disabled:opacity-60`}
          >
            {honor.isPending ? "Envoi…" : "Remis"}
          </button>
          <button
            id={`${prefix}-cancel`}
            type="button"
            onClick={() => {
              refusal.set(null);
              setConfirming(true);
            }}
            aria-disabled={busy || undefined}
            aria-label={`Annuler le bon ${voucher.code}`}
            className={`${buttonClass} px-3 text-encre-douce hover:bg-survol-liste aria-disabled:opacity-60`}
          >
            Annuler le bon
          </button>
        </div>
      )}
      {refusal.message}
    </li>
  );
}

function Catalogue({ settings, announce }: { settings: SemosOutletsSettings; announce: (t: string) => void }) {
  const seed = useSeedSemosOutlets();
  const focusAfter = useFocusAfter();
  const refusal = useRefusal("outlets-seed-error");

  const seedRatified = () => {
    if (seed.isPending) return;
    refusal.set(null);
    announce("");
    seed.mutateAsync().then(
      (r) => {
        const n = r.semos_outlets.length;
        announce(
          n === 0
            ? "Le catalogue ratifié était déjà posé, ou le hub n'a ni pôle Pépinière-école ni pôle Academy."
            : n === 1
              ? "1 débouché posé, retiré de la vente : relis-le avant de l'ouvrir."
              : `${n} débouchés posés, retirés de la vente : relis-les avant de les ouvrir.`,
        );
        focusAfter("outlets-catalogue");
      },
      (x) => refusal.set(`Rien n'a été posé : ${reason(x, "réessaie.")}`),
    );
  };

  return (
    <section aria-labelledby="outlets-catalogue" className="flex flex-col gap-3">
      <h2 id="outlets-catalogue" tabIndex={-1} className="m-0 text-lg font-bold text-encre focus:outline-none">
        Le catalogue
      </h2>
      <p className="m-0 text-sm text-texte-discret">Un débouché déjà vendu ne se supprime pas : retire-le de la vente.</p>
      {settings.catalogue.length === 0 && (
        <div className={`${cardClass} flex flex-col gap-3 px-4 py-3`}>
          <p className="m-0 text-sm text-encre-douce">
            Aucun débouché pour l'instant. Tu peux poser le catalogue ratifié le 20 septembre 2026 (godet 1 Semos et fruitier formé 3 Semos, 30 plants par an ;
            excédents de fin de saison sans plafond ; journée de module 3 Semos, 3 places ; visite 2 Semos). Il arrive retiré de la vente : chaque pôle relit ses
            prix et ses stocks avant de l'ouvrir.
          </p>
          <div>
            <button
              type="button"
              onClick={seedRatified}
              aria-disabled={seed.isPending || undefined}
              className={`${buttonClass} border border-encre/10 text-prune hover:bg-survol-liste aria-disabled:opacity-60`}
            >
              {seed.isPending ? "Envoi…" : "Poser le catalogue ratifié"}
            </button>
          </div>
          {refusal.message}
        </div>
      )}
      {settings.catalogue.map(({ pole, outlets }) => (
        <section key={pole.id} aria-labelledby={`pole-${pole.id}-outlets`} className="flex flex-col gap-2">
          <h3 id={`pole-${pole.id}-outlets`} className="m-0 text-base font-bold text-encre">
            {pole.label}
          </h3>
          <ul className="m-0 flex list-none flex-col gap-3 p-0">
            {outlets.map((o) => (
              <OutletCard key={o.id} outlet={o} settings={settings} announce={announce} />
            ))}
          </ul>
        </section>
      ))}
    </section>
  );
}

function OutletCard({ outlet, settings, announce }: { outlet: SemosOutlet; settings: SemosOutletsSettings; announce: (t: string) => void }) {
  const update = useUpdateSemosOutlet();
  const [editing, setEditing] = useState(false);
  const prefix = `outlet-${outlet.id}`;
  const refusal = useRefusal(`${prefix}-error`);
  const focusAfter = useFocusAfter();

  useEffect(() => {
    if (editing) document.getElementById(`${prefix}-title-field`)?.focus();
  }, [editing, prefix]);

  const save = (fields: SemosOutletFields) => {
    announce("");
    update.mutate(
      { id: outlet.id, ...fields },
      {
        onSuccess: () => {
          setEditing(false);
          announce(`Débouché « ${fields.title} » enregistré.`);
          focusAfter(`${prefix}-edit`);
        },
        onError: (x) => refusal.set(`Pas enregistré : ${reason(x, "réessaie.")}`, faultyField(x, prefix)),
      },
    );
  };

  return (
    <li aria-labelledby={`${prefix}-title`} className={`${cardClass} flex flex-col gap-2 px-4 py-3`}>
      <div className="flex flex-wrap items-baseline gap-x-4 gap-y-1">
        <h4 id={`${prefix}-title`} tabIndex={-1} className="m-0 min-w-0 basis-full break-words text-base font-bold text-encre focus:outline-none sm:flex-1 sm:basis-auto">
          {outlet.title}
        </h4>
        <span className="font-bold tabular-nums text-encre">{outlet.price_label}</span>
        <span className={`rounded-full px-2 py-0.5 text-sm ${outlet.sale === "on_sale" ? "bg-tuile-pousse text-ton-succes" : "bg-encre/7 text-encre-douce"}`}>
          {outlet.sale_label}
        </span>
      </div>
      <p className="m-0 text-sm text-texte-discret">
        {outlet.cap_label} · {outlet.stock_label}
        {outlet.training_type && <> · Bon pour « {outlet.training_type} »</>}
      </p>
      {editing ? (
        <OutletForm
          prefix={prefix}
          settings={settings}
          start={fieldsOf(outlet)}
          submitLabel="Enregistrer"
          pending={update.isPending}
          send={(f) => save(f)}
          cancel={() => {
            refusal.set(null);
            setEditing(false);
            focusAfter(`${prefix}-edit`);
          }}
          refusal={refusal}
        />
      ) : (
        <div>
          <button
            id={`${prefix}-edit`}
            type="button"
            onClick={() => setEditing(true)}
            aria-label={`Modifier ${outlet.title}`}
            className={`${buttonClass} px-3 text-prune hover:bg-survol-liste`}
          >
            Modifier
          </button>
        </div>
      )}
      {!editing && refusal.message}
    </li>
  );
}

function AddOutlet({ settings, announce }: { settings: SemosOutletsSettings; announce: (t: string) => void }) {
  const create = useCreateSemosOutlet();
  const [open, setOpen] = useState(false);
  const [round, setRound] = useState(0);
  const refusal = useRefusal("outlet-new-error");
  const focusAfter = useFocusAfter();
  const [poleId, setPoleId] = useState(String(settings.poles[0]?.id ?? ""));

  useEffect(() => {
    if (open) document.getElementById("outlet-new-pole")?.focus();
  }, [open]);

  if (settings.poles.length === 0) {
    return <p className="m-0 text-sm text-texte-discret">Pose d'abord un pôle : chaque débouché appartient à un pôle.</p>;
  }

  const send = (fields: SemosOutletFields) => {
    announce("");
    create.mutateAsync({ pole_id: Number(poleId), ...fields }).then(
      (r) => {
        setOpen(false);
        setRound((n) => n + 1);
        announce(`Débouché « ${fields.title} » ajouté.`);
        // The new outlet is in the list read again: its title takes the focus,
        // after the render that shows it.
        focusAfter(`outlet-${r.semos_outlet.id}-title`);
      },
      (x) => refusal.set(`Pas ajouté : ${reason(x, "réessaie.")}`, faultyField(x, "outlet-new")),
    );
  };

  return (
    <section aria-labelledby="outlet-new-heading" className="flex flex-col gap-3">
      <h2 id="outlet-new-heading" className="m-0 text-lg font-bold text-encre">
        Ajouter un débouché
      </h2>
      {open ? (
        <div className={`${cardClass} flex flex-col gap-3 px-4 py-3`}>
          <div className="flex flex-col gap-1 sm:w-80">
            <label htmlFor="outlet-new-pole" className={labelClass}>
              Pôle
            </label>
            <select id="outlet-new-pole" value={poleId} onChange={(e) => setPoleId(e.target.value)} {...refusal.mark("outlet-new-pole")} className={fieldClass}>
              {settings.poles.map((p) => (
                <option key={p.id} value={p.id}>
                  {p.label}
                </option>
              ))}
            </select>
          </div>
          <OutletForm
            key={round}
            prefix="outlet-new"
            settings={settings}
            start={EMPTY}
            submitLabel="Ajouter"
            pending={create.isPending}
            send={send}
            cancel={() => {
              refusal.set(null);
              setOpen(false);
              focusAfter("outlet-new-open");
            }}
            refusal={refusal}
          />
        </div>
      ) : (
        <div>
          <button
            id="outlet-new-open"
            type="button"
            onClick={() => setOpen(true)}
            className={`${buttonClass} border border-encre/10 text-prune hover:bg-survol-liste`}
          >
            + Ajouter un débouché
          </button>
        </div>
      )}
    </section>
  );
}

const EMPTY: SemosOutletFields = {
  title: "",
  description: "",
  price: "",
  stock: "",
  member_yearly_cap: "",
  pole_wide_cap: false,
  available_from: "",
  available_until: "",
  training_type_id: "",
  promo_amount: "",
  active: true,
};

const fieldsOf = (o: SemosOutlet): SemosOutletFields => ({
  title: o.title,
  description: o.description,
  price: o.price_text,
  stock: o.stock === null ? "" : String(o.stock),
  member_yearly_cap: o.member_yearly_cap === null ? "" : String(o.member_yearly_cap),
  pole_wide_cap: o.pole_wide_cap,
  available_from: o.available_from ?? "",
  available_until: o.available_until ?? "",
  training_type_id: o.training_type_id === null ? "" : String(o.training_type_id),
  promo_amount: o.promo_amount_text ?? "",
  active: o.active,
});

// The server names the faulty field (`field` for a typed amount, `fields` for
// the model's refusals): the matching input takes the focus and the message.
const FIELD_IDS: Record<string, string> = {
  price: "price",
  price_cents: "price",
  promo_amount: "promo",
  promo_amount_cents: "promo",
  title: "title-field",
  stock: "stock",
  member_yearly_cap: "cap",
  available_until: "until",
  available_from: "from",
};

function faultyField(x: unknown, prefix: string): string | null {
  if (!(x instanceof ApiError)) return null;
  const error = (x.details as { error?: { field?: string; fields?: string[] } }).error;
  if (error?.fields?.includes("pole") && prefix === "outlet-new") return "outlet-new-pole";
  const name = [error?.field, ...(error?.fields ?? [])].find((f) => f && FIELD_IDS[f]);
  return name ? `${prefix}-${FIELD_IDS[name]}` : null;
}

function OutletForm({
  prefix,
  settings,
  start,
  submitLabel,
  pending,
  send,
  cancel,
  refusal,
}: {
  prefix: string;
  settings: SemosOutletsSettings;
  start: SemosOutletFields;
  submitLabel: string;
  pending: boolean;
  send: (f: SemosOutletFields) => void;
  cancel: () => void;
  refusal: ReturnType<typeof useRefusal>;
}) {
  const [f, setF] = useState(start);
  const id = (name: string) => `${prefix}-${name}`;
  const set = <K extends keyof SemosOutletFields>(key: K, value: SemosOutletFields[K], fieldId?: string) => {
    setF((v) => ({ ...v, [key]: value }));
    if (fieldId && refusal.faulty(id(fieldId))) refusal.set(null);
  };

  const submit = (e: FormEvent) => {
    e.preventDefault();
    if (pending) return;
    const title = f.title.trim();
    if (!title) return refusal.set("Débouché : à remplir.", id("title-field"));
    if (!f.price.trim()) return refusal.set("Prix en Semos : à remplir.", id("price"));
    if (readPositifAmount(f.price) === null)
      return refusal.set("Prix en Semos : un nombre plus grand que 0, comme 1,5, avec deux décimales au plus.", id("price"));
    if (f.stock.trim() && !WHOLE.test(f.stock.trim())) return refusal.set("Stock : un nombre entier, ou vide pour un stock libre.", id("stock"));
    if (f.member_yearly_cap.trim() && !WHOLE.test(f.member_yearly_cap.trim()))
      return refusal.set("Plafond par membre et par an : un nombre entier, ou vide pour aucun plafond.", id("cap"));
    if (f.promo_amount.trim() && readPositifAmount(f.promo_amount) === null)
      return refusal.set("Réduction en euros : un nombre plus grand que 0, comme 12,50, avec deux décimales au plus.", id("promo"));
    refusal.set(null);
    send({
      ...f,
      title,
      description: f.description.trim(),
      price: f.price.trim(),
      stock: f.stock.trim(),
      member_yearly_cap: f.member_yearly_cap.trim(),
      promo_amount: f.promo_amount.trim(),
    });
  };

  const text = (name: string, key: "price" | "stock" | "member_yearly_cap" | "promo_amount", label: string, mode: "decimal" | "numeric", hint?: string) => (
    <div className="flex flex-col gap-1">
      <label htmlFor={id(name)} className={labelClass}>
        {label}
      </label>
      <input
        id={id(name)}
        type="text"
        inputMode={mode}
        autoComplete="off"
        value={f[key]}
        aria-required={key === "price" || undefined}
        onChange={(e) => set(key, e.target.value, name)}
        {...refusal.mark(id(name))}
        aria-describedby={refusal.faulty(id(name)) ? `${prefix}-error` : hint ? id(`${name}-hint`) : undefined}
        className={`${fieldClass} tabular-nums`}
      />
      {hint && (
        <span id={id(`${name}-hint`)} className="text-sm text-texte-discret">
          {hint}
        </span>
      )}
    </div>
  );

  const trainingOptions = [{ valeur: "", libelle: "Aucune (pas de code promo)" }, ...settings.training_types.map((t) => ({ valeur: String(t.id), libelle: t.name }))];

  return (
    <form onSubmit={submit} noValidate aria-label={start.title ? `Modifier ${start.title}` : "Nouveau débouché"} className="grid gap-3 sm:grid-cols-2">
      <div className="flex flex-col gap-1 sm:col-span-2">
        <label htmlFor={id("title-field")} className={labelClass}>
          Débouché
        </label>
        <input
          id={id("title-field")}
          value={f.title}
          maxLength={120}
          aria-required="true"
          onChange={(e) => set("title", e.target.value, "title-field")}
          {...refusal.mark(id("title-field"))}
          className={fieldClass}
        />
      </div>
      <div className="flex flex-col gap-1 sm:col-span-2">
        <label htmlFor={id("description")} className={labelClass}>
          Description (visible des membres)
        </label>
        <textarea id={id("description")} value={f.description} rows={2} onChange={(e) => set("description", e.target.value)} className={`${fieldClass} py-2`} />
      </div>
      {text("price", "price", "Prix en Semos", "decimal")}
      {text("stock", "stock", "Stock (nombre de bons)", "numeric", "Vide : sans limite.")}
      {text("cap", "member_yearly_cap", "Plafond par membre et par an", "numeric", "Vide : sans limite.")}
      <label className="flex min-h-11 items-center gap-2 self-end text-[15px] text-encre">
        <input type="checkbox" checked={f.pole_wide_cap} onChange={(e) => set("pole_wide_cap", e.target.checked)} className="h-4 w-4 flex-none" />
        Plafond commun aux débouchés du pôle qui le partagent
      </label>
      <div className="flex flex-col gap-1">
        <label htmlFor={id("from")} className={labelClass}>
          En vente à partir du
        </label>
        <input
          id={id("from")}
          type="date"
          value={f.available_from}
          onChange={(e) => set("available_from", e.target.value, "from")}
          {...refusal.mark(id("from"))}
          className={fieldClass}
        />
      </div>
      <div className="flex flex-col gap-1">
        <label htmlFor={id("until")} className={labelClass}>
          En vente jusqu'au
        </label>
        <input
          id={id("until")}
          type="date"
          value={f.available_until}
          onChange={(e) => set("available_until", e.target.value, "until")}
          {...refusal.mark(id("until"))}
          className={fieldClass}
        />
      </div>
      <div className="flex flex-col gap-1">
        <span className={labelClass} aria-hidden="true">
          Bon pour une activité (code promo)
        </span>
        <SearchableList
          etiquette="Bon pour une activité (code promo)"
          options={trainingOptions}
          valeur={f.training_type_id}
          onChoose={(v) => set("training_type_id", v)}
          testId={id("training-type")}
        />
      </div>
      {text("promo", "promo_amount", "Réduction en euros", "decimal")}
      <p className="m-0 text-sm text-texte-discret sm:col-span-2">
        Avec une activité et un montant, chaque bon acheté crée un code promo à usage unique, valable sur toute session de cette activité.
      </p>
      <label className="flex min-h-11 items-center gap-2 text-[15px] text-encre sm:col-span-2">
        <input type="checkbox" checked={f.active} onChange={(e) => set("active", e.target.checked)} className="h-4 w-4 flex-none" />
        En vente
      </label>
      <div className="flex flex-wrap items-center gap-3 sm:col-span-2">
        <button type="submit" aria-disabled={pending || undefined} className={`${buttonClass} bg-encre text-white aria-disabled:opacity-60`}>
          {pending ? "Envoi…" : submitLabel}
        </button>
        <button type="button" onClick={cancel} className={subtleLinkClass}>
          Annuler
        </button>
      </div>
      <div className="sm:col-span-2">{refusal.message}</div>
    </form>
  );
}

function ClosedVouchers({ vouchers }: { vouchers: SemosRedemption[] }) {
  if (vouchers.length === 0) return null;
  return (
    <section aria-labelledby="vouchers-closed" className="flex flex-col gap-3">
      <h2 id="vouchers-closed" className="m-0 text-lg font-bold text-encre">
        Derniers bons remis ou annulés <span className="font-normal text-texte-discret">({pluralVouchers(vouchers.length)})</span>
      </h2>
      <ul className={`${cardClass} m-0 flex list-none flex-col divide-y divide-encre/7 p-0`}>
        {vouchers.map((v) => (
          <li key={v.id} className="flex flex-wrap items-baseline gap-x-4 gap-y-1 px-4 py-2 text-sm text-encre-douce">
            <span className="font-mono tracking-widest">{v.code}</span>
            <span className="min-w-0 basis-full break-words sm:flex-1 sm:basis-auto">
              {v.quantity} × {v.title} · {v.member}
            </span>
            <span>{v.closed_label}</span>
          </li>
        ))}
      </ul>
    </section>
  );
}
