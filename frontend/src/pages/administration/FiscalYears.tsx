import { useEffect, useId, useRef, useState, type FormEvent, type ReactNode } from "react";
import { useQueryClient } from "@tanstack/react-query";
import { toInput } from "../../lib/enteredAmount";
import { Link, useNavigate, useSearchParams } from "react-router";
import { euros, refusalMessage, refusalOf, type OptionGroup } from "../../api/administration";
import {
  closeFiscalYear,
  saveAnnex,
  saveApproval,
  reopenFiscalYear,
  useFiscalYears,
  useFiscalYearRecord,
  type Check,
  type FiscalYearRecord,
  type FiscalYearRow,
  type OpenRecords,
  type ActionResult,
} from "../../api/administrationFiscalYears";
import { card as cardClass, focus, AppLink } from "../academy/AcademyLayout";
import { AdministrationFrame, useAdministrationLens } from "./AdministrationLayout";
import { SearchedChoice } from "./SearchSelect";
import { withIt as withBase, RecordLoading, Close, Journal, link as linkClass, useRecordTitle } from "./SharedRecords";
import { SideDrawer } from "../../ui/Drawer";

// Les EXERCICES d'une structure (v1 `administratio/fiscal_years`) : la liste,
// puis la fiche d'un exercice dans le tiroir (`?record=`) : bilan, contrôles
// avant clôture, comptes annuels et leur PDF, approbation par l'AG, clôture et
// réouverture, journal ; l'annexe se complète dans le même tiroir
// (`&mode=annex`). Les gestes sont ceux de la v1, réservés aux admins du hub ;
// clôturer et rouvrir demandent une confirmation.

const BASE = "/administration/fiscal-years";
const withIt = (params: URLSearchParams, changements: Record<string, string | null>) => withBase(BASE, params, changements);

const TONES: Record<FiscalYearRow["etat"]["cle"], string> = {
  closed: "bg-tuile-pousse text-ton-succes",
  to_close: "bg-tuile-ble text-ton-attention",
  current: "bg-encre/7 text-encre-douce",
};

const amount = (cents: number) => <span className={`tabular-nums ${cents < 0 ? "text-ton-erreur" : ""}`}>{euros(cents)}</span>;

export function FiscalYears() {
  const [params] = useSearchParams();
  const navigate = useNavigate();
  const lens = useAdministrationLens();
  const query = useFiscalYears(params, lens === true);
  const record = Number(params.get("record")) || null;
  const annex = params.get("mode") === "annex";
  const [announcement, setAnnouncement] = useState("");
  const go = (changements: Record<string, string | null>) => navigate(withIt(params, { mode: null, ...changements }), { replace: true });

  return (
    <AdministrationFrame
      titre="Exercices"
      screen="fiscal_years"
      lentille={lens}
      query={query}
      structureRequired
      subtitle={(l) => l.sous_titre}
    >
      {(l) => (
        <div className="flex min-w-0 flex-col gap-4" aria-busy={query.isPlaceholderData || undefined}>
          <p role="status" className="sr-only" data-testid="annonce">
            {announcement}
          </p>
          <div className={`${cardClass} overflow-hidden`}>
            <table className="w-full border-collapse text-sm" data-testid="tableau">
              <caption className="sr-only">Exercices de {l.structure.nom}</caption>
              <thead>
                <tr className="border-b border-encre/7 text-left text-xs font-bold uppercase tracking-wide text-texte-discret">
                  <th scope="col" className="px-4 py-2.5">
                    Exercice
                  </th>
                  <th scope="col" className="hidden px-4 py-2.5 text-right sm:table-cell">
                    Recettes
                  </th>
                  <th scope="col" className="hidden px-4 py-2.5 text-right sm:table-cell">
                    Dépenses
                  </th>
                  <th scope="col" className="px-4 py-2.5 text-right">
                    Résultat
                  </th>
                  <th scope="col" className="px-4 py-2.5 text-right">
                    État
                  </th>
                </tr>
              </thead>
              <tbody>
                {l.exercices.map((e) => (
                  <tr key={e.id} data-cle={e.id} aria-current={record === e.id || undefined} className="border-b border-encre/5 last:border-0 aria-[current]:bg-survol-liste">
                    <th scope="row" className="px-4 py-1.5 text-left font-normal">
                      <Link to={withIt(params, { record: String(e.id), mode: null })} data-opens-drawer="" className={`inline-flex min-h-11 flex-col justify-center ${linkClass}`}>
                        {e.libelle}
                      </Link>
                      <span className="block text-xs text-texte-discret">{e.periode}</span>
                    </th>
                    <td className="hidden px-4 py-1.5 text-right sm:table-cell">{amount(e.recettes_cents)}</td>
                    <td className="hidden px-4 py-1.5 text-right sm:table-cell">{amount(e.depenses_cents)}</td>
                    <td className="px-4 py-1.5 text-right font-bold">{amount(e.resultat_cents)}</td>
                    <td className="px-4 py-1.5 text-right">
                      <Badge etat={e.etat} />
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
          <p className="m-0 text-xs text-texte-discret" data-testid="aide-exercices">
            {l.aide}
          </p>
          {record !== null && (
            <FiscalYearDrawer
              id={record}
              annexe={annex}
              titre={l.exercices.find((e) => e.id === record)?.libelle ?? null}
              go={go}
              announce={setAnnouncement}
              onClose={() => go({ record: null })}
            />
          )}
        </div>
      )}
    </AdministrationFrame>
  );
}

function Badge({ etat: state }: { etat: FiscalYearRow["etat"] }) {
  return <span className={`inline-block whitespace-nowrap rounded-full px-2.5 py-0.5 text-xs font-bold ${TONES[state.cle]}`}>{state.libelle}</span>;
}

// ── Le tiroir ───────────────────────────────────────────────────────────────

type Go = (changements: Record<string, string | null>) => void;

function FiscalYearDrawer({
  id,
  annexe: annex,
  titre: title,
  go,
  announce,
  onClose,
}: {
  id: number;
  annexe: boolean;
  titre: string | null;
  go: Go;
  announce: (text: string) => void;
  onClose: () => void;
}) {
  const query = useFiscalYearRecord(id);
  const titleId = useId();
  return (
    <SideDrawer titleId={titleId} onClose={onClose}>
      {!query.data ? (
        <RecordLoading titleId={titleId} titre={title ?? "Exercice"} erreur={query.isError ? "Impossible de charger cet exercice." : null} onClose={onClose} />
      ) : annex ? (
        <Annex fiche={query.data} titleId={titleId} go={go} announce={announce} onClose={onClose} />
      ) : (
        <RecordView fiche={query.data} titleId={titleId} announce={announce} onClose={onClose} />
      )}
    </SideDrawer>
  );
}

// Après un geste, la fiche se redessine (le bouton qui avait le focus n'existe
// plus) : on pose la réponse dans le cache, puis le focus va au titre une
// fois la fiche redessinée.
function useAction(record: FiscalYearRecord, announce: (t: string) => void) {
  const client = useQueryClient();
  return (r: ActionResult) => {
    client.setQueryData(["administratif", "exercice-fiche", record.id], r.exercice);
    void client.invalidateQueries({ queryKey: ["administratif", "exercices"] });
    announce(r.message);
  };
}

function Section({ titre: title, children, testId }: { titre: string; children: ReactNode; testId?: string }) {
  return (
    <section className="flex flex-col gap-2" data-testid={testId}>
      <h3 className="m-0 text-sm font-black text-encre">{title}</h3>
      {children}
    </section>
  );
}

function RecordView({ fiche: record, titleId, announce, onClose }: { fiche: FiscalYearRecord; titleId: string; announce: (t: string) => void; onClose: () => void }) {
  const [params] = useSearchParams();
  const title = useRecordTitle();
  // Un geste a redessiné la fiche : le focus va au titre, une fois le rendu fait.
  const [afterAction, setAfterAction] = useState(0);
  useEffect(() => {
    if (afterAction) title.current?.focus();
  }, [afterAction, title]);
  const set = useAction(record, announce);
  const successful = (r: ActionResult) => {
    set(r);
    setAfterAction((n) => n + 1);
  };
  const c = record.chiffres;
  const ca = record.comptes_annuels;

  return (
    <div className="flex flex-col gap-6 p-6" data-testid="fiche-exercice">
      <div className="flex items-start justify-between gap-3">
        <div className="min-w-0">
          <h2 id={titleId} ref={title} tabIndex={-1} className="m-0 text-xl font-black text-encre focus:outline-none">
            {record.libelle}
          </h2>
          <p className="m-0 mt-1 text-sm text-encre-douce">
            {record.structure.nom} · {record.periode}
          </p>
          <p className="m-0 mt-2">
            <Badge etat={record.etat} />
          </p>
        </div>
        <Close onClose={onClose} />
      </div>

      {record.cloture && (
        <div className="rounded-xl bg-tuile-pousse/60 p-4 text-sm text-ton-succes" data-testid="cloture">
          <p className="m-0 font-bold">{record.cloture.texte}</p>
          <p className="m-0 mt-1">{record.cloture.effet}</p>
          {record.cloture.sceau && <p className="m-0 mt-1 break-words text-xs">{record.cloture.sceau}</p>}
        </div>
      )}

      <dl className="m-0 grid grid-cols-2 gap-3" data-testid="chiffres">
        {(
          [
            ["Recettes", c.recettes_cents, record.base],
            ["Dépenses", c.depenses_cents, record.base],
            ["Résultat", c.resultat_cents, record.base],
            ["Trésorerie", c.tresorerie_cents, c.tresorerie_au],
          ] as const
        ).map(([label, cents, help]) => (
          <div key={label} className="rounded-xl border border-encre/7 p-3">
            <dt className="text-xs font-bold uppercase tracking-wide text-texte-discret">{label}</dt>
            <dd className="m-0 mt-1 text-lg font-black">{amount(cents)}</dd>
            <dd className="m-0 text-xs text-texte-discret">{help}</dd>
          </div>
        ))}
      </dl>

      {record.controles && <Checks fiche={record} />}

      <Section titre="Recettes et dépenses par catégorie">
        {(
          [
            ["Recettes", record.categories.recettes],
            ["Dépenses", record.categories.depenses],
          ] as const
        ).map(([label, rows]) => (
          <div key={label}>
            <h4 className="m-0 text-sm font-bold text-encre">{label}</h4>
            {rows.length ? (
              <ul className="m-0 list-none p-0 text-sm">
                {rows.map((r) => (
                  <li key={r.categorie} className="flex justify-between gap-3 border-b border-encre/5 py-1.5 last:border-0">
                    <span className="min-w-0 break-words text-encre">{r.categorie}</span>
                    {amount(r.cents)}
                  </li>
                ))}
              </ul>
            ) : (
              <p className="m-0 text-sm text-texte-discret">Rien sur cet exercice.</p>
            )}
          </div>
        ))}
      </Section>

      <Section titre="Trésorerie">
        {record.tresorerie.comptes.length ? (
          <ul className="m-0 flex list-none flex-col gap-2 p-0 text-sm" data-testid="tresorerie">
            {record.tresorerie.comptes.map((a) => (
              <li key={a.nom} className="rounded-xl border border-encre/7 p-3">
                <p className="m-0 flex justify-between gap-3 font-bold text-encre">
                  <span className="min-w-0 break-words">{a.nom}</span>
                  {amount(a.cloture_cents)}
                </p>
                <p className="m-0 mt-1 text-xs text-encre-douce">
                  {record.tresorerie.ouverture_au} : {euros(a.ouverture_cents)} · entrées {euros(a.entrees_cents)} · sorties {euros(a.sorties_cents)} · {record.tresorerie.cloture_au.toLowerCase()} :{" "}
                  {euros(a.cloture_cents)}
                </p>
              </li>
            ))}
          </ul>
        ) : (
          <p className="m-0 text-sm text-texte-discret">Rien sur cet exercice.</p>
        )}
      </Section>

      <Section titre={record.dettes_titre}>
        <Open block={record.dettes} testId="dettes" />
        <Open block={record.creances} testId="creances" />
      </Section>

      <Section titre="Pièces">
        <ul className="m-0 list-none p-0 text-sm text-encre">
          {record.pieces.map((p) => (
            <li key={p.libelle}>
              <strong>{p.libelle}</strong> : {p.texte}
            </li>
          ))}
        </ul>
      </Section>

      <Section titre="Comptes annuels" testId="comptes-annuels">
        <p className="m-0 text-sm text-encre-douce">{ca.aide}</p>
        <div className="flex flex-wrap gap-2">
          <a
            href={ca.pdf.url}
            target="_blank"
            rel="noopener"
            className={`inline-flex min-h-11 items-center rounded-full bg-encre px-4 text-sm font-bold text-white no-underline ${focus}`}
          >
            {ca.pdf.libelle}
            <span className="sr-only"> (nouvel onglet)</span>
          </a>
          {record.gestes.annexe && (
            <Link
              to={withIt(params, { record: String(record.id), mode: "annex" })}
              replace
              className={`inline-flex min-h-11 items-center rounded-full border border-encre/10 px-4 text-sm font-bold text-encre no-underline ${focus}`}
            >
              Compléter l'annexe
            </Link>
          )}
        </div>
        {ca.etats.map((state) => (
          <table key={state.cle} className="w-full border-collapse text-sm">
            <caption className="py-1 text-left text-sm font-bold text-encre">{state.libelle}</caption>
            <thead>
              <tr className="border-b border-encre/7 text-xs text-texte-discret">
                <th scope="col" className="py-1 text-left font-bold">
                  Rubrique
                </th>
                <th scope="col" className="py-1 text-right font-bold">
                  {ca.colonnes.exercice}
                </th>
                {ca.colonnes.precedent && (
                  <th scope="col" className="py-1 text-right font-bold">
                    {ca.colonnes.precedent}
                  </th>
                )}
              </tr>
            </thead>
            <tbody>
              {[...state.lignes, state.total].map((r, i) => (
                <tr key={r.libelle} className={`border-b border-encre/5 ${i === state.lignes.length ? "font-bold" : ""}`}>
                  <th scope="row" className="py-1.5 pr-2 text-left font-[inherit] text-encre">
                    {r.libelle}
                  </th>
                  <td className="py-1.5 text-right">{amount(r.cents)}</td>
                  {ca.colonnes.precedent && <td className="py-1.5 pl-2 text-right text-texte-discret">{euros(r.precedent_cents ?? 0)}</td>}
                </tr>
              ))}
            </tbody>
          </table>
        ))}
        <p className="m-0 text-xs text-texte-discret">{ca.rubriques_aide}</p>
        {ca.patrimoine.map((p) => (
          <div key={p.cle} className="rounded-xl border border-encre/7 p-3">
            <p className="m-0 flex justify-between gap-3 text-sm font-bold text-encre">
              <span>{p.libelle}</span>
              {amount(p.total_cents)}
            </p>
            {p.lignes.length > 0 && (
              <ul className="m-0 mt-1 list-none p-0 text-sm">
                {p.lignes.map((r) => (
                  <li key={r.libelle} className="flex justify-between gap-3 py-0.5">
                    <span className="min-w-0 break-words text-encre">{r.libelle}</span>
                    {amount(r.cents)}
                  </li>
                ))}
              </ul>
            )}
          </div>
        ))}
      </Section>

      <Approval fiche={record} set={set} />

      {record.gestes.cloturer && <CloseYear fiche={record} successful={successful} />}
      {record.gestes.rouvrir && <Reopen fiche={record} successful={successful} />}
      {!record.gestes.cloturer && !record.gestes.rouvrir && <p className="m-0 text-sm text-texte-discret">Seul un admin du hub clôture ou rouvre un exercice.</p>}

      <Journal journal={record.journal} />
    </div>
  );
}

// Les contrôles avant clôture : bloquants d'abord dans l'ordre de la v1, chacun
// avec les pièces, mouvements ou exercices qu'il cite.
function Checks({ fiche: record }: { fiche: FiscalYearRecord }) {
  const checks = record.controles ?? [];
  return (
    <Section titre="Avant de clôturer" testId="controles">
      {checks.length === 0 ? (
        <p className="m-0 rounded-xl bg-tuile-pousse/60 p-3 text-sm font-bold text-ton-succes">Tout est en ordre : l'exercice peut être clôturé.</p>
      ) : (
        <ul className="m-0 flex list-none flex-col gap-2 p-0">
          {checks.map((c) => (
            <li key={c.cle}>
              <DetailCheck controle={c} />
            </li>
          ))}
        </ul>
      )}
    </Section>
  );
}

function DetailCheck({ controle: c }: { controle: Check }) {
  const [params] = useSearchParams();
  return (
    <details className={`rounded-xl border ${c.bloquant ? "border-alerte/30" : "border-ton-attention/20"}`} data-check={c.cle}>
      <summary className={`flex min-h-11 cursor-pointer items-center gap-2 px-3 py-2 text-sm font-bold text-encre ${focus}`}>
        <span className={`inline-flex min-w-6 justify-center rounded-full px-1.5 text-xs ${c.bloquant ? "bg-tuile-rose text-ton-erreur" : "bg-tuile-ble text-ton-attention"}`}>{c.nombre}</span>
        <span>
          {c.libelle} <span className={`text-xs font-normal ${c.bloquant ? "text-ton-erreur" : "text-ton-attention"}`}>({c.niveau})</span>
        </span>
      </summary>
      <div className="border-t border-encre/7 px-3 py-2 text-sm">
        <p className="m-0 text-xs text-encre-douce">{c.aide}</p>
        {c.elements.length > 0 && (
          <ul className="m-0 mt-1 list-none p-0">
            {c.elements.map((e, i) => (
              <li key={i} className="flex flex-wrap items-center justify-between gap-x-3 border-b border-encre/5 last:border-0">
                {e.url ? (
                  <AppLink url={e.url} className={`inline-flex min-h-11 items-center ${linkClass}`}>
                    {e.libelle}
                  </AppLink>
                ) : e.exercice_id ? (
                  <Link
                    to={withIt(params, { record: String(e.exercice_id), mode: null })}
                    replace
                    className={`inline-flex min-h-11 items-center ${linkClass}`}
                  >
                    {e.libelle}
                  </Link>
                ) : (
                  <span>{e.libelle}</span>
                )}
                {e.detail && <span className="text-xs tabular-nums text-texte-discret">{e.detail}</span>}
              </li>
            ))}
          </ul>
        )}
        {c.plus && <p className="m-0 mt-1 text-xs text-texte-discret">{c.plus}</p>}
      </div>
    </details>
  );
}

function Open({ block, testId }: { block: OpenRecords; testId: string }) {
  return (
    <div className="rounded-xl border border-encre/7 p-3" data-testid={testId}>
      <p className="m-0 flex justify-between gap-3 text-sm font-bold text-encre">
        <span>{block.titre}</span>
        {amount(block.total_cents)}
      </p>
      <p className="m-0 text-xs text-texte-discret">{block.aide}</p>
      {block.elements.length > 0 && (
        <ul className="m-0 mt-1 list-none p-0 text-sm">
          {block.elements.map((p) => (
            <li key={p.id} className="flex flex-wrap items-center justify-between gap-x-3 border-b border-encre/5 last:border-0">
              <span className="min-w-0 break-words">
                {p.reference && <span className="mr-1 text-xs tabular-nums text-texte-discret">{p.reference}</span>}
                <AppLink url={p.url} className={`inline-flex min-h-11 items-center ${linkClass}`}>
                  {p.libelle}
                </AppLink>
                {p.tiers && <span className="text-texte-discret"> · {p.tiers}</span>}
              </span>
              {amount(p.total_cents)}
            </li>
          ))}
        </ul>
      )}
      {block.plus && <p className="m-0 mt-1 text-xs text-texte-discret">{block.plus}</p>}
    </div>
  );
}

// Un refus dit dans la section, qui prend le focus.
function Refusal({ id, message }: { id: string; message: string | null }) {
  const ref = useRef<HTMLParagraphElement>(null);
  useEffect(() => {
    if (message) ref.current?.focus();
  }, [message]);
  if (!message) return null;
  return (
    <p ref={ref} id={id} role="alert" tabIndex={-1} className="m-0 text-sm font-bold text-alerte focus:outline-none">
      {message}
    </p>
  );
}

const buttonClass = `inline-flex min-h-11 items-center rounded-full px-4 text-sm font-bold aria-disabled:cursor-not-allowed aria-disabled:opacity-50 ${focus}`;

// Clôturer : bloqué tant qu'un contrôle bloquant reste ouvert (dit à côté du
// bouton), puis une confirmation : la clôture fige les pièces.
function CloseYear({ fiche: record, successful }: { fiche: FiscalYearRecord; successful: (r: ActionResult) => void }) {
  const [open, setOpen] = useState(false);
  const [sending, setSending] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const id = useId();
  const trigger = useRef<HTMLButtonElement>(null);
  const confirm = useRef<HTMLButtonElement>(null);
  useEffect(() => {
    if (open) confirm.current?.focus();
  }, [open]);
  const blocked = !record.cloturable;

  const send = () => {
    if (sending) return;
    setSending(true);
    setError(null);
    closeFiscalYear(record.id).then(successful, (e) => {
      setSending(false);
      setError(refusalMessage(refusalOf(e), "La clôture n'a pas abouti. Réessaie."));
    });
  };

  return (
    <section className="flex flex-col gap-2 rounded-xl border border-encre/7 p-4" data-testid="cloturer">
      <h3 className="m-0 text-sm font-black text-encre">Clôturer {record.libelle.replace(/^Exercice/, "l'exercice")}</h3>
      <p className="m-0 text-sm text-encre-douce">La clôture fige le bilan tel qu'il est maintenant et verrouille les pièces de l'exercice. C'est ce bilan que l'assemblée générale approuve.</p>
      {!open ? (
        <div>
          <button
            ref={trigger}
            type="button"
            aria-disabled={blocked || undefined}
            aria-describedby={blocked ? `${id}-bloque` : undefined}
            onClick={() => !blocked && setOpen(true)}
            className={`${buttonClass} bg-encre text-white hover:bg-encre-douce`}
          >
            Clôturer {record.libelle.replace(/^Exercice/, "l'exercice")}
          </button>
          {blocked && (
            <p id={`${id}-bloque`} className="m-0 mt-2 text-xs font-bold text-alerte">
              Règle d'abord les contrôles bloquants ci-dessus.
            </p>
          )}
        </div>
      ) : (
        <div className="flex flex-col gap-2 rounded-xl border border-alerte/30 bg-tuile-rose p-3">
          <p id={`${id}-confirmation`} className="m-0 text-sm text-encre">
            {record.confirmations.cloturer}
          </p>
          <Refusal id={`${id}-erreur`} message={error} />
          <div className="flex flex-wrap gap-2">
            <button
              ref={confirm}
              type="button"
              aria-disabled={sending || undefined}
              aria-describedby={`${id}-confirmation`}
              onClick={send}
              className={`${buttonClass} border-2 border-alerte bg-white text-alerte`}
            >
              {sending ? "Clôture…" : "Oui, clôturer"}
            </button>
            <button
              type="button"
              onClick={() => {
                setOpen(false);
                setError(null);
                requestAnimationFrame(() => trigger.current?.focus());
              }}
              className={`${buttonClass} border border-encre/10 bg-white text-encre`}
            >
              Annuler
            </button>
          </div>
        </div>
      )}
    </section>
  );
}

// Rouvrir : un motif (gardé au journal avec le bilan figé), puis une confirmation.
function Reopen({ fiche: record, successful }: { fiche: FiscalYearRecord; successful: (r: ActionResult) => void }) {
  const [open, setOpen] = useState(false);
  const [reason, setReason] = useState("");
  const [sending, setSending] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const id = useId();
  const trigger = useRef<HTMLButtonElement>(null);
  const field = useRef<HTMLTextAreaElement>(null);
  useEffect(() => {
    if (open) field.current?.focus();
  }, [open]);

  const send = (e: FormEvent) => {
    e.preventDefault();
    if (sending) return;
    if (!reason.trim()) {
      setError("Indique le motif de la réouverture : le journal des pièces le garde.");
      field.current?.focus();
      return;
    }
    setSending(true);
    setError(null);
    reopenFiscalYear(record.id, reason.trim()).then(successful, (err) => {
      setSending(false);
      setError(refusalMessage(refusalOf(err), "La réouverture n'a pas abouti. Réessaie."));
    });
  };

  return (
    <section className="flex flex-col gap-2 rounded-xl border border-encre/7 p-4" data-testid="rouvrir">
      <h3 className="m-0 text-sm font-black text-encre">Rouvrir l'exercice</h3>
      <p className="m-0 text-sm text-encre-douce">À réserver à une vraie correction (facture oubliée, erreur de montant). Le motif et le bilan figé restent au journal des pièces.</p>
      {!open ? (
        <div>
          <button ref={trigger} type="button" onClick={() => setOpen(true)} className={`${buttonClass} border-2 border-alerte bg-white text-alerte`}>
            Rouvrir l'exercice
          </button>
        </div>
      ) : (
        <form onSubmit={send} noValidate className="flex flex-col gap-2 rounded-xl border border-alerte/30 bg-tuile-rose p-3">
          <p id={`${id}-confirmation`} className="m-0 text-sm text-encre">
            {record.confirmations.rouvrir}
          </p>
          <label className="flex flex-col gap-1 text-xs font-bold text-encre-douce">
            Motif de la réouverture
            <textarea
              ref={field}
              value={reason}
              onChange={(e) => setReason(e.target.value)}
              rows={2}
              aria-required="true"
              aria-invalid={error ? true : undefined}
              aria-describedby={error ? `${id}-erreur` : undefined}
              className={`rounded-xl border border-filet-champ bg-white px-3 py-2 text-[15px] font-normal text-encre ${focus}`}
            />
          </label>
          <Refusal id={`${id}-erreur`} message={error} />
          <div className="flex flex-wrap gap-2">
            <button type="submit" aria-disabled={sending || undefined} aria-describedby={`${id}-confirmation`} className={`${buttonClass} border-2 border-alerte bg-white text-alerte`}>
              {sending ? "Réouverture…" : "Oui, rouvrir"}
            </button>
            <button
              type="button"
              onClick={() => {
                setOpen(false);
                setError(null);
                requestAnimationFrame(() => trigger.current?.focus());
              }}
              className={`${buttonClass} border border-encre/10 bg-white text-encre`}
            >
              Annuler
            </button>
          </div>
        </form>
      )}
    </section>
  );
}

// L'approbation par l'AG, la décharge et le dépôt : lue par tous, inscrite par
// un admin une fois l'exercice clôturé.
// Le bouton « Enregistrer » reste en place : le focus aussi.
function Approval({ fiche: record, set }: { fiche: FiscalYearRecord; set: (r: ActionResult) => void }) {
  const a = record.approbation;
  const [assembly, setAssembly] = useState(a.assemblee_id ? String(a.assemblee_id) : "");
  const [upload, setUpload] = useState(a.depose_le ?? "");
  const [unloaded, setUnloaded] = useState(a.decharge_accordee);
  const [sending, setSending] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const id = useId();
  const assemblyLabel = a.assemblees.find((o) => o.cle === assembly)?.libelle ?? null;
  const search = (q: string): Promise<OptionGroup[]> => {
    const n = q.trim().toLowerCase();
    return Promise.resolve([{ libelle: null, options: a.assemblees.filter((o) => !n || o.libelle.toLowerCase().includes(n)) }]);
  };

  const send = (e: FormEvent) => {
    e.preventDefault();
    if (sending) return;
    setSending(true);
    setError(null);
    saveApproval(record.id, { assemblee_id: assembly || null, decharge_accordee: unloaded, depose_le: upload || null }).then(
      (r) => {
        setSending(false);
        set(r);
      },
      (err) => {
        setSending(false);
        setError(refusalMessage(refusalOf(err)));
      },
    );
  };

  return (
    <Section titre="Approbation et dépôt" testId="approbation">
      <p className={`m-0 text-sm font-bold ${a.en_retard ? "text-ton-erreur" : a.etape === "filed" ? "text-ton-succes" : "text-encre"}`}>{a.texte}</p>
      {a.decharge && <p className="m-0 text-sm text-encre-douce">{a.decharge}</p>}
      <p className="m-0 text-sm text-encre-douce">{a.aide}</p>
      {record.gestes.approbation && (
        <form onSubmit={send} noValidate className="flex flex-col gap-3 rounded-xl border border-encre/7 p-3">
          <div className="flex flex-col gap-1">
            <SearchedChoice
              valeur={assembly}
              libelle={assemblyLabel}
              search={(q) => search(q)}
              vide="Pas encore approuvés"
              onChoose={(key) => setAssembly(key)}
              etiquette="Approuvés par l'AG du"
              testId="assemblee"
            />
            {a.assemblees.length === 0 && (
              <p className="m-0 text-xs text-encre-douce">
                Aucune AG de cette structure après la fin de l'exercice.{" "}
                <AppLink url={a.nouvelle_assemblee} className={`inline-flex min-h-11 items-center ${linkClass}`}>
                  Ajouter l'AG
                </AppLink>
              </p>
            )}
          </div>
          <label className="flex flex-col gap-1 text-xs font-bold text-encre-douce">
            Déposés au greffe le
            <input
              type="date"
              value={upload}
              onChange={(e) => setUpload(e.target.value)}
              className={`min-h-11 rounded-xl border border-filet-champ bg-white px-3 text-[15px] font-normal text-encre ${focus}`}
            />
          </label>
          <label className="flex min-h-11 items-center gap-2 text-sm text-encre">
            <input type="checkbox" checked={unloaded} onChange={(e) => setUnloaded(e.target.checked)} className={`h-5 w-5 ${focus}`} />
            Décharge accordée aux administrateurs
          </label>
          <Refusal id={`${id}-erreur`} message={error} />
          <div>
            <button type="submit" aria-disabled={sending || undefined} className={`${buttonClass} bg-encre text-white hover:bg-encre-douce`}>
              {sending ? "Enregistrement…" : "Enregistrer"}
            </button>
          </div>
        </form>
      )}
    </Section>
  );
}

// ── L'annexe ─────────────────────────────────────────────────────────────────

// Un montant en cents tel qu'on le retape (« 1234,50 »), vide pour zéro.
const inEuros = (cents: number) => (cents ? toInput(cents) : "");

function Annex({ fiche: record, titleId, go, announce, onClose }: { fiche: FiscalYearRecord; titleId: string; go: Go; announce: (t: string) => void; onClose: () => void }) {
  const title = useRecordTitle();
  const a = record.annexe;
  const editable = record.gestes.annexe && !a.figee;
  const [lineItems, setLineItems] = useState<Record<string, string>>(() =>
    Object.fromEntries(a.patrimoine.flatMap((c) => c.postes.filter((p) => !p.calcule).map((p) => [p.cle, inEuros(p.cents)]))),
  );
  const [texts, setTexts] = useState<Record<string, string>>(() => Object.fromEntries(a.textes.map((t) => [t.cle, t.valeur ?? ""])));
  const [sending, setSending] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const id = useId();
  const set = useAction(record, announce);
  const back = () => go({ record: String(record.id), mode: null });

  const send = (e: FormEvent) => {
    e.preventDefault();
    if (sending || !editable) return;
    setSending(true);
    setError(null);
    saveAnnex(record.id, { ...texts, patrimoine: lineItems }).then(
      (r) => {
        set(r);
        back();
      },
      (err) => {
        setSending(false);
        setError(refusalMessage(refusalOf(err)));
      },
    );
  };

  return (
    <form onSubmit={send} noValidate className="flex flex-col gap-5 p-6" data-testid="annexe">
      <div className="flex items-start justify-between gap-3">
        <h2 id={titleId} ref={title} tabIndex={-1} className="m-0 text-xl font-black text-encre focus:outline-none">
          {a.titre}
        </h2>
        <Close onClose={onClose} />
      </div>
      {a.figee && <p className="m-0 rounded-xl bg-tuile-pousse/60 p-3 text-sm font-bold text-ton-succes">L'exercice est clôturé : son annexe est figée avec ses comptes.</p>}
      {a.patrimoine.map((side) => (
        <fieldset key={side.cle} className="m-0 flex flex-col gap-2 rounded-xl border border-encre/7 p-3">
          <legend className="px-1 text-sm font-black text-encre">{side.libelle}</legend>
          <p className="m-0 text-xs text-texte-discret">{a.montant_au}</p>
          {side.postes.map((p) =>
            p.calcule ? (
              <p key={p.cle} className="m-0 flex flex-wrap items-baseline justify-between gap-x-3 text-sm">
                <span className="text-encre">{p.libelle}</span>
                <span className="text-right">
                  <strong className="tabular-nums">{euros(p.cents)}</strong>
                  <span className="block text-xs text-texte-discret">Calculé depuis les comptes</span>
                </span>
              </p>
            ) : (
              <label key={p.cle} className="flex flex-wrap items-center justify-between gap-x-3 gap-y-1 text-sm">
                <span className="min-w-0 text-encre">{p.libelle}</span>
                <input
                  type="text"
                  inputMode="decimal"
                  placeholder="0,00"
                  value={lineItems[p.cle] ?? ""}
                  readOnly={!editable}
                  onChange={(e) => setLineItems((v) => ({ ...v, [p.cle]: e.target.value }))}
                  className={`min-h-11 w-36 rounded-xl border border-filet-champ bg-white px-3 text-right tabular-nums text-[15px] read-only:bg-fond-vide ${focus}`}
                />
              </label>
            ),
          )}
        </fieldset>
      ))}
      {a.textes.map((t) => (
        <label key={t.cle} className="flex flex-col gap-1 text-xs font-bold text-encre-douce">
          {t.libelle}
          <textarea
            value={texts[t.cle] ?? ""}
            readOnly={!editable}
            onChange={(e) => setTexts((v) => ({ ...v, [t.cle]: e.target.value }))}
            rows={t.cle === "regles_evaluation" ? 6 : 3}
            aria-describedby={t.aide ? `${id}-${t.cle}` : undefined}
            className={`rounded-xl border border-filet-champ bg-white px-3 py-2 text-[15px] font-normal text-encre read-only:bg-fond-vide ${focus}`}
          />
          {t.aide && (
            <span id={`${id}-${t.cle}`} className="font-normal text-texte-discret">
              {t.aide}
            </span>
          )}
        </label>
      ))}
      <Refusal id={`${id}-erreur`} message={error} />
      <div className="flex flex-wrap gap-2">
        {editable && (
          <button type="submit" aria-disabled={sending || undefined} className={`${buttonClass} bg-encre text-white hover:bg-encre-douce`}>
            {sending ? "Enregistrement…" : "Enregistrer l'annexe"}
          </button>
        )}
        <button type="button" onClick={back} className={`${buttonClass} border border-encre/10 bg-white text-encre`}>
          {editable ? "Annuler" : "Revenir à l'exercice"}
        </button>
      </div>
    </form>
  );
}
