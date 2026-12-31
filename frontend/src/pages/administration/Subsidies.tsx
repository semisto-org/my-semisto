import { useEffect, useId, useRef, useState, type FormEvent, type ReactNode } from "react";
import { useQueryClient } from "@tanstack/react-query";
import { Link, useNavigate, useSearchParams } from "react-router";
import { searchContacts, searchProjects, euros, refusalMessage, refusalOf } from "../../api/administration";
import {
  subsidyField,
  createSubsidy,
  detachRecord,
  editSubsidy,
  linkRecords,
  deleteSubsidy,
  useSubsidy,
  useSubsidies,
  type SubsidyRecord,
  type SubsidyRow,
  type SubsidyList,
  type SubsidyDocument,
  type SubsidyInput,
  type SubsidyKind,
} from "../../api/administrationSubsidies";
import { button as buttonClass, card as cardClass, focus } from "../academy/AcademyLayout";
import { AdministrationFrame, useAdministrationLens } from "./AdministrationLayout";
import { SearchedChoice } from "./SearchSelect";
import { field as fieldClass, labelClass, secondary as secondaryClass } from "./ExpenseForm";
import {
  RecordLoading,
  Close,
  OpenDetail,
  Deletion,
  withIt as withBase,
  editableFields,
  day,
  link as linkClass,
  useRecordTable,
  useRecordTitle,
  type Go,
  type Cells,
  type Screen,
} from "./SharedRecords";
import { Table, type DefinitionColumn } from "./Table";
import { SideDrawer } from "../../ui/Drawer";

// v2 (A23) : les Subsides d'Administratif (v1 `administratio/subsidies`). Les
// subsides d'UNE structure, accordés, reçus, à recevoir, justifiés et à
// justifier, avec l'échéance du rapport de justification ; le tableau aux
// colonnes choisies, six cellules qui se modifient sur place comme en v1
// (intitulé, référence, état, montant accordé, décision, rapport). Le tiroir
// (`?record=`) montre le subside : ses chiffres, ses faits, ses tranches
// (recettes) et ses dépenses justifiées, qu'on relie ou détache ; il s'y
// modifie (`mode=edit`) et s'y supprime. `?record=new` en crée un.

const SCREEN: Screen = {
  base: "/administration/subsidies",
  singulier: "subside",
  plural: "subsides",
  Name: "Subside",
  search_query: "",
  empty: "",
  masculin: true,
};
const withIt = (params: URLSearchParams, changes: Record<string, string | null>) => withBase(SCREEN.base, params, changes);
// « 12500,5 », tel qu'on le retape.
const entered = (cents: number) => (cents / 100).toFixed(2).replace(".", ",").replace(/,00$/, "");

const STATUSES: Record<string, string> = {
  requested: "bg-tuile-ble text-ton-attention",
  granted: "bg-tuile-pousse text-ton-succes",
  refused: "bg-encre/7 text-encre-douce",
  closed: "bg-tuile-lavande text-prune",
};
const REPORTS: Record<string, string> = {
  done: "text-ton-succes",
  late: "font-bold text-ton-erreur",
  soon: "font-bold text-ton-attention",
  later: "text-encre-douce",
};
const KINDS: Record<SubsidyKind, { title: string; help: string; empty: string; link: string; caption: string; screen: string }> = {
  installments: {
    title: "Tranches reçues",
    help: "Les recettes qui versent le subside. Une recette confirmée mais pas encore encaissée compte comme annoncée.",
    empty: "Aucune tranche reliée.",
    link: "Relier des recettes",
    caption: "Recettes de la structure, sans subside",
    screen: "/administration/revenues",
  },
  expenses: {
    title: "Dépenses justifiées",
    help: "Les dépenses présentées au pouvoir subsidiant (HTVA). Sont proposées celles de la période couverte, celles du projet ou du pôle du subside d'abord.",
    empty: "Aucune dépense reliée.",
    link: "Relier des dépenses",
    caption: "Dépenses de la structure, sans subside",
    screen: "/administration/expenses",
  },
};

export function Subsidies() {
  const [params] = useSearchParams();
  const navigate = useNavigate();
  const lens = useAdministrationLens();
  const query = useSubsidies(params, lens === true);
  const fresh = params.get("record") === "new";
  const record = fresh ? null : Number(params.get("record")) || null;
  const edit = params.get("mode") === "edit";
  const t = useRecordTable<SubsidyRow>({
    screen: SCREEN,
    list: query.data,
    key: "subsides",
    recordKey: "subside",
    saveField: subsidyField,
    name: (d) => d.title,
  });
  const cell: Cells<SubsidyRow, SubsidyList> = { ...t.cellule, options: query.data ?? null };

  return (
    <AdministrationFrame
      title="Subsides"
      screen="subsidies"
      lens={lens}
      query={query}
      structureRequired
      subtitle={(l) => l.subtitle}
      actions={() => (
        <Link to={withIt(params, { record: "new", mode: null })} className={`${buttonClass.replace("rounded-full", "rounded-icone")} bg-vert-action text-white hover:bg-vert-action-fort`}>
          <span aria-hidden="true">+</span>Nouveau subside
        </Link>
      )}
    >
      {(l) => (
        <div className="flex min-w-0 flex-col gap-4" aria-busy={query.isPlaceholderData || undefined}>
          <p role="status" className="sr-only">
            {query.isPlaceholderData ? "Mise à jour de la liste…" : ""}
          </p>
          <p role="status" className="sr-only" data-testid="annonce">
            {t.announcement}
          </p>
          <p className="m-0 text-sm text-encre-douce" data-testid="en-cours">
            Subsides accordés : accordé <strong className="tabular-nums text-encre">{euros(l.in_progress.granted_cents)}</strong> · reçu{" "}
            <strong className="tabular-nums text-encre">{euros(l.in_progress.received_cents)}</strong> · à recevoir{" "}
            <strong className="tabular-nums text-encre">{euros(l.in_progress.to_receive_cents)}</strong>
            <span className="block text-xs text-texte-discret">{l.help}</span>
          </p>
          {l.rows.length === 0 ? (
            <p className={`${cardClass} m-0 p-6 text-encre-douce`} data-testid="liste-vide">
              {l.empty}
            </p>
          ) : (
            <Table<SubsidyRow>
              caption="Subsides"
              columns={l.columns}
              definitions={definitions(l, params, cell)}
              rows={l.rows}
              itemKey={(d) => d.id}
              current={record}
              labelFooter={`Total · ${l.totals.number === 1 ? "1 subside" : `${l.totals.number} subsides`}`}
              onColumns={t.setColumns}
              onOpen={(d) => navigate(withIt(params, { record: String(d.id), mode: null }))}
              open_action={(d) => <OpenDetail to={withIt(params, { record: String(d.id), mode: null })} name={d.title} />}
            />
          )}
          {(record !== null || fresh) && (
            <SubsidyDrawer
              id={record}
              edit={edit}
              list={l}
              title={l.rows.find((d) => d.id === record)?.title ?? null}
              go={(changes) => navigate(withIt(params, { mode: null, ...changes }), { replace: true })}
              announce={t.setAnnouncement}
              onClose={t.closeDrawer}
              onDeleted={t.deleted}
              return_to={t.return_to}
            />
          )}
        </div>
      )}
    </AdministrationFrame>
  );
}

// ── Les colonnes ─────────────────────────────────────────────────────────────

function Status({ status: status }: { status: { key: string; label: string } }) {
  return <span className={`inline-flex rounded-full px-2.5 py-0.5 text-xs font-bold ${STATUSES[status.key] ?? STATUSES.requested}`}>{status.label}</span>;
}

function Report({ d }: { d: { report: SubsidyRow["report"] } }) {
  return d.report ? (
    <span className={`text-xs ${REPORTS[d.report.state]}`} data-condition={d.report.state}>
      {d.report.label}
    </span>
  ) : null;
}

// Les cellules de la v1 (`CHAMPS_EN_LIGNE`) : intitulé, référence, état,
// montant accordé, date de décision et échéance du rapport. Le reste se lit.
function definitions(
  list: SubsidyList,
  params: URLSearchParams,
  cell: Cells<SubsidyRow, SubsidyList>,
): Record<string, DefinitionColumn<SubsidyRow>> {
  const editable = editableFields<SubsidyRow>(list.columns.labels, cell);
  const amount = (key: keyof SubsidyRow, accent = false) => ({
    right: true,
    render: (d: SubsidyRow) => (
      <span className={`tabular-nums ${accent && (d[key] as number) > 0 ? "font-bold text-ton-attention" : "text-encre-douce"}`}>{euros(d[key] as number)}</span>
    ),
    total: euros(list.totals[key as keyof SubsidyList["totals"]] as number),
  });
  return {
    title: {
      render: editable(
        "title",
        "title",
        (d) => (
          <Link
            to={withIt(params, { record: String(d.id), mode: null })}
            className={`inline-flex min-h-11 min-w-11 items-center font-bold text-encre underline decoration-encre/30 underline-offset-2 hover:decoration-prune ${focus}`}
          >
            {d.title}
          </Link>
        ),
        (d) => d.title,
        { type: "texte" },
        { trigger: "crayon" },
      ),
    },
    funder: { render: (d) => d.funder && <span className="block max-w-52 truncate text-encre-douce">{d.funder}</span> },
    reference: {
      render: editable(
        "reference",
        "reference",
        (d) => d.reference && <span className="font-mono text-xs text-encre-douce">{d.reference}</span>,
        (d) => d.reference ?? "",
        { type: "texte" },
      ),
    },
    project: { render: (d) => d.project && <span className="block max-w-52 truncate text-encre-douce">{d.project.name}</span> },
    pole: { render: (d) => d.pole && <span className="text-xs text-encre-douce">{d.pole}</span> },
    status: {
      render: editable(
        "status",
        "status",
        (d) => <Status status={d.status} />,
        (d) => d.status.key,
        { type: "choix", options: list.options.statuses },
      ),
    },
    granted: {
      right: true,
      render: editable(
        "granted",
        "granted",
        (d) => <span className="font-bold tabular-nums text-encre">{euros(d.granted_cents)}</span>,
        (d) => entered(d.granted_cents),
        { type: "montant" },
      ),
      total: euros(list.totals.granted_cents),
    },
    received: amount("received_cents"),
    to_receive: amount("to_receive_cents", true),
    justified: amount("justified_cents"),
    to_justify: amount("to_justify_cents"),
    decided_on: {
      render: editable(
        "decided_on",
        "decided_on",
        (d) => day(d.decided_on),
        (d) => d.decided_on ?? "",
        { type: "date" },
      ),
    },
    report: {
      render: editable(
        "report",
        "report_due_on",
        (d) => <Report d={d} />,
        (d) => d.report_due_on ?? "",
        { type: "date" },
      ),
    },
  };
}

// ── Le tiroir ────────────────────────────────────────────────────────────────

function SubsidyDrawer({
  id,
  edit: edit,
  list: list,
  title: title,
  go,
  announce,
  onClose,
  onDeleted,
  return_to: back,
}: {
  id: number | null;
  edit: boolean;
  list: SubsidyList;
  title: string | null;
  go: Go;
  announce: (text: string) => void;
  onClose: () => void;
  onDeleted: (id: number) => void;
  return_to: () => HTMLElement | null;
}) {
  const query = useSubsidy(id);
  const titleId = useId();
  const form = id === null || edit;
  return (
    <SideDrawer titleId={titleId} onClose={onClose} return_to={back}>
      {form && (id === null || query.data) ? (
        <Form
          record_sheet={id === null ? null : query.data!}
          list={list}
          titleId={titleId}
          onClose={onClose}
          onCancel={() => (id === null ? onClose() : go({ record: String(id) }))}
          onSaved={(record, message) => {
            announce(message);
            go({ record: String(record.id) });
          }}
        />
      ) : query.data ? (
        <RecordView record_sheet={query.data} titleId={titleId} go={go} announce={announce} onClose={onClose} onDeleted={() => onDeleted(query.data!.id)} />
      ) : (
        <RecordLoading
          titleId={titleId}
          title={title ?? "Subside"}
          error={query.isError ? "Impossible de charger ce subside." : null}
          onClose={onClose}
        />
      )}
    </SideDrawer>
  );
}

function RecordView({
  record_sheet: record,
  titleId,
  go,
  announce,
  onClose,
  onDeleted,
}: {
  record_sheet: SubsidyRecord;
  titleId: string;
  go: Go;
  announce: (text: string) => void;
  onClose: () => void;
  onDeleted: () => void;
}) {
  const title = useRecordTitle();
  const nb = record.installments.length + record.expenses.length;
  const confirmation =
    nb === 0
      ? "Supprimer ce subside ? Aucune pièce n'y est reliée."
      : nb === 1
        ? "Supprimer ce subside ? La pièce reliée reste en compta, sans subside."
        : `Supprimer ce subside ? Les ${nb} pièces reliées restent en compta, sans subside.`;
  const dt = "text-xs font-bold text-texte-discret";
  const done: [string, ReactNode][] = [
    ["Décision", day(record.decided_on)],
    ["Période couverte", record.period_starts_on && record.period_ends_on ? `du ${day(record.period_starts_on)} au ${day(record.period_ends_on)}` : null],
    // Le projet financé s'ouvre, comme le lien de la fiche v1.
    ["Projet", record.project ? <Link to={`/projects/${record.project.id}`} className={`inline-flex min-h-11 items-center ${linkClass}`}>{record.project.name}</Link> : null],
    ["Pôle", record.pole],
    ["Structure", record.structure.name],
  ];
  return (
    <article className="flex flex-col" data-testid="fiche-subside">
      <header className="sticky top-0 z-10 border-b border-encre/7 bg-white px-6 pb-4 pt-[max(1rem,env(safe-area-inset-top))]">
        <div className="flex flex-wrap items-center gap-2 text-xs text-encre-douce">
          <Status status={record.status} />
          <span className="min-w-0 truncate">{[record.funder, record.reference].filter(Boolean).join(" · ")}</span>
          <span className="ml-auto">
            <Close onClose={onClose} />
          </span>
        </div>
        <h2 id={titleId} ref={title} tabIndex={-1} className="m-0 mt-1 text-lg font-black text-encre focus:outline-none">
          {record.title}
        </h2>
        <div className="mt-3">
          <button
            type="button"
            onClick={() => go({ record: String(record.id), mode: "edit" })}
            className={`${buttonClass} bg-encre text-white hover:bg-encre-douce`}
          >
            Modifier
          </button>
        </div>
      </header>
      <div className="flex flex-col gap-6 px-6 py-5">
        <dl className="m-0 grid grid-cols-2 gap-3" data-testid="chiffres">
          {(
            [
              ["Accordé", record.granted_cents, null],
              ["Reçu", record.received_cents, record.announced_cents > 0 ? `+ ${euros(record.announced_cents)} annoncés` : null],
              ["À recevoir", record.to_receive_cents, null],
              ["Dépenses justifiées", record.justified_cents, `${euros(record.to_justify_cents)} restent à justifier`],
            ] as [string, number, string | null][]
          ).map(([label, cents, help]) => (
            <div key={label} className="rounded-2xl border border-encre/10 bg-white p-3">
              <dt className={dt}>{label}</dt>
              <dd className="m-0 mt-1 text-xl font-black tabular-nums text-encre">{euros(cents)}</dd>
              {help && <dd className="m-0 text-xs text-texte-discret">{help}</dd>}
            </div>
          ))}
        </dl>
        <dl className="m-0 grid gap-x-6 gap-y-2 text-sm sm:grid-cols-2" data-testid="faits">
          {done
            .filter(([, v]) => v)
            .map(([label, value]) => (
              <div key={label}>
                <dt className={dt}>{label}</dt>
                <dd className="m-0 text-encre">{value}</dd>
              </div>
            ))}
          <div>
            <dt className={dt}>Justification</dt>
            <dd className="m-0">{record.report ? <Report d={record} /> : <span className="text-texte-discret">Pas d'échéance</span>}</dd>
          </div>
        </dl>
        {record.notes && <p className="m-0 whitespace-pre-line text-sm text-encre-douce">{record.notes}</p>}
        <LinkedRecords record_sheet={record} kind="installments" announce={announce} />
        <LinkedRecords record_sheet={record} kind="expenses" announce={announce} />
        <Deletion
          screen={SCREEN}
          record_sheet={{ id: record.id, label: record.title, deletion: { possible: true, reason_required: false, refusal: null } }}
          delete_item={(id) => deleteSubsidy(id)}
          explanation={confirmation}
          announce={announce}
          onDeleted={onDeleted}
        />
      </div>
    </article>
  );
}

// Les tranches ou les dépenses reliées, Détacher sur chacune, et le geste qui
// en relie d'autres (les pièces de la structure, sans subside, comme la v1).
function LinkedRecords({ record_sheet: record, kind: kind, announce }: { record_sheet: SubsidyRecord; kind: SubsidyKind; announce: (text: string) => void }) {
  const client = useQueryClient();
  const s = KINDS[kind];
  const records = record[kind];
  const candidates = record.candidates[kind];
  const id = useId();
  // Le geste ouvert : détacher une pièce, ou relier.
  const [gesture, setAction] = useState<number | "relier" | null>(null);
  const [back, setBack] = useState<number | "relier" | null>(null);
  const [checkmarks, setCheckmarks] = useState<number[]>([]);
  const [sending, setSending] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [nbRefusal, setNbRefusal] = useState(0);
  const buttons = useRef<Record<string, HTMLButtonElement | null>>({});
  const title = useRef<HTMLHeadingElement>(null);
  const alert = useRef<HTMLParagraphElement>(null);
  const confirm = useRef<HTMLButtonElement>(null);
  const first = useRef<HTMLInputElement>(null);

  // Ouvert : le focus va à « Détacher » (une confirmation sans champ), ou à la
  // première case à cocher.
  useEffect(() => {
    if (gesture === "relier") first.current?.focus();
    else if (gesture !== null) confirm.current?.focus();
  }, [gesture]);
  // Refermé : au bouton qui l'avait ouvert s'il est encore là, sinon au titre de la section.
  useEffect(() => {
    if (gesture !== null || back === null) return;
    const b = buttons.current[String(back)];
    (b?.isConnected ? b : title.current)?.focus();
    setBack(null);
  }, [gesture, back, record]);
  useEffect(() => {
    if (nbRefusal) alert.current?.focus();
  }, [nbRefusal]);

  const close = (g: number | "relier") => {
    setAction(null);
    setBack(g);
    setCheckmarks([]);
  };
  // `garder` : un geste en partie réussi garde l'annonce de ce qui a abouti.
  const refuse = (message: string, keep = false) => {
    if (!keep) announce("");
    setError(message);
    setNbRefusal((n) => n + 1);
  };
  const act = async (
    g: number | "relier",
    action: () => Promise<{ subsidy: SubsidyRecord; message: string; refusal?: { name: string; messages: string[] }[] }>,
  ) => {
    if (sending) return;
    setSending(true);
    setError(null);
    try {
      const r = await action();
      client.setQueryData(["administratif", "subside", record.id], r.subsidy);
      void client.invalidateQueries({ queryKey: ["administratif", "subsides"] });
      void client.invalidateQueries({ queryKey: ["administratif", kind === "installments" ? "recettes" : "depenses"] });
      announce(r.message);
      close(g);
      // En partie relié : l'alerte (qui prend le focus) redit ce qui a abouti
      // avant ce qui a été refusé.
      if (r.refusal?.length) refuse(`${r.message} ${r.refusal.map((x) => `${x.name} : ${x.messages.join(" ")}`).join(" ")}`, true);
    } catch (e) {
      refuse(refusalMessage(refusalOf(e), "L'opération n'a pas abouti. Réessaie."));
    } finally {
      setSending(false);
    }
  };
  const link = (e: FormEvent) => {
    e.preventDefault();
    if (!checkmarks.length) return refuse("Coche au moins une pièce à relier.");
    void act("relier", () => linkRecords(record.id, kind, checkmarks));
  };
  const row = (p: SubsidyDocument) => (
    <>
      <span className="tabular-nums text-encre-douce">{day(p.date)}</span> <span className="text-encre">{p.name}</span>{" "}
      <span className="font-mono text-xs text-texte-discret">{p.reference}</span>
    </>
  );

  return (
    <section aria-labelledby={`${id}-titre`} data-testid={`pieces-${kind}`}>
      <h3 id={`${id}-titre`} ref={title} tabIndex={-1} className="m-0 text-sm font-black text-encre focus:outline-none">
        {s.title}
      </h3>
      <p className="m-0 mt-1 text-xs text-texte-discret">{s.help}</p>
      {error && (
        <p
          key={nbRefusal}
          ref={alert}
          tabIndex={-1}
          role="alert"
          className="m-0 mt-2 rounded-xl bg-tuile-rose px-3 py-2 text-sm text-ton-erreur focus:outline-none"
          data-testid="erreur-pieces"
        >
          {error}
        </p>
      )}
      {records.length === 0 ? (
        <p className="m-0 mt-2 text-sm text-texte-discret">{s.empty}</p>
      ) : (
        <ul className="m-0 mt-2 list-none divide-y divide-encre/7 rounded-2xl border border-encre/10 p-0">
          {records.map((p) => (
            <li key={p.id} className="flex flex-col gap-2 px-3 py-2 text-sm" data-testid="piece-reliee">
              <div className="flex items-start justify-between gap-3">
                <span className="min-w-0">
                  <span className="tabular-nums text-encre-douce">{day(p.date)}</span>{" "}
                  <Link to={`${s.screen}?record=${p.id}`} className={`inline-flex min-h-11 items-center ${linkClass}`}>
                    {p.name}
                  </Link>{" "}
                  <span className="font-mono text-xs text-texte-discret">{p.reference}</span>
                  {p.received === false && <span className="ml-1 rounded-full bg-tuile-ble px-2 py-0.5 text-xs font-bold text-ton-attention">annoncée</span>}
                  {p.subsidies_section === false && <span className="ml-1 block text-xs text-ton-erreur">rubrique légale autre que « subsides »</span>}
                </span>
                <span className="flex flex-none items-center gap-1">
                  <span className="tabular-nums text-encre">{euros(p.amount_cents)}</span>
                  {gesture !== p.id && (
                    <button
                      type="button"
                      ref={(b) => {
                        buttons.current[String(p.id)] = b;
                      }}
                      aria-label={`Détacher « ${p.name} » du subside`}
                      onClick={() => {
                        setError(null);
                        setAction(p.id);
                      }}
                      className={`inline-flex h-11 w-11 items-center justify-center rounded-lg text-texte-discret hover:bg-tuile-rose hover:text-alerte ${focus}`}
                    >
                      <span aria-hidden="true" className="text-lg leading-none">
                        ×
                      </span>
                    </button>
                  )}
                </span>
              </div>
              {gesture === p.id && (
                <div className="flex flex-col gap-2 rounded-xl bg-tuile-rose p-3" data-testid="confirmer-detacher">
                  <p className="m-0 text-sm text-encre">Détacher « {p.name} » du subside ? La pièce reste en compta.</p>
                  <div className="flex flex-wrap gap-2">
                    <button
                      ref={confirm}
                      type="button"
                      aria-disabled={sending || undefined}
                      onClick={() => void act(p.id, () => detachRecord(record.id, kind, p.id))}
                      className={`${buttonClass} border-2 border-alerte bg-white text-alerte aria-disabled:opacity-60`}
                    >
                      {sending ? "Détachement…" : "Détacher"}
                    </button>
                    <button type="button" onClick={() => close(p.id)} className={secondaryClass}>
                      Annuler
                    </button>
                  </div>
                </div>
              )}
            </li>
          ))}
        </ul>
      )}
      {candidates.length > 0 &&
        (gesture === "relier" ? (
          <form onSubmit={link} noValidate className="mt-3 flex flex-col gap-3" data-testid={`relier-${kind}`}>
            <fieldset className="m-0 border-0 p-0">
              <legend className="mb-2 text-xs font-bold text-texte-discret">{s.caption}</legend>
              <ul className="m-0 max-h-80 list-none overflow-y-auto rounded-2xl border border-encre/10 p-0">
                {candidates.map((p, i) => (
                  <li key={p.id} className="border-b border-encre/7 last:border-0">
                    <label className="flex min-h-11 cursor-pointer items-center gap-3 px-3 py-2 text-sm">
                      <input
                        ref={i === 0 ? first : undefined}
                        type="checkbox"
                        checked={checkmarks.includes(p.id)}
                        onChange={(e) => setCheckmarks((c) => (e.target.checked ? [...c, p.id] : c.filter((x) => x !== p.id)))}
                        className={`h-5 w-5 flex-none ${focus}`}
                      />
                      <span className="min-w-0 flex-1">
                        {row(p)}
                        {(p.category || p.subsidies_section) && (
                          <span className="block text-xs text-texte-discret">
                            {[p.category, p.subsidies_section ? "rubrique subsides" : null].filter(Boolean).join(" · ")}
                          </span>
                        )}
                      </span>
                      <span className="flex-none tabular-nums text-encre">{euros(p.amount_cents)}</span>
                    </label>
                  </li>
                ))}
              </ul>
            </fieldset>
            <div className="flex flex-wrap gap-2">
              <button
                type="submit"
                aria-disabled={sending || undefined}
                className={`${buttonClass} bg-encre text-white hover:bg-encre-douce aria-disabled:opacity-60`}
              >
                {sending ? "Envoi…" : "Relier au subside"}
              </button>
              <button type="button" onClick={() => close("relier")} className={secondaryClass}>
                Annuler
              </button>
            </div>
          </form>
        ) : (
          <button
            type="button"
            ref={(b) => {
              buttons.current.link = b;
            }}
            onClick={() => {
              setError(null);
              setAction("relier");
            }}
            className={`mt-2 inline-flex min-h-11 items-center text-sm ${linkClass}`}
          >
            {s.link}
          </button>
        ))}
    </section>
  );
}

// ── Le formulaire ────────────────────────────────────────────────────────────

// Les champs du modèle, dans l'ordre du formulaire (le premier en faute prend le focus).
const ORDER = ["title", "granted_euros", "decided_on", "period_starts_on", "period_ends_on", "report_due_on", "reported_on"] as const;
type FieldForm = (typeof ORDER)[number];
const ALIAS: Record<string, FieldForm> = { granted_cents: "granted_euros" };

function Form({
  record_sheet: record,
  list: list,
  titleId,
  onClose,
  onCancel,
  onSaved,
}: {
  record_sheet: SubsidyRecord | null;
  list: SubsidyList;
  titleId: string;
  onClose: () => void;
  onCancel: () => void;
  onSaved: (record: SubsidyRecord, message: string) => void;
}) {
  const client = useQueryClient();
  const title = useRecordTitle();
  const id = useId();
  const structure = list.context.structure?.id ?? list.options.structures[0]?.id ?? null;
  const [v, setV] = useState<SubsidyInput>(() => ({
    title: record?.title ?? "",
    structure_id: String(record?.structure.id ?? structure ?? ""),
    funder_id: record?.funder_id ? String(record.funder_id) : "",
    funder_name: record && !record.funder_id ? (record.funder_name ?? "") : "",
    reference: record?.reference ?? "",
    status: record?.status.key ?? "granted",
    granted_euros: record && record.granted_cents > 0 ? entered(record.granted_cents) : "",
    decided_on: record?.decided_on ?? "",
    period_starts_on: record?.period_starts_on ?? "",
    period_ends_on: record?.period_ends_on ?? "",
    report_due_on: record?.report_due_on ?? "",
    reported_on: record?.reported_on ?? "",
    project_id: record?.project_id ? String(record.project_id) : "",
    pole_id: record?.pole_id ? String(record.pole_id) : "",
    notes: record?.notes ?? "",
  }));
  const [labels, setLabels] = useState({ funder: record?.funder_id ? record.funder : null, project: record?.project?.name ?? null });
  const [sending, setSending] = useState(false);
  const [errors, setErrors] = useState<Partial<Record<FieldForm, string>>>({});
  const [general, setGeneral] = useState<string | null>(null);
  const [refusal, setRefusal] = useState(0);
  const [announcement, setAnnouncement] = useState("");
  const fields = useRef<Partial<Record<FieldForm, HTMLInputElement | null>>>({});
  const summary = useRef<HTMLParagraphElement>(null);
  useEffect(() => {
    if (!refusal) return;
    const first = ORDER.find((c) => errors[c] && fields.current[c]?.isConnected);
    (first ? fields.current[first] : summary.current)?.focus();
  }, [refusal]); // eslint-disable-line react-hooks/exhaustive-deps

  const set = (key: keyof SubsidyInput, value: string) => setV((x) => ({ ...x, [key]: value }));
  const refuse = (byField: Partial<Record<FieldForm, string>>, other: string | null) => {
    setErrors(byField);
    setGeneral(other);
    const all = [...ORDER.flatMap((c) => (byField[c] ? [byField[c]] : [])), ...(other ? [other] : [])].join(" ");
    // Une espace insécable alterne : un même refus redit se réannonce.
    setAnnouncement((a) => (a.endsWith(" ") ? all : `${all} `));
    setRefusal((n) => n + 1);
  };

  const send = async (e: FormEvent) => {
    e.preventDefault();
    if (sending) return;
    if (!v.title.trim()) return refuse({ title: "Indique l'intitulé." }, null);
    setSending(true);
    try {
      const r = record ? await editSubsidy(record.id, v) : await createSubsidy(v);
      client.setQueryData(["administratif", "subside", r.subsidy.id], r.subsidy);
      void client.invalidateQueries({ queryKey: ["administratif", "subsides"] });
      onSaved(r.subsidy, r.message);
    } catch (err) {
      const r = refusalOf(err);
      if (r.code !== "invalid") return refuse({}, refusalMessage(r));
      const byField: Partial<Record<FieldForm, string>> = {};
      const other: string[] = [];
      for (const [key, messages] of Object.entries(r.fields ?? {})) {
        const c = ALIAS[key] ?? (ORDER as readonly string[]).find((x) => x === key);
        if (c) byField[c as FieldForm] = [byField[c as FieldForm], ...messages].filter(Boolean).join(" ");
        else other.push(...messages);
      }
      refuse(byField, other.length ? other.join(" ") : Object.keys(byField).length ? null : refusalMessage(r));
    } finally {
      setSending(false);
    }
  };

  const properties = (c: FieldForm) => ({
    ref: (el: HTMLInputElement | null) => {
      fields.current[c] = el;
    },
    value: v[c],
    onChange: (e: { target: { value: string } }) => set(c, e.target.value),
    "aria-invalid": errors[c] ? true : undefined,
    "aria-describedby": errors[c] ? `${id}-${c}` : undefined,
    className: `${fieldClass} ${errors[c] ? "border-alerte" : "border-filet-champ"}`,
  });
  const message = (c: FieldForm) =>
    errors[c] ? (
      <span id={`${id}-${c}`} className="text-xs font-normal text-alerte">
        {errors[c]}
      </span>
    ) : null;
  const date = (c: FieldForm, label: string) => (
    <label className={labelClass}>
      {label}
      <input type="date" {...properties(c)} />
      {message(c)}
    </label>
  );

  return (
    <form noValidate onSubmit={(e) => void send(e)} className="flex flex-col gap-4 p-6" data-testid="formulaire-subside">
      <div className="flex items-start justify-between gap-2">
        <h2 id={titleId} ref={title} tabIndex={-1} className="m-0 text-lg font-black text-encre focus:outline-none">
          {record ? `Modifier « ${record.title} »` : "Nouveau subside"}
        </h2>
        <Close onClose={onClose} />
      </div>
      <p className="m-0 text-xs text-texte-discret">La décision d'octroi : qui, combien, pour quelle période, et quand rendre la justification.</p>
      <p className="sr-only" aria-live="assertive" data-testid="annonce-refus">
        {announcement}
      </p>
      {general && (
        <p ref={summary} tabIndex={-1} className="m-0 rounded-xl bg-tuile-rose px-4 py-3 text-sm text-ton-erreur focus:outline-none" data-testid="erreur-subside">
          {general}
        </p>
      )}
      <label className={labelClass}>
        Intitulé
        <input type="text" placeholder="ex. Appel à projets Biodiversité 2026" {...properties("title")} />
        {message("title")}
      </label>
      <div className="flex flex-col gap-1">
        <span className="text-xs font-bold text-texte-discret">Pouvoir subsidiant</span>
        <SearchedChoice
          value={v.funder_id}
          chosenLabel={labels.funder}
          search={searchContacts}
          empty="Aucun contact"
          label="Pouvoir subsidiant"
          onChoose={(key, label) => {
            setV((x) => ({ ...x, funder_id: key, funder_name: key ? "" : x.funder_name }));
            setLabels((l) => ({ ...l, funder: label }));
          }}
        />
      </div>
      {!v.funder_id && (
        <label className={labelClass}>
          Nom du pouvoir subsidiant (s'il n'est pas dans les contacts)
          <input type="text" value={v.funder_name} onChange={(e) => set("funder_name", e.target.value)} className={`${fieldClass} border-filet-champ`} />
        </label>
      )}
      <div className="grid gap-4 sm:grid-cols-2">
        <label className={labelClass}>
          Référence du dossier
          <input
            type="text"
            value={v.reference}
            placeholder="ex. SPW-ARNE/2026/123"
            onChange={(e) => set("reference", e.target.value)}
            className={`${fieldClass} border-filet-champ`}
          />
        </label>
        {list.options.structures.length > 1 && (
          <label className={labelClass}>
            Structure
            <select value={v.structure_id} onChange={(e) => set("structure_id", e.target.value)} className={`${fieldClass} border-filet-champ`}>
              {list.options.structures.map((s) => (
                <option key={s.id} value={String(s.id)}>
                  {s.name}
                </option>
              ))}
            </select>
          </label>
        )}
        <label className={labelClass}>
          État
          <select value={v.status} onChange={(e) => set("status", e.target.value)} className={`${fieldClass} border-filet-champ`}>
            {list.options.statuses.map((o) => (
              <option key={o.key} value={o.key}>
                {o.label}
              </option>
            ))}
          </select>
        </label>
        <label className={labelClass}>
          Montant accordé (€)
          <input type="text" inputMode="decimal" placeholder="0" {...properties("granted_euros")} />
          {message("granted_euros")}
        </label>
        {date("decided_on", "Date de la décision")}
        {date("period_starts_on", "Début de la période couverte")}
        {date("period_ends_on", "Fin de la période couverte")}
        {date("report_due_on", "Justification à rendre pour le")}
        {date("reported_on", "Justification rendue le")}
      </div>
      <div className="flex flex-col gap-1">
        <span className="text-xs font-bold text-texte-discret">Projet financé</span>
        <SearchedChoice
          value={v.project_id}
          chosenLabel={labels.project}
          search={(q, signal) => searchProjects(q, signal)}
          empty="Aucun"
          label="Projet financé"
          onChoose={(key, label) => {
            set("project_id", key);
            setLabels((l) => ({ ...l, project: label }));
          }}
        />
      </div>
      <label className={labelClass}>
        Pôle
        <select value={v.pole_id} onChange={(e) => set("pole_id", e.target.value)} className={`${fieldClass} border-filet-champ`}>
          <option value="">Aucun</option>
          {list.options.poles.map((o) => (
            <option key={o.key} value={o.key}>
              {o.label}
            </option>
          ))}
        </select>
      </label>
      <label className={labelClass}>
        Notes
        <textarea
          rows={3}
          value={v.notes}
          placeholder="Conditions, dépenses éligibles, contact chez le bailleur…"
          onChange={(e) => set("notes", e.target.value)}
          className={`min-h-11 w-full rounded-xl border border-filet-champ bg-white px-3 py-2 text-[15px] font-normal text-encre ${focus}`}
        />
      </label>
      <div className="flex flex-wrap gap-2">
        <button type="submit" aria-disabled={sending || undefined} className={`${buttonClass} bg-encre text-white hover:bg-encre-douce aria-disabled:opacity-60`}>
          {sending ? "Enregistrement…" : "Enregistrer"}
        </button>
        <button type="button" onClick={onCancel} className={secondaryClass}>
          Annuler
        </button>
      </div>
    </form>
  );
}
