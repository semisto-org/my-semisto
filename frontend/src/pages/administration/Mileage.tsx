import { useEffect, useId, useRef, useState, type FormEvent, type ReactNode } from "react";
import { useQueryClient } from "@tanstack/react-query";
import { Link, useNavigate, useSearchParams } from "react-router";
import { euros, type Columns } from "../../api/administration";
import {
  correct,
  correctCell,
  pay,
  refuse,
  remove,
  useMileage,
  useNoteKm,
  validate,
  type KmNoteRecord,
  type KmNoteRow,
  type MileageList,
} from "../../api/administrationMileage";
import { ApiError } from "../../api/client";
import { readAmount, toInput } from "../../lib/enteredAmount";
import { button as buttonClass, card as cardClass, focus } from "../academy/AcademyLayout";
import { AdministrationFrame, useAdministrationLens } from "./AdministrationLayout";
import { EditableCell, type Editor, type Value } from "./EditableCell";
import { Journal } from "./SharedRecords";
import { Table, type DefinitionColumn } from "./Table";
import { SideDrawer } from "../../ui/Drawer";

// v2 (A12) : les Frais kilométriques d'Administratif (v1
// `administratio/mileage_claims`). Les onglets de statut comptés sur
// l'exercice, le tableau aux colonnes choisies par la personne et ses totaux
// sur tout le filtre, et la note dans le tiroir (`?record=`, un lien qui se
// partage). Dans le tiroir : valider ou refuser (un admin du hub, pas sa
// propre note sauf hub à admin unique), marquer payée (un admin, note
// approuvée), corriger (un admin, ou l'auteur tant que la note est à valider).
// Les gardes sont celles du serveur : le tiroir n'offre que ce qu'il permet.

const linkClass = `font-bold text-prune underline ${focus}`;

const STATUSES: Record<string, string> = {
  submitted: "bg-tuile-ble text-ton-attention",
  approved: "bg-tuile-lavande text-prune",
  paid: "bg-tuile-pousse text-ton-succes",
  rejected: "bg-tuile-rose text-ton-erreur",
};
const STATUS_LABELS: Record<string, string> = { submitted: "À valider", approved: "Approuvée", paid: "Payée", rejected: "Refusée" };

const toDate = (iso: string) => {
  const [y, m, d] = iso.slice(0, 10).split("-").map(Number);
  return new Date(Date.UTC(y ?? 1970, (m ?? 1) - 1, d ?? 1));
};
const day = (iso: string | null) => (iso ? new Intl.DateTimeFormat("fr-BE", { day: "2-digit", month: "2-digit", year: "numeric", timeZone: "UTC" }).format(toDate(iso)) : null);
const km = (n: number) => `${new Intl.NumberFormat("fr-BE", { maximumFractionDigits: 1 }).format(n)} km`;
// Le tarif est stocké en cents : il s'affiche à deux décimales, sans en inventer.
const rate = (cents: number) => `${euros(cents)} par km`;
const today = () => new Date().toISOString().slice(0, 10);

function withIt(params: URLSearchParams, changements: Record<string, string | null>) {
  const p = new URLSearchParams(params);
  // Le geste d'un lien v1 (`geste=corriger`) ne vaut que pour la note qu'il ouvre : aucun autre lien ne le porte.
  p.delete("intent");
  for (const [key, value] of Object.entries(changements)) {
    if (value === null || value === "") p.delete(key);
    else p.set(key, value);
  }
  const q = p.toString();
  return `/administration/mileage${q ? `?${q}` : ""}`;
}

const messageOf = (e: unknown, defaultValue: string) => {
  const body = e instanceof ApiError ? (e.details.error as { code?: string; messages?: string[] } | undefined) : undefined;
  if (body?.code === "fiscal_year_closed") return "Cet exercice est clôturé : la dépense de remboursement ne peut pas y être écrite.";
  if (body?.code === "not_decidable") return "Tu ne peux pas décider de cette note.";
  if (body?.code === "not_editable") return "Cette note ne se corrige plus pour toi.";
  return body?.messages?.join(" ") || defaultValue;
};

export function Mileage() {
  const [params] = useSearchParams();
  const navigate = useNavigate();
  const client = useQueryClient();
  const lens = useAdministrationLens();
  const query = useMileage(params, lens === true);
  const record = Number(params.get("record")) || null;
  const [announcement, setAnnouncement] = useState("");
  // La cellule ouverte : période, trajet ou kilomètres, comme le tableau v1.
  const [editing, setEditing] = useState<{ id: number; champ: string } | null>(null);
  // Après une suppression, le focus va à la rangée voisine (sinon au titre).
  const backAfter = useRef<number | null | undefined>(undefined);
  const cell: Cells = {
    edition: editing,
    ouvrir: (id, field) => setEditing({ id, champ: field }),
    fermer: () => setEditing(null),
    enregistrer: async (n, field, column, value) => {
      setAnnouncement("");
      await correctCell(n.id, field, String(value));
      await Promise.all([
        client.invalidateQueries({ queryKey: ["administratif", "frais-km"] }),
        client.invalidateQueries({ queryKey: ["administratif", "note-km", n.id] }),
      ]);
      setAnnouncement(`Modification enregistrée (${column.toLowerCase()}) pour ${n.reference}.`);
    },
  };

  const setColumns = (c: Columns) =>
    client.setQueriesData<MileageList>({ queryKey: ["administratif", "frais-km"] }, (d) => (d ? { ...d, colonnes: c } : d));

  return (
    <AdministrationFrame
      titre="Frais kilométriques"
      screen="mileage_claims"
      lentille={lens}
      query={query}
      subtitle={(l) => [l.admin ? "Toutes les notes du hub" : "Tes notes", l.contexte.exercice ? `Exercice ${l.contexte.exercice}` : "Tous les exercices"].join(" · ")}
    >
      {(l) => (
        <div className="flex min-w-0 flex-col gap-4" aria-busy={query.isPlaceholderData || undefined}>
          <p role="status" className="sr-only">
            {query.isPlaceholderData ? "Mise à jour de la liste…" : ""}
          </p>
          <p role="status" className="sr-only" data-testid="annonce">
            {announcement}
          </p>
          <p className="m-0 rounded-xl bg-fond-vide px-4 py-3 text-sm text-encre-douce">{l.avis}</p>
          <Tabs liste={l} />
          {l.lignes.length === 0 ? (
            <div className={`${cardClass} p-6`} data-testid="liste-vide">
              {l.aucune ? (
                <>
                  <h2 className="m-0 text-xl font-black text-encre">Aucune note de frais</h2>
                  <p className="mb-0 mt-2 text-encre-douce">Aucune note de frais kilométrique dans My Semisto : le remboursement suit le circuit habituel.</p>
                </>
              ) : (
                <p className="m-0 text-encre-douce">{l.filtres.status ? "Aucune note avec ce statut sur l'exercice." : "Aucune note sur l'exercice."}</p>
              )}
            </div>
          ) : (
            <>
              {l.tronque && (
                <p className="m-0 rounded-xl bg-tuile-ble px-4 py-3 text-sm text-ton-attention" data-testid="plafond">
                  Les {l.plafond.toLocaleString("fr-BE")} notes les plus récentes sont affichées, sur {l.total.toLocaleString("fr-BE")}. Les totaux portent sur tout le filtre.
                </p>
              )}
              <Table<KmNoteRow>
                legende="Notes de frais kilométriques"
                colonnes={l.colonnes}
                definitions={definitions(l, params, cell)}
                lignes={l.lignes}
                cle={(n) => n.id}
                current={record}
                labelFooter={`Total · ${l.total === 1 ? "1 note" : `${l.total.toLocaleString("fr-BE")} notes`}`}
                onColumns={setColumns}
                onOpen={(n) => navigate(withIt(params, { record: String(n.id) }))}
              />
            </>
          )}
          {record !== null && (
            <NoteDrawer
              id={record}
              titre={l.lignes.find((n) => n.id === record)?.reference ?? null}
              initialAction={params.get("intent")}
              onUsedAction={() => navigate(withIt(params, {}), { replace: true })}
              onClose={() => navigate(withIt(params, { record: null }), { replace: true })}
              onDeleted={(id, reference) => {
                backAfter.current = neighbourRecord(l.lignes, id);
                client.setQueriesData<MileageList>({ queryKey: ["administratif", "frais-km"] }, (x) =>
                  x ? { ...x, lignes: x.lignes.filter((r) => r.id !== id) } : x,
                );
                client.removeQueries({ queryKey: ["administratif", "note-km", id] });
                void client.invalidateQueries({ queryKey: ["administratif", "frais-km"] });
                void client.invalidateQueries({ queryKey: ["administratif", "accueil"] });
                setAnnouncement(`Note ${reference} supprimée.`);
                navigate(withIt(params, { record: null }), { replace: true });
              }}
              retour={() => {
                const target = backAfter.current;
                if (target === undefined) return null;
                backAfter.current = undefined;
                return rowLink(target);
              }}
            />
          )}
        </div>
      )}
    </AdministrationFrame>
  );
}

// La rangée voisine (la suivante, sinon la précédente) d'une note qui quitte la liste.
function neighbourRecord(rows: KmNoteRow[], id: number): number | null {
  const i = rows.findIndex((r) => r.id === id);
  if (i < 0) return null;
  return (rows[i + 1] ?? rows[i - 1])?.id ?? null;
}

// Le lien d'ouverture d'une rangée, sinon le titre de l'écran.
function rowLink(id: number | null): HTMLElement | null {
  const link = id === null ? null : document.querySelector<HTMLElement>(`tr[data-cle="${id}"] [data-opens-drawer]`);
  return link ?? document.querySelector<HTMLElement>("main h1");
}

function Tabs({ liste: list }: { liste: MileageList }) {
  const [params] = useSearchParams();
  return (
    <nav aria-label="Statut des notes" className="-mx-1 overflow-x-auto px-1">
      <ul className="m-0 flex list-none gap-1 p-0">
        {list.onglets.map((o) => {
          const current = (o.cle ?? null) === (list.filtres.status ?? null);
          return (
            <li key={o.cle ?? "toutes"} className="flex-none">
              <Link
                to={withIt(params, { status: o.cle, record: null })}
                aria-current={current ? "page" : undefined}
                className={`inline-flex min-h-11 items-center gap-2 whitespace-nowrap rounded-full px-3 text-[15px] no-underline ${focus} ${
                  current ? "bg-encre font-bold text-white" : "text-encre-douce hover:bg-survol-liste"
                }`}
              >
                {o.libelle} <span className={`text-xs tabular-nums ${current ? "text-white/80" : "text-texte-discret"}`}>{o.nombre}</span>
              </Link>
            </li>
          );
        })}
      </ul>
    </nav>
  );
}

function Status({ cle: key, libelle: label }: { cle: string; libelle?: string }) {
  return <span className={`rounded-full px-2 py-0.5 text-xs font-bold ${STATUSES[key] ?? STATUSES.submitted}`}>{label ?? STATUS_LABELS[key] ?? key}</span>;
}

type Cells = {
  edition: { id: number; champ: string } | null;
  ouvrir: (id: number, field: string) => void;
  fermer: () => void;
  enregistrer: (n: KmNoteRow, field: string, column: string, value: Value) => Promise<unknown>;
};

const FROZEN = "Note déjà décidée : seul un admin la corrige";
const KM_LINKED = "Cette note est liée à une dépense : ses kilomètres et son tarif ne se modifient plus.";

function definitions(list: MileageList, params: URLSearchParams, cell: Cells): Record<string, DefinitionColumn<KmNoteRow>> {
  // Une cellule se corrige sur place quand le serveur le permet à la personne
  // (`edit_fields`) ; sinon elle s'affiche, et la fiche dit pourquoi.
  // La cellule figée dit pourquoi au survol (comme la v1) : note décidée, ou kilomètres d'une note liée à sa dépense.
  const editable = (field: string, display: (n: KmNoteRow) => ReactNode, value: (n: KmNoteRow) => string, editor: Editor, frozen?: (n: KmNoteRow) => string) => (n: KmNoteRow) => {
    if (!n.edit_fields.includes(field)) return frozen ? <span title={frozen(n)}>{display(n)}</span> : display(n);
    const column = list.colonnes.libelles[field] ?? field;
    return (
      <EditableCell
        colonne={column}
        display={display(n)}
        valeur={value(n)}
        editor={editor}
        ouvert={cell.edition?.id === n.id && cell.edition.champ === field}
        onOpen={() => cell.ouvrir(n.id, field)}
        onClose={cell.fermer}
        onSave={(v) => cell.enregistrer(n, field, column, v)}
      />
    );
  };
  return {
    reference: {
      render: (n) => (
        <Link
          to={withIt(params, { record: String(n.id) })}
          data-opens-drawer=""
          className={`inline-flex min-h-11 items-center font-bold text-encre underline decoration-encre/30 underline-offset-2 hover:decoration-prune ${focus}`}
        >
          {n.reference}
        </Link>
      ),
    },
    requester: { render: (n) => n.requester },
    period: { render: editable("period", (n) => n.period, (n) => n.period ?? "", { type: "texte" }, () => FROZEN) },
    journey: {
      render: editable("journey", (n) => n.journey && <span title={n.journey}>{n.journey.replace(/\s*\n\s*/g, " · ")}</span>, (n) => n.journey ?? "", { type: "texte" }),
    },
    kilometers: {
      right: true,
      render: editable("kilometers", (n) => km(n.kilometers), (n) => String(n.kilometers).replace(".", ","), { type: "montant" }, (n) => (n.edit_fields.includes("period") ? KM_LINKED : FROZEN)),
      total: km(list.totaux.kilometers),
    },
    rate: { right: true, render: (n) => rate(n.rate_cents) },
    amount: { right: true, render: (n) => <span className="font-bold text-encre">{euros(n.amount_cents)}</span>, total: euros(list.totaux.amount) },
    status: { render: (n) => <Status cle={n.status.cle} libelle={n.status.libelle} /> },
    expense: { render: (n) => n.expense?.name ?? null },
    created: { render: (n) => day(n.created) },
  };
}

// ── Le tiroir ────────────────────────────────────────────────────────────────

function NoteDrawer({
  id,
  titre: title,
  initialAction,
  onUsedAction,
  onClose,
  onDeleted,
  retour: back,
}: {
  id: number;
  titre: string | null;
  initialAction: string | null;
  onUsedAction: () => void;
  onClose: () => void;
  onDeleted: (id: number, reference: string) => void;
  retour: () => HTMLElement | null;
}) {
  const query = useNoteKm(id);
  const titleId = useId();
  return (
    <SideDrawer titleId={titleId} onClose={onClose} retour={back}>
      {query.data ? (
        <RecordView note={query.data} titleId={titleId} initialAction={initialAction} onUsedAction={onUsedAction} onClose={onClose} onDeleted={onDeleted} />
      ) : (
        <div className="flex flex-col gap-3 p-6">
          <div className="flex justify-end">
            <Close onClose={onClose} />
          </div>
          <h2 id={titleId} className="m-0 text-lg font-black text-encre">
            {title ?? "Note de frais"}
          </h2>
          {query.isError ? (
            <p role="alert" className="m-0">
              Impossible de charger cette note.
            </p>
          ) : (
            <p role="status" className="m-0 text-texte-discret">
              Chargement…
            </p>
          )}
        </div>
      )}
    </SideDrawer>
  );
}

function Close({ onClose }: { onClose: () => void }) {
  return (
    <button type="button" onClick={onClose} className={`inline-flex min-h-11 min-w-11 items-center justify-center rounded-xl text-encre-douce hover:bg-survol-liste ${focus}`}>
      <span aria-hidden="true" className="text-xl leading-none">
        ×
      </span>
      <span className="sr-only">Fermer</span>
    </button>
  );
}

type Action = null | "refuser" | "payer" | "corriger" | "supprimer";

function RecordView({
  note,
  titleId,
  initialAction,
  onUsedAction,
  onClose,
  onDeleted,
}: {
  note: KmNoteRecord;
  titleId: string;
  initialAction: string | null;
  onUsedAction: () => void;
  onClose: () => void;
  onDeleted: (id: number, reference: string) => void;
}) {
  const client = useQueryClient();
  // `?intent=corriger` ou `?intent=payer` (les anciennes pages « Modifier » et « Marquer payée ») ouvre le formulaire du
  // geste, mais seulement si la personne peut le faire : sinon le tiroir s'ouvre sur la note, comme un lien partagé.
  const [gesture, setAction] = useState<Action>(() =>
    initialAction === "corriger" && note.can.edit ? "corriger" : initialAction === "payer" && note.can.pay ? "payer" : null,
  );
  // Le geste du lien est pris à l'ouverture : il quitte l'adresse (remplacée, sans nouvelle entrée d'historique),
  // pour que recharger la page ne rouvre pas le formulaire.
  useEffect(() => {
    if (initialAction) onUsedAction();
    // Une seule fois, à l'ouverture de la fiche.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);
  const [sending, setSending] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [announcement, setAnnouncement] = useState("");
  const dt = "text-xs text-texte-discret";
  const title = useRef<HTMLHeadingElement>(null);
  const alert = useRef<HTMLParagraphElement>(null);
  // Les boutons des gestes, pour y rendre le focus quand leur formulaire se ferme.
  const buttons = useRef<Partial<Record<Exclude<Action, null> | "approuver", HTMLButtonElement | null>>>({});
  // Le geste dont le formulaire vient de se fermer : après le rendu, le focus
  // va à son bouton s'il est encore là (Annuler, refus), sinon au titre (le
  // geste a abouti et la note a changé). Jamais laissé sur la page.
  const [back, setBack] = useState<Exclude<Action, null> | "approuver" | null>(null);
  useEffect(() => {
    if (gesture !== null || back === null) return;
    const b = buttons.current[back];
    (b?.isConnected ? b : title.current)?.focus();
    setBack(null);
  }, [gesture, back, note]);
  // Chaque refus met le focus sur l'alerte, après le rendu qui la montre.
  const [nbRefusal, setNbRefusal] = useState(0);
  useEffect(() => {
    if (nbRefusal) alert.current?.focus();
  }, [nbRefusal]);
  const close = (g: Exclude<Action, null>) => {
    setAction(null);
    setBack(g);
  };
  // Un refus efface l'annonce d'un geste précédent.
  const failure = (message: string) => {
    setAnnouncement("");
    setError(message);
    setNbRefusal((n) => n + 1);
  };
  const toggle = (g: Exclude<Action, null>) => (gesture === g ? close(g) : (setError(null), setAction(g)));

  // Après un geste : la note et la liste se relisent, le formulaire se ferme.
  const act = async (key: Exclude<Action, null> | "approuver", action: () => Promise<unknown>, success: string, defaultValue: string) => {
    if (sending) return false;
    setSending(true);
    setError(null);
    try {
      await action();
      await Promise.all([
        client.invalidateQueries({ queryKey: ["administratif", "note-km", note.id] }),
        client.invalidateQueries({ queryKey: ["administratif", "frais-km"] }),
        client.invalidateQueries({ queryKey: ["administratif", "accueil"] }),
        client.invalidateQueries({ queryKey: ["administratif", "depenses"] }),
      ]);
      setAction(null);
      setBack(key);
      setAnnouncement(success);
      return true;
    } catch (e) {
      failure(messageOf(e, defaultValue));
      return false;
    } finally {
      setSending(false);
    }
  };

  return (
    <article className="flex flex-col" data-testid="fiche-note-km">
      <header className="sticky top-0 z-10 border-b border-encre/7 bg-white px-6 pb-4 pt-[max(1rem,env(safe-area-inset-top))]">
        <div className="flex flex-wrap items-center gap-2 text-xs text-encre-douce">
          <Status cle={note.status} />
          <span>{note.requester_display_name}</span>
          <span className="ml-auto">
            <Close onClose={onClose} />
          </span>
        </div>
        <h2 id={titleId} ref={title} tabIndex={-1} className="m-0 mt-1 text-lg font-black text-encre focus:outline-none">
          {note.reference}
        </h2>
        <p className="m-0 mt-2 text-2xl font-black tabular-nums text-encre">{euros(note.amount_cents)}</p>
        <p className="m-0 mt-0.5 text-xs tabular-nums text-encre-douce">
          {km(note.kilometers)} × {rate(note.rate_cents)}
        </p>
        <div className="mt-3 flex flex-wrap gap-2">
          {note.can.decide && (
            <>
              <button
                ref={(b) => {
                  buttons.current.approuver = b;
                }}
                type="button"
                aria-disabled={sending || undefined}
                onClick={() => void act("approuver", () => validate(note.id), "Note approuvée.", "La note n'a pas pu être approuvée. Réessaie.")}
                className={`${buttonClass} bg-encre text-white hover:bg-encre-douce aria-disabled:opacity-60`}
              >
                Approuver
              </button>
              <button
                ref={(b) => {
                  buttons.current.refuser = b;
                }}
                type="button"
                aria-expanded={gesture === "refuser"}
                onClick={() => toggle("refuser")}
                className={`${buttonClass} border border-encre/10 bg-white text-encre`}>
                Refuser
              </button>
            </>
          )}
          {note.can.pay && (
            <button
              ref={(b) => {
                buttons.current.payer = b;
              }}
              type="button"
              aria-expanded={gesture === "payer"}
              onClick={() => toggle("payer")}
              className={`${buttonClass} bg-encre text-white hover:bg-encre-douce`}>
              Marquer payée
            </button>
          )}
          {note.can.edit && (
            <button
              ref={(b) => {
                buttons.current.corriger = b;
              }}
              type="button"
              aria-expanded={gesture === "corriger"}
              onClick={() => toggle("corriger")}
              className={`${buttonClass} border border-encre/10 bg-white text-encre`}>
              Corriger
            </button>
          )}
          {note.can.delete && (
            <button
              ref={(b) => {
                buttons.current.supprimer = b;
              }}
              type="button"
              aria-expanded={gesture === "supprimer"}
              onClick={() => toggle("supprimer")}
              className={`${buttonClass} border-2 border-alerte bg-white text-alerte`}
            >
              Supprimer
            </button>
          )}
        </div>
        <p role="status" className="m-0 mt-2 text-sm text-ton-succes empty:hidden">
          {announcement}
        </p>
        {error && (
          <p id={`${titleId}-erreur`} ref={alert} role="alert" tabIndex={-1} className="m-0 mt-2 text-sm font-bold text-alerte focus:outline-none">
            {error}
          </p>
        )}
      </header>

      <div className="flex flex-col gap-6 px-6 pb-[max(2rem,env(safe-area-inset-bottom))] pt-5">
        {gesture === "refuser" && (
          <RefusalForm envoi={sending} onCancel={() => close("refuser")} onSend={(reason) => act("refuser", () => refuse(note.id, reason), "Note refusée.", "La note n'a pas pu être refusée. Réessaie.")} />
        )}
        {gesture === "payer" && (
          <PaymentForm
            note={note}
            envoi={sending}
            errorId={error ? `${titleId}-erreur` : null}
            onCancel={() => close("payer")}
            onSend={(date) => act("payer", () => pay(note.id, date), "Note payée : la dépense de remboursement est enregistrée.", "Le paiement n'a pas pu être enregistré. Réessaie.")}
          />
        )}
        {gesture === "supprimer" && (
          <DeletionForm
            note={note}
            envoi={sending}
            onCancel={() => close("supprimer")}
            onSend={async (reason) => {
              if (sending) return;
              setSending(true);
              setError(null);
              try {
                await remove(note.id, reason);
                onDeleted(note.id, note.reference);
              } catch (e) {
                failure(messageOf(e, "La note n'a pas pu être supprimée. Réessaie."));
                setSending(false);
              }
            }}
          />
        )}
        {gesture === "corriger" && (
          <FormCorrection
            note={note}
            envoi={sending}
            onCancel={() => close("corriger")}
            onSend={(fields) => act("corriger", () => correct(note.id, fields), "Note corrigée.", "La correction n'a pas pu être enregistrée. Réessaie.")}
          />
        )}

        <dl className="m-0 grid gap-3 text-sm sm:grid-cols-2">
          <div>
            <dt className={dt}>Période</dt>
            <dd className="m-0 text-encre">{note.period}</dd>
          </div>
          <div>
            <dt className={dt}>Tarif</dt>
            <dd className="m-0 tabular-nums text-encre">{rate(note.rate_cents)}</dd>
          </div>
          {note.journey && (
            <div className="sm:col-span-2">
              <dt className={dt}>Trajet / motif</dt>
              <dd className="m-0 whitespace-pre-line text-encre">{note.journey}</dd>
            </div>
          )}
          {note.decided_at && (
            <div className="sm:col-span-2">
              <dt className={dt}>Décision</dt>
              <dd className="m-0 text-encre">
                {note.decided_by_name ? `Par ${note.decided_by_name}, le ${day(note.decided_at)}` : `Automatiquement, le ${day(note.decided_at)}`}
                {note.decision_reason && <span className="block text-texte-discret">« {note.decision_reason} »</span>}
              </dd>
            </div>
          )}
          {note.paid_on && (
            <div>
              <dt className={dt}>Payée le</dt>
              <dd className="m-0 text-encre">{day(note.paid_on)}</dd>
            </div>
          )}
          {note.expense && (
            <div className="sm:col-span-2">
              <dt className={dt}>Pièce comptable</dt>
              <dd className="m-0">
                <Link to={`/administration/expenses?record=${note.expense.id}`} className={`inline-flex min-h-11 items-center ${linkClass}`}>
                  {note.expense.name}
                </Link>{" "}
                · <span className="tabular-nums">{euros(note.expense.total_incl_vat_cents)}</span>
              </dd>
            </div>
          )}
        </dl>
        {note.amount_locked && <p className="m-0 text-sm text-encre-douce">Cette note est liée à une dépense : ses kilomètres et son tarif ne se modifient plus.</p>}
        <Journal journal={note.journal} />
      </div>
    </article>
  );
}

const fieldClass = `min-h-11 w-full rounded-xl border border-filet-champ bg-white px-3 text-[15px] text-encre ${focus}`;
const labelClass = "flex min-w-0 flex-col gap-1 text-xs font-bold text-texte-discret";

function Buttons({ envoi: sending, libelle: label, onCancel }: { envoi: boolean; libelle: string; onCancel: () => void }) {
  return (
    <div className="flex flex-wrap gap-2">
      <button type="submit" aria-disabled={sending || undefined} className={`${buttonClass} bg-encre text-white aria-disabled:opacity-60`}>
        {sending ? "Enregistrement…" : label}
      </button>
      <button type="button" onClick={onCancel} className={`${buttonClass} border border-encre/10 bg-white text-encre`}>
        Annuler
      </button>
    </div>
  );
}

function Form({ titre: title, onSubmit, children }: { titre: string; onSubmit: (e: FormEvent) => void; children: ReactNode }) {
  const ref = useRef<HTMLFormElement>(null);
  // Le formulaire ouvert reçoit le focus sur son premier champ, sinon sur
  // son bouton d'envoi (une simple confirmation).
  useEffect(() => ref.current?.querySelector<HTMLElement>("input, textarea, button[type=submit]")?.focus(), []);
  return (
    <form ref={ref} onSubmit={onSubmit} aria-label={title} className="flex flex-col gap-3 rounded-xl border border-encre/10 bg-fond-vide/60 p-4" noValidate>
      <h3 className="m-0 text-sm font-black text-encre">{title}</h3>
      {children}
    </form>
  );
}

function RefusalForm({ envoi: sending, onCancel, onSend }: { envoi: boolean; onCancel: () => void; onSend: (reason: string) => Promise<boolean> }) {
  const [reason, setReason] = useState("");
  return (
    <Form
      titre="Refuser la note"
      onSubmit={(e) => {
        e.preventDefault();
        void onSend(reason.trim());
      }}
    >
      <label className={labelClass}>
        Motif du refus (optionnel)
        <textarea value={reason} onChange={(e) => setReason(e.target.value)} rows={2} className={`${fieldClass} py-2`} />
      </label>
      <Buttons envoi={sending} libelle="Refuser la note" onCancel={onCancel} />
    </Form>
  );
}

function PaymentForm({
  note,
  envoi: sending,
  errorId,
  onCancel,
  onSend,
}: {
  note: KmNoteRecord;
  envoi: boolean;
  // Le paiement refusé (exercice clôturé, date invalide) : la date est en cause.
  errorId: string | null;
  onCancel: () => void;
  onSend: (date: string) => Promise<boolean>;
}) {
  const [date, setDate] = useState(today);
  return (
    <Form
      titre="Marquer la note payée"
      onSubmit={(e) => {
        e.preventDefault();
        void onSend(date);
      }}
    >
      <p className="m-0 text-sm text-encre-douce">
        {note.expense ? "La dépense de remboursement déjà prête passe à « payée »" : `Une dépense de remboursement de ${euros(note.amount_cents)} est créée`}, rapprochable du virement bancaire.
      </p>
      <label className={labelClass}>
        Date du paiement
        <input
          type="date"
          required
          value={date}
          onChange={(e) => setDate(e.target.value)}
          aria-invalid={errorId ? true : undefined}
          aria-describedby={errorId ?? undefined}
          className={fieldClass}
        />
      </label>
      <Buttons envoi={sending} libelle="Confirmer le paiement" onCancel={onCancel} />
    </Form>
  );
}

// La suppression, comme la v1 (`_fiche.html.erb`) : l'auteur retire sa note
// tant qu'elle est à valider, sur simple confirmation ; une fois décidée, un
// admin la supprime avec un motif exigé, gardé au journal des pièces.
function DeletionForm({
  note,
  envoi: sending,
  onCancel,
  onSend,
}: {
  note: KmNoteRecord;
  envoi: boolean;
  onCancel: () => void;
  onSend: (reason: string) => Promise<void>;
}) {
  const id = useId();
  const requiredReason = note.status !== "submitted";
  const [reason, setReason] = useState("");
  const [missing, setMissing] = useState(false);
  const reasonField = useRef<HTMLTextAreaElement>(null);
  return (
    <Form
      titre={requiredReason ? "Supprimer la note" : "Retirer la note"}
      onSubmit={(e) => {
        e.preventDefault();
        if (requiredReason && !reason.trim()) {
          setMissing(true);
          reasonField.current?.focus();
          return;
        }
        void onSend(requiredReason ? reason.trim() : "");
      }}
    >
      {requiredReason ? (
        <>
          <p className="m-0 text-sm text-encre-douce">La note quitte la liste mais reste au journal des pièces, entière, avec le motif donné ici.</p>
          <label className={labelClass}>
            Motif de la suppression
            <textarea
              ref={reasonField}
              value={reason}
              onChange={(e) => setReason(e.target.value)}
              rows={2}
              required
              aria-invalid={missing || undefined}
              aria-describedby={missing ? `${id}-motif` : undefined}
              className={`${fieldClass} py-2`}
            />
            {missing && (
              <span id={`${id}-motif`} className="font-normal text-alerte">
                Indique le motif de la suppression : le journal des pièces le garde avec la note.
              </span>
            )}
          </label>
        </>
      ) : (
        <p className="m-0 text-sm text-encre-douce">Retirer cette note de frais ? Elle n'a pas encore été validée.</p>
      )}
      <Buttons envoi={sending} libelle={requiredReason ? "Supprimer définitivement" : "Retirer la note"} onCancel={onCancel} />
    </Form>
  );
}

// La correction : la période et le trajet, et tant qu'aucune dépense n'est
// liée, les kilomètres et le tarif. Les nombres se lisent comme au serveur
// (une décimale pour les km, deux pour le tarif) : une saisie qui ne se lit
// pas est signalée avant l'envoi, et le serveur la refuserait de toute façon.
function FormCorrection({
  note,
  envoi: sending,
  onCancel,
  onSend,
}: {
  note: KmNoteRecord;
  envoi: boolean;
  onCancel: () => void;
  onSend: (fields: { period?: string; journey?: string; kilometers?: string; rate_euros?: string }) => Promise<boolean>;
}) {
  const id = useId();
  const initial = {
    period: note.period,
    journey: note.journey ?? "",
    kilometers: String(note.kilometers).replace(".", ","),
    rate: toInput(note.rate_cents),
  };
  const [v, setV] = useState(initial);
  const [errors, setErrors] = useState<{ period?: string; kilometers?: string; rate?: string }>({});
  const refs = { period: useRef<HTMLInputElement>(null), kilometers: useRef<HTMLInputElement>(null), rate: useRef<HTMLInputElement>(null) };

  const send = (e: FormEvent) => {
    e.preventDefault();
    const e2: typeof errors = {};
    if (!v.period.trim()) e2.period = "Indique la période, par exemple 01-03/2026.";
    if (!note.amount_locked) {
      const k = readAmount(v.kilometers);
      if (k === null || k <= 0 || k % 10 !== 0) e2.kilometers = "Indique un nombre de kilomètres, une décimale au plus, par exemple 95,5.";
      const t = readAmount(v.rate);
      if (t === null || t <= 0) e2.rate = "Indique un tarif en euros, deux décimales au plus, par exemple 0,42.";
    }
    setErrors(e2);
    const first = (["period", "kilometers", "rate"] as const).find((c) => e2[c]);
    if (first) return refs[first].current?.focus();
    // Seuls les champs changés partent.
    const fields: { period?: string; journey?: string; kilometers?: string; rate_euros?: string } = {};
    if (v.period.trim() !== initial.period) fields.period = v.period.trim();
    if (v.journey !== initial.journey) fields.journey = v.journey;
    if (!note.amount_locked && v.kilometers !== initial.kilometers) fields.kilometers = v.kilometers;
    if (!note.amount_locked && v.rate !== initial.rate) fields.rate_euros = v.rate;
    if (Object.keys(fields).length === 0) return onCancel();
    void onSend(fields);
  };

  const help = (key: "period" | "kilometers" | "rate") =>
    errors[key] ? (
      <span id={`${id}-${key}-erreur`} className="font-normal text-alerte">
        {errors[key]}
      </span>
    ) : null;
  const described = (key: "period" | "kilometers" | "rate") => (errors[key] ? `${id}-${key}-erreur` : undefined);

  return (
    <Form titre="Corriger la note" onSubmit={send}>
      <label className={labelClass}>
        Période
        <input ref={refs.period} value={v.period} onChange={(e) => setV({ ...v, period: e.target.value })} aria-invalid={!!errors.period} aria-describedby={described("period")} className={fieldClass} />
        {help("period")}
      </label>
      <label className={labelClass}>
        Trajet / motif
        <textarea value={v.journey} onChange={(e) => setV({ ...v, journey: e.target.value })} rows={3} className={`${fieldClass} py-2`} />
      </label>
      {note.amount_locked ? (
        <p className="m-0 text-sm text-encre-douce">Liée à une dépense : les kilomètres et le tarif ne se modifient plus.</p>
      ) : (
        <div className="grid gap-3 sm:grid-cols-2">
          <label className={labelClass}>
            Kilomètres
            <input
              ref={refs.kilometers}
              inputMode="decimal"
              autoComplete="off"
              value={v.kilometers}
              onChange={(e) => setV({ ...v, kilometers: e.target.value })}
              aria-invalid={!!errors.kilometers}
              aria-describedby={described("kilometers")}
              className={fieldClass}
            />
            {help("kilometers")}
          </label>
          <label className={labelClass}>
            Tarif par km (€)
            <input
              ref={refs.rate}
              inputMode="decimal"
              autoComplete="off"
              value={v.rate}
              onChange={(e) => setV({ ...v, rate: e.target.value })}
              aria-invalid={!!errors.rate}
              aria-describedby={described("rate")}
              className={fieldClass}
            />
            {help("rate")}
          </label>
        </div>
      )}
      <p className="m-0 text-xs text-texte-discret">Le montant se recalcule tout seul : kilomètres × tarif.</p>
      <Buttons envoi={sending} libelle="Enregistrer" onCancel={onCancel} />
    </Form>
  );
}
