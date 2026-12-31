import { useEffect, useId, useRef, useState } from "react";
import { useQueryClient } from "@tanstack/react-query";
import { Link, useNavigate, useSearchParams } from "react-router";
import { euros, refusalMessage, refusalOf, type Refusal } from "../../api/administration";
import { addPeriod, deletePeriod, useRateScale, type RateScale as RateScaleData, type RateScaleRow, type NewPeriod } from "../../api/administrationMembers";
import { button as buttonClass, card as cardClass, focus } from "../academy/AcademyLayout";
import { AdministrationFrame, useAdministrationLens } from "./AdministrationLayout";
import { field as fieldClass, labelClass, secondary as secondaryClass } from "./ExpenseForm";
import { day } from "./SharedRecords";

// v2 (A17) : le barème des cotisations (v1 `membership_fee_rates`), période
// par période et type par type. Lisible par la lentille ; ajouter une période
// (typiquement l'an prochain) et retirer une période pas encore commencée sont
// des gestes d'admin du hub. Une période commencée a pu servir à calculer des
// cotisations : elle ne se supprime pas. Un montant illisible est refusé,
// jamais enregistré à 0 €.

const periods = (n: number) => (n === 0 ? "aucune période" : n === 1 ? "1 période" : `${n} périodes`);

export function RateScale() {
  const lens = useAdministrationLens();
  const query = useRateScale(lens === true);
  return (
    <AdministrationFrame
      title="Barème des cotisations"
      screen="members"
      lens={lens}
      query={query}
      subtitle={(b) => `Montant de la cotisation par type d'adhésion · ${periods(b.rows.length)}`}
    >
      {(b) => <Content fee_scale={b} />}
    </AdministrationFrame>
  );
}

function Content({ fee_scale: b }: { fee_scale: RateScaleData }) {
  const client = useQueryClient();
  const titleId = useId();
  const [params] = useSearchParams();
  const navigate = useNavigate();
  // `?new=1` (l'ancienne page « Nouvelle période ») ouvre le formulaire, pour un·e admin seulement : pour les
  // autres, la liste reste lisible sans formulaire.
  const [open, setOpen] = useState(() => params.get("new") === "1" && b.admin);
  // Le lien est pris à l'ouverture : il quitte l'adresse (remplacée), recharger la page ne rouvre pas le formulaire.
  useEffect(() => {
    if (!params.has("new")) return;
    const p = new URLSearchParams(params);
    p.delete("new");
    navigate(`/administration/members/fee-scale${p.toString() ? `?${p}` : ""}`, { replace: true });
    // Une seule fois, à l'ouverture de la page.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);
  const [toDelete, setToDelete] = useState<number | null>(null);
  const [sending, setSending] = useState(false);
  const [announcement, setAnnouncement] = useState("");
  const [refusal, setRefusal] = useState<{ message: string; field: string | null } | null>(null);
  const [nbRefusal, setNbRefusal] = useState(0);
  const alert = useRef<HTMLParagraphElement>(null);
  const title = useRef<HTMLHeadingElement>(null);
  const fresh = useRef<HTMLButtonElement>(null);
  const list = useRef<HTMLUListElement>(null);
  // Où rendre le focus après un geste, une fois la liste relue.
  const [backTo, setBack] = useState<{ n: number; to: "nouvelle" | { delete_item: number } | { rank: number; id: number } } | null>(null);
  const focusSet = useRef(0);
  useEffect(() => {
    if (!nbRefusal) return;
    // Un champ fautif du formulaire reçoit le focus (l'alerte le décrit) ;
    // sinon, l'alerte elle-même.
    const faulty = refusal?.field && open ? document.querySelector<HTMLElement>(`[data-field="${refusal.field}"]`) : null;
    (faulty ?? alert.current)?.focus();
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [nbRefusal]);
  useEffect(() => {
    if (!backTo || focusSet.current === backTo.n) return;
    const v = backTo.to;
    // La période retirée doit avoir quitté la liste relue avant d'y chercher sa voisine.
    if (typeof v === "object" && "rank" in v && b.rows.some((l) => l.id === v.id)) return;
    focusSet.current = backTo.n;
    if (v === "nouvelle") fresh.current?.focus();
    else if ("delete_item" in v) document.getElementById(`${titleId}-supprimer-${v.delete_item}`)?.focus();
    else {
      // La période retirée laisse sa place : le focus va à la ligne voisine.
      const items = list.current?.querySelectorAll<HTMLElement>(":scope > li") ?? [];
      // Son bouton « Supprimer » s'il en a un (une période commencée n'en a
      // pas), sinon le titre de la liste.
      (items[Math.min(v.rank, items.length - 1)]?.querySelector<HTMLElement>("button") ?? title.current)?.focus();
    }
  }, [backTo, titleId, b.rows]);
  const back = (to: "nouvelle" | { delete_item: number } | { rank: number; id: number }) => setBack((x) => ({ n: (x?.n ?? 0) + 1, to }));

  const reread = () =>
    Promise.all([client.invalidateQueries({ queryKey: ["administratif", "bareme"] }), client.invalidateQueries({ queryKey: ["administratif", "membres"] })]);

  const failure = (r: Refusal, defaultValue: string) => {
    setAnnouncement("");
    const raw = r.code === "invalid_amount" ? "amount" : (r.field ?? Object.keys(r.fields ?? {})[0] ?? null);
    setRefusal({ message: refusalMessage(r, defaultValue), field: raw === "amount_cents" ? "amount" : raw === "structure_id" ? "structure" : raw });
    setNbRefusal((n) => n + 1);
  };

  const add = async (p: NewPeriod) => {
    if (sending) return;
    setSending(true);
    setRefusal(null);
    try {
      await addPeriod(p);
      await reread();
      setOpen(false);
      setAnnouncement("Période tarifaire ajoutée.");
      back("nouvelle");
    } catch (e) {
      failure(refusalOf(e), "La période n'a pas pu être ajoutée. Réessaie.");
    } finally {
      setSending(false);
    }
  };

  const remove = async (l: RateScaleRow, rank: number) => {
    if (sending) return;
    setSending(true);
    setRefusal(null);
    try {
      await deletePeriod(l.id);
      await reread();
      setToDelete(null);
      setAnnouncement("Période tarifaire supprimée.");
      back({ rank: rank, id: l.id });
    } catch (e) {
      failure(refusalOf(e), "La période n'a pas pu être supprimée. Réessaie.");
    } finally {
      setSending(false);
    }
  };

  const multi = b.options.structures.length > 1;
  return (
    <div className="flex min-w-0 flex-col gap-4">
      <div className="flex flex-wrap items-center gap-3">
        <Link to="/administration/members" className={`inline-flex min-h-11 items-center font-bold text-prune underline ${focus}`}>
          Retour aux membres
        </Link>
        {b.admin && (
          <button
            ref={fresh}
            type="button"
            aria-expanded={open}
            onClick={() => {
              setRefusal(null);
              setAnnouncement("");
              if (open) back("nouvelle");
              setOpen((o) => !o);
            }}
            className={`${buttonClass} ml-auto bg-encre text-white hover:bg-encre-douce`}
          >
            Nouvelle période tarifaire
          </button>
        )}
      </div>
      <p role="status" className="m-0 text-sm text-ton-succes empty:hidden">
        {announcement}
      </p>
      {refusal && (
        <p id={`${titleId}-erreur`} ref={alert} role="alert" tabIndex={-1} className="m-0 text-sm font-bold text-alerte focus:outline-none">
          {refusal.message}
        </p>
      )}
      {open && b.admin && (
        <PeriodForm
          fee_scale={b}
          sending={sending}
          error={refusal ? { id: `${titleId}-erreur`, field: refusal.field } : null}
          onCancel={() => {
            setOpen(false);
            setRefusal(null);
            back("nouvelle");
          }}
          onSend={(p) => void add(p)}
        />
      )}

      <section aria-labelledby={titleId} className={`${cardClass} flex min-w-0 flex-col gap-2 p-5`}>
        <h2 id={titleId} ref={title} tabIndex={-1} className="m-0 text-base font-black text-encre focus:outline-none">
          Périodes tarifaires
        </h2>
        {b.rows.length === 0 ? (
          <div data-testid="bareme-vide">
            <h3 className="m-0 text-lg font-black text-encre">Aucune période tarifaire</h3>
            <p className="mb-0 mt-1 text-encre-douce">Ajoute une première période pour fixer le montant des cotisations.</p>
          </div>
        ) : (
          <ul ref={list} className="m-0 flex list-none flex-col divide-y divide-encre/7 p-0" data-testid="periodes">
            {b.rows.map((l, rank) => (
              <li key={l.id} className="flex min-w-0 flex-col gap-2 py-3" data-testid="periode">
                <div className="flex min-w-0 flex-wrap items-center gap-x-3 gap-y-1">
                  <span className="rounded-full bg-tuile-lavande px-2 py-0.5 text-xs font-bold text-encre-douce">{l.type.label}</span>
                  <span className="font-bold tabular-nums text-encre">{euros(l.amount_cents)} par an</span>
                  <span className="text-sm text-encre-douce">{l.until ? `du ${day(l.from)} au ${day(l.until)}` : `à partir du ${day(l.from)}, sans échéance`}</span>
                  {multi && l.structure && <span className="text-sm text-texte-discret">{l.structure}</span>}
                  {l.started && <span className="text-xs text-texte-discret">Commencée : ne se supprime plus</span>}
                  {b.admin && !l.started && toDelete !== l.id && (
                    <button
                      id={`${titleId}-supprimer-${l.id}`}
                      type="button"
                      aria-label={`Supprimer la période ${l.type.label} du ${day(l.from)}`}
                      onClick={() => (setRefusal(null), setAnnouncement(""), setToDelete(l.id))}
                      className={`${secondaryClass} ml-auto`}
                    >
                      Supprimer
                    </button>
                  )}
                </div>
                {toDelete === l.id && (
                  <ConfirmDeletion
                    name={`la période ${l.type.label} du ${day(l.from)}`}
                    sending={sending}
                    onConfirm={() => void remove(l, rank)}
                    onCancel={() => {
                      setToDelete(null);
                      back({ delete_item: l.id });
                    }}
                  />
                )}
              </li>
            ))}
          </ul>
        )}
      </section>
    </div>
  );
}

function ConfirmDeletion({ name: name, sending: sending, onConfirm, onCancel }: { name: string; sending: boolean; onConfirm: () => void; onCancel: () => void }) {
  const ref = useRef<HTMLButtonElement>(null);
  useEffect(() => ref.current?.focus(), []);
  return (
    <div role="group" aria-label={`Supprimer ${name}`} className="flex flex-col gap-2 rounded-xl border border-encre/10 bg-fond-vide/60 p-3">
      <p className="m-0 text-sm text-encre-douce">Supprimer cette période tarifaire ?</p>
      <div className="flex flex-wrap gap-2">
        <button ref={ref} type="button" aria-disabled={sending || undefined} onClick={() => !sending && onConfirm()} className={`${buttonClass} bg-encre text-white aria-disabled:opacity-60`}>
          {sending ? "Suppression…" : "Supprimer la période"}
        </button>
        <button type="button" onClick={onCancel} className={secondaryClass}>
          Annuler
        </button>
      </div>
    </div>
  );
}

function PeriodForm({
  fee_scale: b,
  sending: sending,
  error: error,
  onCancel,
  onSend,
}: {
  fee_scale: RateScaleData;
  sending: boolean;
  error: { id: string; field: string | null } | null;
  onCancel: () => void;
  onSend: (p: NewPeriod) => void;
}) {
  const [p, setP] = useState<NewPeriod>({
    membership_type: b.news_item.type,
    amount_euros: "",
    valid_from: b.news_item.from,
    valid_until: "",
    structure_id: b.options.default_structure ?? "",
  });
  const ref = useRef<HTMLFormElement>(null);
  const helpId = useId();
  useEffect(() => ref.current?.querySelector<HTMLElement>("select, input")?.focus(), []);
  const set = (key: keyof NewPeriod) => (e: { target: { value: string } }) => setP((x) => ({ ...x, [key]: e.target.value }));
  // Le champ fautif porte l'erreur (et `data-field`, par où le focus le trouve).
  const faulty = (field: string) => ({
    "data-field": field,
    ...(error?.field === field ? { "aria-invalid": true as const, "aria-describedby": error.id } : {}),
  });
  const multi = b.options.structures.length > 1;
  return (
    <form
      ref={ref}
      noValidate
      aria-label="Nouvelle période tarifaire"
      onSubmit={(e) => {
        e.preventDefault();
        if (!sending) onSend(p);
      }}
      className={`${cardClass} flex min-w-0 flex-col gap-3 p-5`}
    >
      <h2 className="m-0 text-base font-black text-encre">Nouvelle période tarifaire</h2>
      <div className="grid min-w-0 gap-3 sm:grid-cols-2">
        <label className={labelClass}>
          Type d'adhésion
          <select value={p.membership_type} onChange={set("membership_type")} className={`${fieldClass} border-filet-champ`} {...faulty("membership_type")}>
            {b.options.types.map((o) => (
              <option key={o.key} value={o.key}>
                {o.label}
              </option>
            ))}
          </select>
        </label>
        {multi && (
          <label className={labelClass}>
            Structure
            <select value={p.structure_id} onChange={set("structure_id")} className={`${fieldClass} border-filet-champ`} {...faulty("structure")}>
              {b.options.structures.map((o) => (
                <option key={o.key} value={o.key}>
                  {o.label}
                </option>
              ))}
            </select>
          </label>
        )}
        <div className="flex min-w-0 flex-col gap-1">
          <label className={labelClass}>
            Montant (€ par an)
            <input
              type="text"
              inputMode="decimal"
              autoComplete="off"
              required
              value={p.amount_euros}
              onChange={set("amount_euros")}
              className={`${fieldClass} border-filet-champ tabular-nums`}
              {...faulty("amount")}
              aria-describedby={faulty("amount")["aria-describedby"] ? `${error!.id} ${helpId}` : helpId}
            />
          </label>
          <span id={helpId} className="text-xs text-texte-discret">
            Par exemple 20 ou 20,50.
          </span>
        </div>
        <label className={labelClass}>
          Valable du
          <input type="date" required value={p.valid_from} onChange={set("valid_from")} className={`${fieldClass} border-filet-champ`} {...faulty("valid_from")} />
        </label>
        <label className={labelClass}>
          Valable jusqu'au (facultatif)
          <input type="date" value={p.valid_until} onChange={set("valid_until")} className={`${fieldClass} border-filet-champ`} {...faulty("valid_until")} />
        </label>
      </div>
      <div className="flex flex-wrap gap-2">
        <button type="submit" aria-disabled={sending || undefined} className={`${buttonClass} bg-encre text-white aria-disabled:opacity-60`}>
          {sending ? "Enregistrement…" : "Ajouter la période"}
        </button>
        <button type="button" onClick={onCancel} className={secondaryClass}>
          Annuler
        </button>
      </div>
    </form>
  );
}
