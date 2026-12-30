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

export function HeadcountRequests({ liste: list }: { liste: MemberList }) {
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
  const [decided, setDecided] = useState<{ n: number; rang: number; id: number } | null>(null);
  const focusSet = useRef(0);
  const [processed, setProcessed] = useState(0);
  // « Annuler » sur un déclin rend le focus à son bouton « Décliner ».
  const [cancelled, setCancelled] = useState<{ n: number; id: number } | null>(null);
  const requests = list.demandes;

  useEffect(() => {
    if (nbRefusal) alert.current?.focus();
  }, [nbRefusal]);
  useEffect(() => {
    if (!decided || focusSet.current === decided.n || requests.some((d) => d.id === decided.id)) return;
    focusSet.current = decided.n;
    const items = list_.current?.querySelectorAll<HTMLElement>(":scope > li") ?? [];
    const target = items[Math.min(decided.rang, items.length - 1)];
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
      setDecided((x) => ({ n: (x?.n ?? 0) + 1, rang: rank, id: d.id }));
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
              nextAg={list.prochaine_ag}
              envoi={sending === d.id}
              declin={declin === d.id}
              dateError={withoutDate === d.id && error ? `${titleId}-erreur` : null}
              onMissingDate={() => {
                setAnnouncement("");
                setWithoutDate(d.id);
                setError(`Choisis la date à partir de laquelle ${d.nom} devient membre effectif.`);
                setNbRefusal((n) => n + 1);
              }}
              declineId={`${titleId}-decliner-${d.id}`}
              onAccept={(date) =>
                void decide(
                  d,
                  rank,
                  () => acceptRequest(d.id, date),
                  `Demande acceptée : ${d.nom} devient membre effectif à partir du ${day(date)}.`,
                  "La demande n'a pas pu être acceptée. Réessaie.",
                )
              }
              onDecline={() => (setError(null), setAnnouncement(""), setDeclin(d.id))}
              onCancelDeclin={() => {
                setDeclin(null);
                setCancelled((x) => ({ n: (x?.n ?? 0) + 1, id: d.id }));
              }}
              onConfirmDeclin={() =>
                void decide(d, rank, () => declineRequest(d.id), `Demande déclinée : ${d.nom} reste membre adhérent.`, "La demande n'a pas pu être déclinée. Réessaie.")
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
  envoi: sending,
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
  envoi: boolean;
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
        <span className="font-bold text-encre">{d.nom}</span>
        <span className="text-xs text-texte-discret">demandée le {day(d.demandee_le)}</span>
      </div>
      {d.motivation && <p className="m-0 whitespace-pre-line break-words text-sm italic text-encre-douce">« {d.motivation} »</p>}
      {admin && !declin && (
        <form
          noValidate
          className="flex flex-wrap items-end gap-2"
          aria-label={`Décider la demande de ${d.nom}`}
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
        <div role="group" aria-label={`Décliner la demande de ${d.nom}`} className="flex flex-col gap-2 rounded-xl border border-encre/10 bg-fond-vide/60 p-3">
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
  cle: Sending;
  titre: string;
  detail: string | null;
  libelle: string;
  question: string;
  resultat: (n: number) => string;
};

function definitionsSendings(list: MemberList): DefinitionSending[] {
  const e = list.envois!;
  const year = e.campagne.jusqu_au.slice(0, 4);
  return [
    {
      cle: "fee_campaign",
      titre: `Demande de cotisation ${year}`,
      detail: `${plural(e.campagne.nombre, "membre en cours d'adhésion n'est pas en ordre", "membres en cours d'adhésion ne sont pas en ordre")} jusqu'au ${day(e.campagne.jusqu_au)}, sans demande en cours.`,
      libelle: `Envoyer la demande de cotisation ${year} (${e.campagne.nombre})`,
      question: `Envoyer la demande de cotisation ${year} à ${plural(e.campagne.nombre, "membre", "membres")} qui ne ${e.campagne.nombre === 1 ? "est" : "sont"} pas en ordre jusqu'au ${day(e.campagne.jusqu_au)} ? Chaque membre ne la reçoit qu'une fois : tu peux relancer sans créer de doublon.`,
      resultat: (n) =>
        n === 0 ? "Tout le monde est déjà en ordre (ou a une demande en cours) : aucun envoi." : `${plural(n, "demande de cotisation envoyée", "demandes de cotisation envoyées")}.`,
    },
    {
      cle: "conversion_value_emails",
      titre: "Adhésions offertes · 1. E-mail de valeur",
      detail: `${plural(e.valeur, "membre ne l'a pas encore reçu", "membres ne l'ont pas encore reçu")}. Ni montant, ni lien de paiement.`,
      libelle: `Envoyer l'e-mail de valeur (${e.valeur})`,
      question: `Envoyer l'e-mail de valeur à ${plural(e.valeur, "membre", "membres")} dont l'adhésion a été offerte ? Il ne contient ni montant ni lien de paiement. Chaque membre ne le reçoit qu'une fois.`,
      resultat: (n) => (n === 0 ? "Aucun e-mail de valeur à envoyer : tout le monde l'a déjà reçu." : `${plural(n, "e-mail de valeur envoyé", "e-mails de valeur envoyés")}.`),
    },
    {
      cle: "conversion_invitations",
      titre: "Adhésions offertes · 2. Invitation à cotiser",
      detail: `${plural(e.invitation, "membre prêt", "membres prêts")} (e-mail de valeur reçu il y a au moins 7 jours)${
        e.invitation_en_attente ? ` ; ${plural(e.invitation_en_attente, "autre attend", "autres attendent")} encore la fin du délai` : ""
      }.`,
      libelle: `Envoyer l'invitation à cotiser (${e.invitation})`,
      question: `Envoyer l'invitation à cotiser à ${plural(e.invitation, "membre", "membres")} qui ont reçu l'e-mail de valeur il y a au moins 7 jours ? Chacun reçoit un lien de paiement, sans obligation. ${
        e.invitation_en_attente === 1 ? "1 autre attend" : `${e.invitation_en_attente} autres attendent`
      } encore la fin du délai.`,
      resultat: (n) =>
        n === 0
          ? "Aucune invitation à envoyer pour l'instant (délai de 7 jours après l'e-mail de valeur, ou pas de barème)."
          : `${plural(n, "invitation à cotiser envoyée", "invitations à cotiser envoyées")}.`,
    },
  ];
}

export function GroupSendings({ liste: list }: { liste: MemberList }) {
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
  const [backTo, setBack] = useState<{ n: number; cle: Sending } | null>(null);
  useEffect(() => {
    if (backTo) buttons.current[backTo.cle]?.focus();
  }, [backTo]);
  useEffect(() => {
    if (nbRefusal) alert.current?.focus();
  }, [nbRefusal]);

  if (!list.envois) return null;
  const sendings = definitionsSendings(list);
  const back = (key: Sending) => setBack((x) => ({ n: (x?.n ?? 0) + 1, cle: key }));

  const send = async (d: DefinitionSending) => {
    if (sending) return;
    setSending(true);
    setError(null);
    try {
      const n = await sendGroup(d.cle);
      await reread();
      setConfirmed(null);
      setAnnouncement(d.resultat(n));
      back(d.cle);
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
            <li key={d.cle} className="flex flex-col gap-2 py-3">
              <h3 className="m-0 text-sm font-black text-encre">{d.titre}</h3>
              {d.detail && <p className="m-0 text-sm text-encre-douce">{d.detail}</p>}
              {confirmed === d.cle ? (
                <Confirm
                  titre={d.titre}
                  envoi={sending}
                  onConfirm={() => void send(d)}
                  onCancel={() => {
                    setConfirmed(null);
                    back(d.cle);
                  }}
                >
                  {d.question}
                </Confirm>
              ) : (
                <div>
                  <button
                    ref={(b) => {
                      buttons.current[d.cle] = b;
                    }}
                    type="button"
                    onClick={() => (setError(null), setAnnouncement(""), setConfirmed(d.cle))}
                    className={secondaryClass}
                  >
                    {d.libelle}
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

function Confirm({ titre: title, envoi: sending, onConfirm, onCancel, children }: { titre: string; envoi: boolean; onConfirm: () => void; onCancel: () => void; children: ReactNode }) {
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
