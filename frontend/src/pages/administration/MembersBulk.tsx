import { useEffect, useId, useRef, useState, type ReactNode } from "react";
import { useQueryClient } from "@tanstack/react-query";
import { refusalMessage, refusalOf } from "../../api/administration";
import { acceptRequest, declineRequest, sendGroup, type HeadcountRequest, type Sending, type MemberList } from "../../api/administrationMembers";
import { button as buttonClass, card as cardClass, focus } from "../academy/AcademyLayout";
import { field as fieldClass, labelClass, secondary as secondaryClass } from "./ExpenseForm";
import { day } from "./SharedRecords";

// v2 (A17) : ce que la liste des Membres porte au-dessus du tableau, comme le
// bandeau et le menu ••• de la v1 : les demandes « devenir effectif » (l'AG
// décide : accepter à une date, par défaut la prochaine AG, ou décliner) et
// les trois envois groupés (campagne de cotisation, conversion des adhésions
// offertes en deux temps). Décider et envoyer sont réservés aux admins du hub ;
// les envois sont idempotents, une relance n'écrit à personne deux fois.

const today = () => {
  const d = new Date();
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, "0")}-${String(d.getDate()).padStart(2, "0")}`;
};

const plural = (n: number, a: string, several: string) => (n === 1 ? `1 ${a}` : `${n} ${several}`);

function useRereadMembers() {
  const client = useQueryClient();
  return () =>
    Promise.all([client.invalidateQueries({ queryKey: ["administratif", "membres"] }), client.invalidateQueries({ queryKey: ["administratif", "accueil"] })]);
}

// ── Les demandes « devenir effectif » ────────────────────────────────────────

export function HeadcountRequests({ list: list }: { list: MemberList }) {
  const reread = useRereadMembers();
  const titleId = useId();
  const title = useRef<HTMLHeadingElement>(null);
  const alert = useRef<HTMLParagraphElement>(null);
  const list_ = useRef<HTMLUListElement>(null);
  const [sending, setSending] = useState<number | null>(null);
  const [declin, setDeclin] = useState<number | null>(null);
  const [announcement, setAnnouncement] = useState("");
  const [error, setError] = useState<string | null>(null);
  // La demande dont la date d'effet manque (son champ porte l'erreur).
  const [withoutDate, setWithoutDate] = useState<number | null>(null);
  const [nbRefusal, setNbRefusal] = useState(0);
  // Une demande décidée quitte la liste : le focus va à la demande qui prend
  // sa place (ou la précédente), sinon au titre de la section, une fois la
  // liste relue sans elle, et une seule fois par décision.
  const [decided, setDecided] = useState<{ n: number; rank: number; id: number } | null>(null);
  const focusSet = useRef(0);
  const [processed, setProcessed] = useState(0);
  // « Annuler » sur un déclin rend le focus à son bouton « Décliner ».
  const [cancelled, setCancelled] = useState<{ n: number; id: number } | null>(null);
  const requests = list.requests;

  useEffect(() => {
    if (nbRefusal) alert.current?.focus();
  }, [nbRefusal]);
  useEffect(() => {
    if (!decided || focusSet.current === decided.n || requests.some((d) => d.id === decided.id)) return;
    focusSet.current = decided.n;
    const items = list_.current?.querySelectorAll<HTMLElement>(":scope > li") ?? [];
    const target = items[Math.min(decided.rank, items.length - 1)];
    (target?.querySelector<HTMLElement>("input, button") ?? title.current)?.focus();
  }, [decided, requests]);
  useEffect(() => {
    if (cancelled) document.getElementById(`${titleId}-decliner-${cancelled.id}`)?.focus();
  }, [cancelled, titleId]);

  if (requests.length === 0 && processed === 0) return null;

  const decide = async (d: HeadcountRequest, rank: number, action: () => Promise<unknown>, success: string, defaultValue: string) => {
    if (sending !== null) return;
    setSending(d.id);
    setError(null);
    setWithoutDate(null);
    try {
      await action();
      await reread();
      setDeclin(null);
      setAnnouncement(success);
      setProcessed((n) => n + 1);
      setDecided((x) => ({ n: (x?.n ?? 0) + 1, rank: rank, id: d.id }));
    } catch (e) {
      setAnnouncement("");
      setError(refusalMessage(refusalOf(e), defaultValue));
      setNbRefusal((n) => n + 1);
    } finally {
      setSending(null);
    }
  };

  return (
    <section aria-labelledby={titleId} className={`${cardClass} flex flex-col gap-3 border border-ton-succes/20 p-5`} data-testid="demandes-effectif">
      <h2 id={titleId} ref={title} tabIndex={-1} className="m-0 text-base font-black text-encre focus:outline-none">
        {requests.length === 0
          ? "Demandes pour devenir membre effectif"
          : requests.length === 1
            ? "1 demande pour devenir membre effectif"
            : `${requests.length} demandes pour devenir membre effectif`}
      </h2>
      <p role="status" className="m-0 text-sm text-ton-succes empty:hidden">
        {announcement}
      </p>
      {error && (
        <p id={`${titleId}-erreur`} ref={alert} role="alert" tabIndex={-1} className="m-0 text-sm font-bold text-alerte focus:outline-none">
          {error}
        </p>
      )}
      {requests.length === 0 ? (
        <p className="m-0 text-sm text-encre-douce">Toutes les demandes sont décidées.</p>
      ) : (
        <ul ref={list_} className="m-0 flex list-none flex-col divide-y divide-encre/7 p-0">
          {requests.map((d, rank) => (
            <Request
              key={d.id}
              request={d}
              admin={list.admin}
              nextAg={list.next_ag}
              sending={sending === d.id}
              declin={declin === d.id}
              dateError={withoutDate === d.id && error ? `${titleId}-erreur` : null}
              onMissingDate={() => {
                setAnnouncement("");
                setWithoutDate(d.id);
                setError(`Choisis la date à partir de laquelle ${d.name} devient membre effectif.`);
                setNbRefusal((n) => n + 1);
              }}
              declineId={`${titleId}-decliner-${d.id}`}
              onAccept={(date) =>
                void decide(
                  d,
                  rank,
                  () => acceptRequest(d.id, date),
                  `Demande acceptée : ${d.name} devient membre effectif à partir du ${day(date)}.`,
                  "La demande n'a pas pu être acceptée. Réessaie.",
                )
              }
              onDecline={() => (setError(null), setAnnouncement(""), setDeclin(d.id))}
              onCancelDeclin={() => {
                setDeclin(null);
                setCancelled((x) => ({ n: (x?.n ?? 0) + 1, id: d.id }));
              }}
              onConfirmDeclin={() =>
                void decide(d, rank, () => declineRequest(d.id), `Demande déclinée : ${d.name} reste membre adhérent.`, "La demande n'a pas pu être déclinée. Réessaie.")
              }
            />
          ))}
        </ul>
      )}
      {list.admin ? (
        <p className="m-0 text-xs text-texte-discret">L'acceptation passe le membre en effectif à la date choisie (par défaut la prochaine AG) et l'inscrit au journal des types.</p>
      ) : (
        <p className="m-0 text-xs text-texte-discret">Seul·e un·e admin du hub décide ces demandes.</p>
      )}
    </section>
  );
}

function Request({
  request: d,
  admin,
  nextAg,
  sending: sending,
  declin,
  dateError,
  onMissingDate,
  declineId,
  onAccept,
  onDecline,
  onCancelDeclin,
  onConfirmDeclin,
}: {
  request: HeadcountRequest;
  admin: boolean;
  nextAg: string | null;
  sending: boolean;
  declin: boolean;
  dateError: string | null;
  onMissingDate: () => void;
  declineId: string;
  onAccept: (date: string) => void;
  onDecline: () => void;
  onCancelDeclin: () => void;
  onConfirmDeclin: () => void;
}) {
  const [date, setDate] = useState(() => nextAg ?? today());
  const idDate = useId();
  const confirm = useRef<HTMLButtonElement>(null);
  useEffect(() => {
    if (declin) confirm.current?.focus();
  }, [declin]);
  return (
    <li className="flex flex-col gap-2 py-3" data-testid="demande">
      <div className="flex min-w-0 flex-wrap items-baseline gap-x-2">
        <span className="font-bold text-encre">{d.name}</span>
        <span className="text-xs text-texte-discret">demandée le {day(d.requested_on)}</span>
      </div>
      {d.motivation && <p className="m-0 whitespace-pre-line break-words text-sm italic text-encre-douce">« {d.motivation} »</p>}
      {admin && !declin && (
        <form
          noValidate
          className="flex flex-wrap items-end gap-2"
          aria-label={`Décider la demande de ${d.name}`}
          onSubmit={(e) => {
            e.preventDefault();
            if (sending) return;
            if (date) onAccept(date);
            else onMissingDate();
          }}
        >
          <label htmlFor={idDate} className={labelClass}>
            Effectif à partir du
            <input
              id={idDate}
              type="date"
              required
              value={date}
              onChange={(e) => setDate(e.target.value)}
              aria-invalid={dateError ? true : undefined}
              aria-describedby={dateError ?? undefined}
              className={`${fieldClass} border-filet-champ`}
            />
          </label>
          <button type="submit" aria-disabled={sending || undefined} className={`${buttonClass} bg-encre text-white aria-disabled:opacity-60`}>
            {sending ? "Envoi…" : "Accepter"}
          </button>
          <button id={declineId} type="button" onClick={onDecline} className={secondaryClass}>
            Décliner
          </button>
        </form>
      )}
      {admin && declin && (
        <div role="group" aria-label={`Décliner la demande de ${d.name}`} className="flex flex-col gap-2 rounded-xl border border-encre/10 bg-fond-vide/60 p-3">
          <p className="m-0 text-sm text-encre-douce">Décliner cette demande ? La personne reste membre adhérent.</p>
          <div className="flex flex-wrap gap-2">
            <button ref={confirm} type="button" aria-disabled={sending || undefined} onClick={() => !sending && onConfirmDeclin()} className={`${buttonClass} bg-encre text-white aria-disabled:opacity-60`}>
              {sending ? "Envoi…" : "Décliner la demande"}
            </button>
            <button type="button" onClick={onCancelDeclin} className={secondaryClass}>
              Annuler
            </button>
          </div>
        </div>
      )}
    </li>
  );
}

// ── Les envois groupés ───────────────────────────────────────────────────────

type DefinitionSending = {
  key: Sending;
  title: string;
  detail: string | null;
  label: string;
  question: string;
  result: (n: number) => string;
};

function definitionsSendings(list: MemberList): DefinitionSending[] {
  const e = list.sendings!;
  const conversions: DefinitionSending[] = [
    {
      key: "conversion_value_emails",
      title: "Adhésions offertes · 1. E-mail de valeur",
      detail: `${plural(e.value, "membre ne l'a pas encore reçu", "membres ne l'ont pas encore reçu")}. Ni montant, ni lien de paiement.`,
      label: `Envoyer l'e-mail de valeur (${e.value})`,
      question: `Envoyer l'e-mail de valeur à ${plural(e.value, "membre", "membres")} dont l'adhésion a été offerte ? Il ne contient ni montant ni lien de paiement. Chaque membre ne le reçoit qu'une fois.`,
      result: (n) => (n === 0 ? "Aucun e-mail de valeur à envoyer : tout le monde l'a déjà reçu." : `${plural(n, "e-mail de valeur envoyé", "e-mails de valeur envoyés")}.`),
    },
    {
      key: "conversion_invitations",
      title: "Adhésions offertes · 2. Invitation à cotiser",
      detail: `${plural(e.invitation, "membre prêt", "membres prêts")} (e-mail de valeur reçu il y a au moins 7 jours)${
        e.invitation_pending ? ` ; ${plural(e.invitation_pending, "autre attend", "autres attendent")} encore la fin du délai` : ""
      }.`,
      label: `Envoyer l'invitation à cotiser (${e.invitation})`,
      question: `Envoyer l'invitation à cotiser à ${plural(e.invitation, "membre", "membres")} qui ont reçu l'e-mail de valeur il y a au moins 7 jours ? Chacun reçoit un lien de paiement, sans obligation. ${
        e.invitation_pending === 1 ? "1 autre attend" : `${e.invitation_pending} autres attendent`
      } encore la fin du délai.`,
      result: (n) =>
        n === 0
          ? "Aucune invitation à envoyer pour l'instant (délai de 7 jours après l'e-mail de valeur, ou pas de barème)."
          : `${plural(n, "invitation à cotiser envoyée", "invitations à cotiser envoyées")}.`,
    },
  ];
  const c = e.campagne;
  if (!c) return conversions;
  const year = c.until_date.slice(0, 4);
  return [
    {
      key: "fee_campaign",
      title: `Demande de cotisation ${year}`,
      detail: `${plural(c.number, "membre en cours d'adhésion n'est pas en ordre", "membres en cours d'adhésion ne sont pas en ordre")} jusqu'au ${day(c.until_date)}, sans demande en cours.`,
      label: `Envoyer la demande de cotisation ${year} (${c.number})`,
      question: `Envoyer la demande de cotisation ${year} à ${plural(c.number, "membre", "membres")} qui ne ${c.number === 1 ? "est" : "sont"} pas en ordre jusqu'au ${day(c.until_date)} ? Chaque membre ne la reçoit qu'une fois : tu peux relancer sans créer de doublon.`,
      result: (n) =>
        n === 0 ? "Tout le monde est déjà en ordre (ou a une demande en cours) : aucun envoi." : `${plural(n, "demande de cotisation envoyée", "demandes de cotisation envoyées")}.`,
    },
    ...conversions,
  ];
}

export function GroupSendings({ list: list }: { list: MemberList }) {
  const reread = useRereadMembers();
  const titleId = useId();
  const [open, setOpen] = useState(false);
  const [confirmed, setConfirmed] = useState<Sending | null>(null);
  const [sending, setSending] = useState(false);
  const [announcement, setAnnouncement] = useState("");
  const [error, setError] = useState<string | null>(null);
  const [nbRefusal, setNbRefusal] = useState(0);
  const alert = useRef<HTMLParagraphElement>(null);
  const buttons = useRef<Partial<Record<Sending, HTMLButtonElement | null>>>({});
  // Après un envoi ou « Annuler », le focus revient au bouton de l'envoi.
  const [backTo, setBack] = useState<{ n: number; key: Sending } | null>(null);
  useEffect(() => {
    if (backTo) buttons.current[backTo.key]?.focus();
  }, [backTo]);
  useEffect(() => {
    if (nbRefusal) alert.current?.focus();
  }, [nbRefusal]);

  if (!list.sendings) return null;
  const sendings = definitionsSendings(list);
  const back = (key: Sending) => setBack((x) => ({ n: (x?.n ?? 0) + 1, key: key }));

  const send = async (d: DefinitionSending) => {
    if (sending) return;
    setSending(true);
    setError(null);
    try {
      const n = await sendGroup(d.key);
      await reread();
      setConfirmed(null);
      setAnnouncement(d.result(n));
      back(d.key);
    } catch (e) {
      setAnnouncement("");
      setError(refusalMessage(refusalOf(e), "L'envoi n'a pas abouti. Réessaie."));
      setNbRefusal((n) => n + 1);
    } finally {
      setSending(false);
    }
  };

  return (
    <section aria-labelledby={titleId} className={`${cardClass} flex flex-col gap-3 p-4`} data-testid="envois-groupes">
      <h2 id={titleId} className="m-0 text-base font-black text-encre">
        <button
          type="button"
          aria-expanded={open}
          onClick={() => setOpen((o) => !o)}
          className={`flex min-h-11 w-full items-center justify-between gap-2 rounded-xl text-left ${focus}`}
        >
          Envois groupés
          <span aria-hidden="true">{open ? "▴" : "▾"}</span>
        </button>
      </h2>
      <p role="status" className="m-0 text-sm text-ton-succes empty:hidden">
        {announcement}
      </p>
      {error && (
        <p ref={alert} role="alert" tabIndex={-1} className="m-0 text-sm font-bold text-alerte focus:outline-none">
          {error}
        </p>
      )}
      {open && (
        <ul className="m-0 flex list-none flex-col divide-y divide-encre/7 p-0">
          {sendings.map((d) => (
            <li key={d.key} className="flex flex-col gap-2 py-3">
              <h3 className="m-0 text-sm font-black text-encre">{d.title}</h3>
              {d.detail && <p className="m-0 text-sm text-encre-douce">{d.detail}</p>}
              {confirmed === d.key ? (
                <Confirm
                  title={d.title}
                  sending={sending}
                  onConfirm={() => void send(d)}
                  onCancel={() => {
                    setConfirmed(null);
                    back(d.key);
                  }}
                >
                  {d.question}
                </Confirm>
              ) : (
                <div>
                  <button
                    ref={(b) => {
                      buttons.current[d.key] = b;
                    }}
                    type="button"
                    onClick={() => (setError(null), setAnnouncement(""), setConfirmed(d.key))}
                    className={secondaryClass}
                  >
                    {d.label}
                  </button>
                </div>
              )}
            </li>
          ))}
        </ul>
      )}
    </section>
  );
}

function Confirm({ title: title, sending: sending, onConfirm, onCancel, children }: { title: string; sending: boolean; onConfirm: () => void; onCancel: () => void; children: ReactNode }) {
  const ref = useRef<HTMLButtonElement>(null);
  useEffect(() => ref.current?.focus(), []);
  return (
    <div role="group" aria-label={title} className="flex flex-col gap-2 rounded-xl border border-encre/10 bg-fond-vide/60 p-3">
      <p className="m-0 text-sm text-encre-douce">{children}</p>
      <div className="flex flex-wrap gap-2">
        <button ref={ref} type="button" aria-disabled={sending || undefined} onClick={() => !sending && onConfirm()} className={`${buttonClass} bg-encre text-white aria-disabled:opacity-60`}>
          {sending ? "Envoi…" : "Envoyer"}
        </button>
        <button type="button" onClick={onCancel} className={secondaryClass}>
          Annuler
        </button>
      </div>
    </div>
  );
}
