import { useRef, useState, type FormEvent } from "react";
import { Link } from "react-router";
import { ApiError } from "../../../api/client";
import {
  useCancelVoucher,
  useCancelCommand,
  useGiftVouchers,
  useSaveDiscount,
  useSaveType,
  useSendVoucher,
  useResendVoucher,
  useInvoiceCommand,
  useDeleteType,
  type Voucher,
  type GiftVouchers as Data,
  type FieldsType,
  type Command,
  type VoucherType,
} from "../../../api/academyGiftVouchers";
import { ConfirmationOnline } from "../../../ui/InlineConfirmation";
import { SearchableList } from "../../../ui/SearchableList";
import { button as buttonClass, createButton as createButtonClass, AcademyFrame, card as cardClass, focus, useLens } from "../AcademyLayout";

// Academy › Réglages › Bons-cadeaux (2026-12-09, Michael) : ce qu'on vend (les
// types de bon, une place à une activité d'un type d'activité, en simple ou en
// duo), le lien de la page publique d'achat à partager, et les bons vendus,
// leur état, à qui ils sont partis et combien de places ont servi. Un bon payé
// dont l'envoi est programmé peut partir tout de suite ; un bon valable peut être renvoyé ; un bon sans place
// utilisée peut s'annuler.
//
// 2026-12-15 : l'offre entreprises. Le lien de la page de commande en nombre,
// le palier de remise sur quantité et les commandes : leur facture (émise
// d'office, relançable quand quelque chose la bloquait) et leur état. Les bons
// d'une commande partent ensemble à la personne de contact au paiement.

const fieldClass = `min-h-11 w-full rounded-xl border border-filet-champ bg-white px-3 text-[15px] text-encre ${focus}`;
const labelClass = "text-sm font-bold text-encre";

const euros = (cents: number) =>
  new Intl.NumberFormat("fr-BE", { style: "currency", currency: "EUR", minimumFractionDigits: cents % 100 === 0 ? 0 : 2 }).format(cents / 100);
const day = (iso: string | null) => (iso ? new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "short", year: "numeric" }).format(new Date(iso)) : "");
const moment = (iso: string) =>
  new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "short", hour: "2-digit", minute: "2-digit" }).format(new Date(iso));

const TINTS: Record<string, string> = {
  pending: "bg-encre/7 text-encre-douce ring-encre/10",
  scheduled: "bg-tuile-lavande text-encre-douce ring-prune/20",
  valid: "bg-tuile-pousse text-ton-succes ring-ton-succes/20",
  used: "bg-tuile-pousse text-ton-succes ring-ton-succes/20",
  expired: "bg-encre/7 text-texte-discret ring-encre/10",
  cancelled: "bg-encre/7 text-texte-discret ring-encre/10",
};

const errorMessage = (e: unknown) => {
  if (e instanceof ApiError) {
    const error = (e.details as { error?: { messages?: string[] } }).error;
    if (error?.messages?.length) return error.messages.join(" ");
    if (e.code === "gift_voucher_kind_in_use") return "Ce type de bon a déjà été vendu : désactive-le plutôt que de le supprimer.";
    if (e.code === "gift_voucher_used") return "Une place de ce bon a déjà servi : il ne peut plus être annulé.";
    if (e.code === "gift_voucher_not_resendable") return "Ce bon ne peut pas être renvoyé : il n'est pas ou plus valable.";
    if (e.code === "gift_voucher_order_paid") return "Cette commande est payée et ses bons sont partis : elle ne peut plus être annulée.";
    if (e.code === "gift_voucher_order_cancelled") return "Cette commande est annulée.";
  }
  return "L'enregistrement a échoué. Réessaie.";
};

export function GiftVouchers() {
  const lens = useLens();
  const query = useGiftVouchers(lens === true);
  const [announcement, setAnnouncement] = useState("");

  return (
    <AcademyFrame
      section="Réglages"
      tab="settings"
      subtab="gift_vouchers"
      lens={lens}
      query={query}
      actions={(d) => (d.public_link ? <PublicLink url={d.public_link} announce={setAnnouncement} /> : null)}
    >
      {(d) => (
        <>
          <p role="status" className="m-0 font-bold text-encre empty:sr-only">
            {announcement}
          </p>
          <Totals d={d} />
          <Types d={d} announce={setAnnouncement} />
          <Companies d={d} announce={setAnnouncement} />
          <Sold d={d} announce={setAnnouncement} />
        </>
      )}
    </AcademyFrame>
  );
}

function PublicLink({ url, announce }: { url: string; announce: (t: string) => void }) {
  const copy = () => {
    void navigator.clipboard?.writeText(url).then(
      () => announce("Lien de la page d'achat copié."),
      () => announce(url),
    );
  };
  return (
    <span className="flex flex-wrap items-center gap-2">
      <a href={url} target="_blank" rel="noreferrer" className={`${buttonClass} bg-white text-encre ring-1 ring-inset ring-filet-champ`} data-testid="voir-page-achat">
        Voir la page d'achat
      </a>
      <button type="button" onClick={copy} className={`${buttonClass} bg-encre text-white`} data-testid="copier-lien">
        Copier le lien
      </button>
    </span>
  );
}

function Totals({ d }: { d: Data }) {
  const t = d.totals;
  const checkboxes = [
    { label: "Bons vendus", value: String(t.sold) },
    { label: "Encaissé", value: euros(t.amount_cents) },
    { label: "Places offertes", value: String(t.places) },
    { label: "Places utilisées", value: String(t.used_seats) },
  ];
  return (
    <dl className="m-0 grid grid-cols-2 gap-3 sm:grid-cols-4" data-testid="totaux">
      {checkboxes.map((c) => (
        <div key={c.label} className={`${cardClass} px-5 py-4`}>
          <dt className="text-sm text-texte-discret">{c.label}</dt>
          <dd className="m-0 mt-1 text-2xl font-black tabular-nums text-encre">{c.value}</dd>
        </div>
      ))}
    </dl>
  );
}

// ── Les types de bon ────────────────────────────────────────────────────────

function Types({ d, announce }: { d: Data; announce: (t: string) => void }) {
  const [editing, setEditing] = useState<number | "nouveau" | null>(null);
  const opener = useRef<HTMLButtonElement | null>(null);
  const close = () => {
    setEditing(null);
    opener.current?.focus();
  };

  return (
    <section aria-labelledby="bons-en-vente" className="flex flex-col gap-3">
      <div className="flex flex-wrap items-center justify-between gap-3">
        <h2 id="bons-en-vente" className="m-0 text-lg font-bold text-encre">
          Les bons en vente
        </h2>
        {editing !== "nouveau" && (
          <button
            type="button"
            className={createButtonClass}
            data-testid="nouveau-type"
            onClick={(e) => {
              opener.current = e.currentTarget;
              setEditing("nouveau");
            }}
          >
            Nouveau type de bon
          </button>
        )}
      </div>
      {editing === "nouveau" && <FormType d={d} onFinished={(t) => { announce(t); close(); }} onCancel={close} />}
      {d.types.length === 0 && editing !== "nouveau" ? (
        <p className="m-0 rounded-xl border border-dashed border-filet-champ px-4 py-6 text-center text-encre-douce" data-testid="types-vide">
          Aucun bon en vente. Crée un type de bon, par exemple une place à une Semisto Experience au choix.
        </p>
      ) : (
        <ul className={`${cardClass} m-0 list-none divide-y divide-encre/5 overflow-hidden p-0`} data-testid="types">
          {d.types.map((t) =>
            editing === t.id ? (
              <li key={t.id} className="p-5">
                <FormType d={d} type={t} onFinished={(text) => { announce(text); close(); }} onCancel={close} />
              </li>
            ) : (
              <RowType key={t.id} t={t} announce={announce} onEdit={(el) => { opener.current = el; setEditing(t.id); }} />
            ),
          )}
        </ul>
      )}
    </section>
  );
}

function RowType({ t, announce, onEdit }: { t: VoucherType; announce: (t: string) => void; onEdit: (el: HTMLButtonElement) => void }) {
  const remove = useDeleteType();
  const [confirmed, setConfirmed] = useState(false);
  const [error, setError] = useState("");
  const button2 = useRef<HTMLButtonElement>(null);
  return (
    <li className="flex flex-wrap items-center gap-x-4 gap-y-2 px-5 py-3.5" data-testid="type">
      <span className="min-w-0 flex-1 basis-60">
        <span className="flex flex-wrap items-center gap-2">
          <span className={`font-bold ${t.active ? "text-encre" : "text-texte-discret"}`}>{t.name}</span>
          {t.duo && <span className="rounded-full bg-tuile-pousse px-2 py-0.5 text-xs font-semibold text-ton-succes ring-1 ring-inset ring-ton-succes/20">Duo possible</span>}
          {!t.active && <span className="rounded-full bg-encre/7 px-2 py-0.5 text-xs font-semibold text-encre-douce ring-1 ring-inset ring-encre/10">Pas en vente</span>}
        </span>
        <span className="mt-0.5 block text-sm text-encre-douce">
          Valable pour toute activité « {t.activity_type} » · TVA {t.vat_rate} %
        </span>
      </span>
      <span className="text-lg font-black tabular-nums text-encre">
        {euros(t.price_cents)} <span className="text-sm font-normal text-texte-discret">la place</span>
        {t.duo && t.duo_price_cents != null && (
          <span className="block text-right text-sm font-semibold text-ton-succes">
            {euros(t.duo_price_cents)} <span className="font-normal text-texte-discret">le duo</span>
          </span>
        )}
      </span>
      <span className="flex items-center gap-2">
        <button type="button" className={`${buttonClass} bg-white text-encre ring-1 ring-inset ring-filet-champ`} onClick={(e) => onEdit(e.currentTarget)}>
          Modifier <span className="sr-only">{t.name}</span>
        </button>
        <button ref={button2} type="button" className={`${buttonClass} text-alerte`} onClick={() => setConfirmed(true)}>
          Supprimer <span className="sr-only">{t.name}</span>
        </button>
      </span>
      {confirmed && (
        <div className="basis-full">
          <ConfirmationOnline
            text={`Supprimer le bon « ${t.name} » ?`}
            label="Supprimer"
            danger
            sending={remove.isPending}
            onConfirm={() =>
              remove.mutate(t.id, {
                onSuccess: () => announce(`Bon « ${t.name} » supprimé.`),
                onError: (e) => {
                  setError(errorMessage(e));
                  setConfirmed(false);
                },
              })
            }
            onCancel={() => {
              setConfirmed(false);
              button2.current?.focus();
            }}
          />
        </div>
      )}
      {error && (
        <p role="alert" className="m-0 basis-full text-sm font-bold text-alerte">
          {error}
        </p>
      )}
    </li>
  );
}

function FormType({ d, type, onFinished, onCancel }: { d: Data; type?: VoucherType; onFinished: (t: string) => void; onCancel: () => void }) {
  const save = useSaveType();
  const [fields, setFields] = useState<FieldsType>({
    name: type?.name ?? "",
    description: type?.description ?? "",
    training_type_id: type ? String(type.activity_type_id) : "",
    price_euros: type ? String(type.price_cents / 100).replace(".", ",") : "",
    duo_price_euros: type?.duo_price_cents != null ? String(type.duo_price_cents / 100).replace(".", ",") : "",
    vat_rate: type?.vat_rate ?? (d.vat_rate.includes("21") ? "21" : (d.vat_rate[0] ?? "")),
    duo: type?.duo ?? true,
    active: type?.active ?? true,
  });
  const [error, setError] = useState("");
  const set = <K extends keyof FieldsType>(key: K, value: FieldsType[K]) => setFields((c) => ({ ...c, [key]: value }));

  const send = (e: FormEvent) => {
    e.preventDefault();
    setError("");
    if (!fields.training_type_id) {
      setError("Choisis le type d'activité pour lequel le bon vaut une place.");
      return;
    }
    save.mutate(
      {
        id: type?.id,
        fields: { ...fields, price_euros: fields.price_euros.replace(",", "."), duo_price_euros: fields.duo ? fields.duo_price_euros.replace(",", ".") : "" },
      },
      {
        onSuccess: () => onFinished(type ? `Bon « ${fields.name} » enregistré.` : `Bon « ${fields.name} » créé.`),
        onError: (er) => setError(errorMessage(er)),
      },
    );
  };

  const options = [{ value: "", label: "Choisir un type d'activité" }, ...d.activity_types.map((t) => ({ value: String(t.id), label: t.name }))];

  return (
    <form onSubmit={send} className={type ? "flex flex-col gap-4" : `${cardClass} flex flex-col gap-4 p-5`} data-testid="formulaire-type" aria-label={type ? `Modifier le bon ${type.name}` : "Nouveau type de bon"}>
      <div className="grid gap-4 sm:grid-cols-2">
        <label className="flex flex-col gap-1">
          <span className={labelClass}>Nom du bon</span>
          <input className={fieldClass} required maxLength={120} value={fields.name} onChange={(e) => set("name", e.target.value)} placeholder="Semisto Experience" />
        </label>
        <div className="flex flex-col gap-1">
          <SearchableList
            label="Valable pour le type d'activité"
            visibleLabel={labelClass}
            options={options}
            value={fields.training_type_id}
            onChoose={(v) => set("training_type_id", v)}
            testId="choix-type-activite"
          />
        </div>
        <label className="flex flex-col gap-1">
          <span className={labelClass}>Prix d'une place, TVA comprise (€)</span>
          <input className={fieldClass} required inputMode="decimal" value={fields.price_euros} onChange={(e) => set("price_euros", e.target.value)} placeholder="50" />
        </label>
        <label className="flex flex-col gap-1">
          <span className={labelClass}>TVA de la vente (%)</span>
          <select className={fieldClass} value={fields.vat_rate} onChange={(e) => set("vat_rate", e.target.value)}>
            {d.vat_rate.map((t) => (
              <option key={t} value={t}>
                {t}
              </option>
            ))}
          </select>
        </label>
      </div>
      <label className="flex flex-col gap-1">
        <span className={labelClass}>Description sur la page d'achat</span>
        <textarea className={`${fieldClass} min-h-20 py-2`} maxLength={600} value={fields.description} onChange={(e) => set("description", e.target.value)} placeholder="Une journée au choix dans notre jardin-forêt à Naninne (Namur)." />
      </label>
      <div className="flex flex-wrap gap-x-6 gap-y-2">
        <label className="inline-flex min-h-11 items-center gap-2 text-[15px] text-encre">
          <input type="checkbox" className="h-5 w-5" checked={fields.duo} onChange={(e) => set("duo", e.target.checked)} />
          Proposer aussi le duo (deux places)
        </label>
        {fields.duo && (
          <label className="flex flex-col gap-1">
            <span className={labelClass}>Prix du duo, deux places, TVA comprise (€)</span>
            <input className={`${fieldClass} w-40`} required inputMode="decimal" value={fields.duo_price_euros} onChange={(e) => set("duo_price_euros", e.target.value)} placeholder="90" data-testid="prix-duo" />
          </label>
        )}
        <label className="inline-flex min-h-11 items-center gap-2 text-[15px] text-encre">
          <input type="checkbox" className="h-5 w-5" checked={fields.active} onChange={(e) => set("active", e.target.checked)} />
          En vente sur la page d'achat
        </label>
      </div>
      {error && (
        <p role="alert" className="m-0 text-sm font-bold text-alerte">
          {error}
        </p>
      )}
      <div className="flex flex-wrap justify-end gap-2">
        <button type="button" onClick={onCancel} className={`${buttonClass} text-encre`}>
          Annuler
        </button>
        <button type="submit" aria-disabled={save.isPending} className={`${buttonClass} bg-encre text-white`}>
          {type ? "Enregistrer" : "Créer le bon"}
        </button>
      </div>
    </form>
  );
}

// ── L'offre entreprises ─────────────────────────────────────────────────────

const COMMAND_TINTS: Record<string, string> = {
  ordered: "bg-tuile-lavande text-encre-douce ring-prune/20",
  invoiced: "bg-tuile-lavande text-encre-douce ring-prune/20",
  paid: "bg-tuile-pousse text-ton-succes ring-ton-succes/20",
  cancelled: "bg-encre/7 text-texte-discret ring-encre/10",
};

function Companies({ d, announce }: { d: Data; announce: (t: string) => void }) {
  const copy = () => {
    if (!d.companies_link) return;
    const url = d.companies_link;
    void navigator.clipboard?.writeText(url).then(
      () => announce("Lien de la page entreprises copié."),
      () => announce(url),
    );
  };
  return (
    <section aria-labelledby="offre-entreprises" className="flex flex-col gap-3" data-testid="entreprises">
      <div className="flex flex-wrap items-center justify-between gap-3">
        <h2 id="offre-entreprises" className="m-0 text-lg font-bold text-encre">
          L'offre entreprises
        </h2>
        {d.companies_link && (
          <span className="flex flex-wrap items-center gap-2">
            <a href={d.companies_link} target="_blank" rel="noreferrer" className={`${buttonClass} bg-white text-encre ring-1 ring-inset ring-filet-champ`} data-testid="voir-page-entreprises">
              Voir la page entreprises
            </a>
            <button type="button" onClick={copy} className={`${buttonClass} bg-encre text-white`} data-testid="copier-lien-entreprises">
              Copier le lien
            </button>
          </span>
        )}
      </div>
      <p className="m-0 text-encre-douce">
        Une entreprise commande des bons en nombre. La facture part tout de suite, et les bons partent ensemble à sa personne de contact dès que la facture est payée.
      </p>
      <DiscountForm d={d} announce={announce} />
      {d.orders.length === 0 ? (
        <p className="m-0 rounded-xl border border-dashed border-filet-champ px-4 py-6 text-center text-encre-douce" data-testid="commandes-vide">
          Aucune commande d'entreprise pour l'instant.
        </p>
      ) : (
        <div className={`${cardClass} overflow-x-auto`}>
          <table className="w-full min-w-[56rem] border-collapse text-left text-sm" data-testid="commandes">
            <thead className="text-xs uppercase tracking-wide text-texte-discret">
              <tr className="border-b border-encre/10">
                <th scope="col" className="px-4 py-3 font-semibold">Commandée le</th>
                <th scope="col" className="px-4 py-3 font-semibold">Entreprise</th>
                <th scope="col" className="px-4 py-3 font-semibold">Bons</th>
                <th scope="col" className="px-4 py-3 text-right font-semibold">Montant</th>
                <th scope="col" className="px-4 py-3 font-semibold">Facture</th>
                <th scope="col" className="px-4 py-3 font-semibold">État</th>
                <th scope="col" className="px-4 py-3"><span className="sr-only">Gestes</span></th>
              </tr>
            </thead>
            <tbody className="divide-y divide-encre/5">
              {d.orders.map((c) => (
                <CommandRow key={c.id} c={c} announce={announce} />
              ))}
            </tbody>
          </table>
        </div>
      )}
    </section>
  );
}

function DiscountForm({ d, announce }: { d: Data; announce: (t: string) => void }) {
  const save = useSaveDiscount();
  const [threshold, setThreshold] = useState(d.discount.threshold != null ? String(d.discount.threshold) : "");
  const [percentage, setPercentage] = useState(String(d.discount.percentage || ""));
  const [error, setError] = useState("");
  const send = (e: FormEvent) => {
    e.preventDefault();
    setError("");
    save.mutate(
      { discount_threshold: threshold.trim(), discount_percent: percentage.trim() || "0" },
      {
        onSuccess: () =>
          announce(threshold.trim() && Number(percentage) > 0 ? `Remise de ${percentage} % dès ${threshold} bons enregistrée.` : "Plus de remise sur quantité."),
        onError: (er) => setError(errorMessage(er)),
      },
    );
  };
  return (
    <form onSubmit={send} className={`${cardClass} flex flex-wrap items-end gap-4 p-5`} data-testid="formulaire-remise" aria-label="Remise sur quantité">
      <span className="basis-full text-sm font-bold text-encre">Remise sur quantité</span>
      <label className="flex flex-col gap-1">
        <span className={labelClass}>Dès (bons)</span>
        <input className={`${fieldClass} w-28`} inputMode="numeric" value={threshold} onChange={(e) => setThreshold(e.target.value)} placeholder="10" data-testid="remise-seuil" />
      </label>
      <label className="flex flex-col gap-1">
        <span className={labelClass}>Remise (%)</span>
        <input className={`${fieldClass} w-28`} inputMode="numeric" value={percentage} onChange={(e) => setPercentage(e.target.value)} placeholder="10" data-testid="remise-pourcentage" />
      </label>
      <button type="submit" aria-disabled={save.isPending} className={`${buttonClass} bg-encre text-white`}>
        Enregistrer
      </button>
      <span className="text-sm text-texte-discret">Laisse « Dès » vide pour ne pas faire de remise. La remise est figée sur chaque commande.</span>
      {error && (
        <p role="alert" className="m-0 basis-full text-sm font-bold text-alerte">
          {error}
        </p>
      )}
    </form>
  );
}

function CommandRow({ c, announce }: { c: Command; announce: (t: string) => void }) {
  const invoice = useInvoiceCommand();
  const cancel = useCancelCommand();
  const [confirmed, setConfirmed] = useState(false);
  const [error, setError] = useState("");
  const cancelAction = useRef<HTMLButtonElement>(null);
  const open = c.state === "ordered" || c.state === "invoiced";
  const toIssue = c.state === "ordered" || (c.state === "invoiced" && c.invoice && !c.invoice.sent);

  return (
    <tr className="align-top" data-testid="commande">
      <td className="whitespace-nowrap px-4 py-3 tabular-nums text-encre-douce">{day(c.ordered_on)}</td>
      <td className="px-4 py-3">
        <span className="flex items-center gap-2">
          {c.logo && <img src={c.logo} alt="" className="h-6 max-w-16 object-contain" />}
          <span className="font-bold text-encre">{c.company}</span>
        </span>
        <span className="block text-xs text-texte-discret">{c.contact}</span>
        <span className="block break-all text-xs text-texte-discret">{c.contact_email}</span>
      </td>
      <td className="px-4 py-3">
        {c.rows.map((l) => (
          <span key={`${l.type}-${l.places}`} className="block text-encre">
            {l.quantity} × {l.type}
            {l.places === 2 ? " (duo)" : ""}
          </span>
        ))}
      </td>
      <td className="whitespace-nowrap px-4 py-3 text-right tabular-nums text-encre">
        {euros(c.amount_cents)}
        {c.discount_percent > 0 && <span className="block text-xs text-ton-succes">remise {c.discount_percent} %</span>}
      </td>
      <td className="px-4 py-3">
        {c.invoice?.number ? (
          <Link to={`/administration/invoices?record=${c.invoice.id}`} className="font-semibold text-encre underline">
            Facture {c.invoice.number}
          </Link>
        ) : (
          <span className="text-encre-douce">{c.invoice ? "Brouillon" : "Pas encore émise"}</span>
        )}
        {c.invoice?.number && !c.invoice.sent && <span className="block text-xs text-texte-discret">pas encore envoyée</span>}
        {c.invoice_error && (
          <span className="mt-1 block max-w-64 text-xs font-semibold text-alerte" data-testid="erreur-facture">
            {c.invoice_error}
          </span>
        )}
      </td>
      <td className="px-4 py-3">
        <span className={`inline-block whitespace-nowrap rounded-full px-2 py-0.5 text-xs font-semibold ring-1 ring-inset ${COMMAND_TINTS[c.state] ?? COMMAND_TINTS.ordered}`} data-testid="commande-etat">
          {c.state_label}
        </span>
        {c.paid_on && <span className="mt-1 block text-xs text-texte-discret">le {day(c.paid_on)}</span>}
      </td>
      <td className="px-4 py-3 text-right">
        <span className="flex flex-col items-end gap-1">
          <a href={c.tracked_link} target="_blank" rel="noreferrer" className={`${buttonClass} min-h-9 bg-white px-3 text-sm text-encre ring-1 ring-inset ring-filet-champ`}>
            Page de suivi
          </a>
          {toIssue && (
            <button
              type="button"
              className={`${buttonClass} min-h-9 bg-white px-3 text-sm text-encre ring-1 ring-inset ring-filet-champ`}
              aria-disabled={invoice.isPending}
              onClick={() =>
                invoice.mutate(c.id, {
                  onSuccess: () => announce(`Facture de ${c.company} relancée.`),
                  onError: (e) => setError(errorMessage(e)),
                })
              }
              data-testid="emettre-facture"
            >
              {c.state === "ordered" ? "Émettre la facture" : "Envoyer la facture"}
            </button>
          )}
          {open && !confirmed && (
            <button ref={cancelAction} type="button" className={`${buttonClass} min-h-9 px-3 text-sm text-alerte`} onClick={() => setConfirmed(true)}>
              Annuler la commande
            </button>
          )}
          {confirmed && (
            <ConfirmationOnline
              text={`Annuler la commande de ${c.company} ? Ses bons sont annulés. Une facture déjà émise se crédite dans Administratif.`}
              label="Annuler la commande"
              backLabel="Garder"
              danger
              sending={cancel.isPending}
              onConfirm={() =>
                cancel.mutate(c.id, {
                  onSuccess: () => announce(`Commande de ${c.company} annulée.`),
                  onError: (e) => setError(errorMessage(e)),
                  onSettled: () => setConfirmed(false),
                })
              }
              onCancel={() => {
                setConfirmed(false);
                cancelAction.current?.focus();
              }}
            />
          )}
          {error && (
            <span role="alert" className="text-xs font-bold text-alerte">
              {error}
            </span>
          )}
        </span>
      </td>
    </tr>
  );
}

// ── Les bons vendus ─────────────────────────────────────────────────────────

function Sold({ d, announce }: { d: Data; announce: (t: string) => void }) {
  return (
    <section aria-labelledby="bons-vendus" className="flex flex-col gap-3">
      <h2 id="bons-vendus" className="m-0 text-lg font-bold text-encre">
        Les bons vendus
      </h2>
      {d.vouchers.length === 0 ? (
        <p className="m-0 rounded-xl border border-dashed border-filet-champ px-4 py-6 text-center text-encre-douce" data-testid="bons-vide">
          Aucun bon vendu pour l'instant. Partage le lien de la page d'achat sur le site, la newsletter ou les réseaux.
        </p>
      ) : (
        <div className={`${cardClass} md:overflow-x-auto`}>
          {/* On a phone, each voucher is a card: the table would hide its state and its gestures off screen. */}
          <table className="w-full border-collapse max-md:block md:min-w-[68rem] text-left text-sm" data-testid="bons">
            <thead className="max-md:hidden text-xs uppercase tracking-wide text-texte-discret">
              <tr className="border-b border-encre/10">
                <th scope="col" className="px-4 py-3 font-semibold">Acheté le</th>
                <th scope="col" className="px-4 py-3 font-semibold">Bon</th>
                <th scope="col" className="px-4 py-3 font-semibold">Offert par</th>
                <th scope="col" className="px-4 py-3 font-semibold">Pour</th>
                <th scope="col" className="px-4 py-3 text-right font-semibold">Places</th>
                <th scope="col" className="px-4 py-3 text-right font-semibold">Montant</th>
                <th scope="col" className="px-4 py-3 font-semibold">État</th>
                <th scope="col" className="px-4 py-3"><span className="sr-only">Gestes</span></th>
              </tr>
            </thead>
            <tbody className="max-md:block divide-y divide-encre/5">
              {d.vouchers.map((b) => (
                <VoucherRow key={b.id} b={b} announce={announce} />
              ))}
            </tbody>
          </table>
        </div>
      )}
    </section>
  );
}

// The column's name, on a phone, where the table's header is hidden.
function MobileLabel({ children }: { children: string }) {
  return <span className="block text-xs font-semibold text-texte-discret md:hidden">{children}</span>;
}

function VoucherRow({ b, announce }: { b: Voucher; announce: (t: string) => void }) {
  const send = useSendVoucher();
  const resend = useResendVoucher();
  const cancel = useCancelVoucher();
  const [confirmed, setConfirmed] = useState(false);
  const [resending, setResending] = useState(false);
  const [error, setError] = useState("");
  const cancelAction = useRef<HTMLButtonElement>(null);
  const resendAction = useRef<HTMLButtonElement>(null);
  // Les bons d'une commande entreprise partent ensemble, pas un par un.
  const resendable = b.state === "valid" && !b.order_id;
  const toBuyer = b.sending === "buyer" || !b.beneficiary_email;
  // Un bon d'entreprise en attente s'annule avec sa commande, pas seul.
  const cancellable = (b.state === "pending" || b.state === "scheduled" || b.state === "valid") && b.used_seats === 0 && !(b.order_id && b.state === "pending");

  const detailState =
    b.state === "scheduled" && b.sending_on
      ? `part le ${moment(b.sending_on)}`
      : b.state === "valid" && b.expires_on
        ? `jusqu'au ${day(b.expires_on)}`
        : b.state === "expired" && b.expires_on
          ? `le ${day(b.expires_on)}`
          : null;

  return (
    <tr className="align-top max-md:grid max-md:grid-cols-2 max-md:gap-x-4 max-md:gap-y-3 max-md:p-5" data-testid="bon">
      <td className="whitespace-nowrap px-4 py-3 tabular-nums text-encre-douce max-md:order-3 max-md:p-0">
        <MobileLabel>Acheté le</MobileLabel>
        {day(b.bought_on)}
      </td>
      <td className="px-4 py-3 max-md:order-1 max-md:col-span-2 max-md:p-0">
        <span className="block font-bold text-encre">{b.type}</span>
        <span className="block whitespace-nowrap font-mono text-xs tracking-wide text-texte-discret">{b.code}</span>
      </td>
      <td className="px-4 py-3 max-md:order-4 max-md:p-0 md:min-w-44">
        <MobileLabel>Offert par</MobileLabel>
        <span className="block text-encre">{b.purchaser}</span>
        <span className="block [overflow-wrap:anywhere] text-xs text-texte-discret">{b.buyer_email}</span>
      </td>
      <td className="px-4 py-3 max-md:order-5 max-md:p-0 md:min-w-44">
        <MobileLabel>Pour</MobileLabel>
        <span className="block text-encre">{b.order_id ? "À compléter" : b.beneficiary}</span>
        <span className="block [overflow-wrap:anywhere] text-xs text-texte-discret">
          {b.order_id ? "Commande entreprise" : b.sending === "buyer" ? "Remis par l'acheteur·euse" : b.beneficiary_email}
        </span>
      </td>
      <td className="whitespace-nowrap px-4 py-3 text-right tabular-nums text-encre max-md:order-6 max-md:p-0 max-md:text-left">
        <MobileLabel>Places utilisées</MobileLabel>
        {b.used_seats} / {b.places}
        {b.places === 2 && <span className="block text-xs text-texte-discret">duo</span>}
      </td>
      <td className="whitespace-nowrap px-4 py-3 text-right tabular-nums text-encre max-md:order-7 max-md:p-0 max-md:text-left">
        <MobileLabel>Montant</MobileLabel>
        {euros(b.amount_cents)}
      </td>
      <td className="px-4 py-3 max-md:order-2 max-md:p-0">
        <span className={`inline-block whitespace-nowrap rounded-full px-2 py-0.5 text-xs font-semibold ring-1 ring-inset ${TINTS[b.state] ?? TINTS.pending}`} data-testid="bon-etat">
          {b.state_label}
        </span>
        {detailState && <span className="mt-1 block text-xs text-texte-discret">{detailState}</span>}
      </td>
      <td className="px-4 py-3 text-right max-md:order-8 max-md:col-span-2 max-md:p-0 max-md:empty:hidden">
        <span className="flex flex-col items-end gap-1 max-md:flex-row max-md:flex-wrap max-md:items-center">
          {b.state === "scheduled" && (
            <button
              type="button"
              className={`${buttonClass} whitespace-nowrap min-h-9 bg-white px-3 text-sm text-encre ring-1 ring-inset ring-filet-champ`}
              aria-disabled={send.isPending}
              onClick={() =>
                send.mutate(b.id, {
                  onSuccess: () => announce(`Bon ${b.code} envoyé à ${b.beneficiary}.`),
                  onError: (e) => setError(errorMessage(e)),
                })
              }
            >
              Envoyer maintenant
            </button>
          )}
          {resendable && !resending && !confirmed && (
            <button ref={resendAction} type="button" className={`${buttonClass} whitespace-nowrap min-h-9 bg-white px-3 text-sm text-encre ring-1 ring-inset ring-filet-champ`} onClick={() => { setError(""); setResending(true); }}>
              Renvoyer le bon
            </button>
          )}
          {resending && (
            <ConfirmationOnline
              text={toBuyer ? `Renvoyer le bon à ${b.buyer_email} ?` : `Renvoyer le bon à ${b.beneficiary_email}, et sa copie à ${b.buyer_email} ?`}
              label="Renvoyer"
              sending={resend.isPending}
              onConfirm={() =>
                resend.mutate(b.id, {
                  onSuccess: () => announce(`Bon ${b.code} renvoyé à ${toBuyer ? b.purchaser : b.beneficiary}.`),
                  onError: (e) => setError(errorMessage(e)),
                  onSettled: () => setResending(false),
                })
              }
              onCancel={() => {
                setResending(false);
                requestAnimationFrame(() => resendAction.current?.focus());
              }}
            />
          )}
          {cancellable && !confirmed && !resending && (
            <button ref={cancelAction} type="button" className={`${buttonClass} whitespace-nowrap min-h-9 px-3 text-sm text-alerte`} onClick={() => setConfirmed(true)}>
              Annuler le bon
            </button>
          )}
          {confirmed && (
            <ConfirmationOnline
              text={`Annuler le bon ${b.code} ? Son code ne marchera plus. Un remboursement éventuel se fait dans Administratif.`}
              label="Annuler le bon"
              backLabel="Garder"
              danger
              sending={cancel.isPending}
              onConfirm={() =>
                cancel.mutate(b.id, {
                  onSuccess: () => announce(`Bon ${b.code} annulé.`),
                  onError: (e) => setError(errorMessage(e)),
                  onSettled: () => setConfirmed(false),
                })
              }
              onCancel={() => {
                setConfirmed(false);
                cancelAction.current?.focus();
              }}
            />
          )}
          {error && (
            <span role="alert" className="text-xs font-bold text-alerte">
              {error}
            </span>
          )}
        </span>
      </td>
    </tr>
  );
}
