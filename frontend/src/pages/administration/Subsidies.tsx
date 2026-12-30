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
  recherche: "",
  vide: "",
  masculin: true,
};
const withIt = (params: URLSearchParams, changements: Record<string, string | null>) => withBase(SCREEN.base, params, changements);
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
const KINDS: Record<SubsidyKind, { titre: string; aide: string; vide: string; link: string; legende: string; screen: string }> = {
  installments: {
    titre: "Tranches reçues",
    aide: "Les recettes qui versent le subside. Une recette confirmée mais pas encore encaissée compte comme annoncée.",
    vide: "Aucune tranche reliée.",
    link: "Relier des recettes",
    legende: "Recettes de la structure, sans subside",
    screen: "/administration/revenues",
  },
  expenses: {
    titre: "Dépenses justifiées",
    aide: "Les dépenses présentées au pouvoir subsidiant (HTVA). Sont proposées celles de la période couverte, celles du projet ou du pôle du subside d'abord.",
    vide: "Aucune dépense reliée.",
    link: "Relier des dépenses",
    legende: "Dépenses de la structure, sans subside",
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
    liste: query.data,
    cle: "subsides",
    recordKey: "subside",
    saveField: subsidyField,
    nom: (d) => d.title,
  });
  const cell: Cells<SubsidyRow, SubsidyList> = { ...t.cellule, options: query.data ?? null };

  return (
    <AdministrationFrame
      titre="Subsides"
      screen="subsidies"
      lentille={lens}
      query={query}
      structureRequired
      subtitle={(l) => l.sous_titre}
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
            {t.annonce}
          </p>
          <p className="m-0 text-sm text-encre-douce" data-testid="en-cours">
            Subsides accordés : accordé <strong className="tabular-nums text-encre">{euros(l.en_cours.granted_cents)}</strong> · reçu{" "}
            <strong className="tabular-nums text-encre">{euros(l.en_cours.received_cents)}</strong> · à recevoir{" "}
            <strong className="tabular-nums text-encre">{euros(l.en_cours.to_receive_cents)}</strong>
            <span className="block text-xs text-texte-discret">{l.aide}</span>
          </p>
          {l.lignes.length === 0 ? (
            <p className={`${cardClass} m-0 p-6 text-encre-douce`} data-testid="liste-vide">
              {l.vide}
            </p>
          ) : (
            <Table<SubsidyRow>
              legende="Subsides"
              colonnes={l.colonnes}
              definitions={definitions(l, params, cell)}
              lignes={l.lignes}
              cle={(d) => d.id}
              current={record}
              labelFooter={`Total · ${l.totaux.nombre === 1 ? "1 subside" : `${l.totaux.nombre} subsides`}`}
              onColumns={t.setColumns}
              onOpen={(d) => navigate(withIt(params, { record: String(d.id), mode: null }))}
              ouvrir={(d) => <OpenDetail to={withIt(params, { record: String(d.id), mode: null })} nom={d.title} />}
            />
          )}
          {(record !== null || fresh) && (
            <SubsidyDrawer
              id={record}
              modifier={edit}
              liste={l}
              titre={l.lignes.find((d) => d.id === record)?.title ?? null}
              go={(changements) => navigate(withIt(params, { mode: null, ...changements }), { replace: true })}
              announce={t.setAnnouncement}
              onClose={t.closeDrawer}
              onDeleted={t.deleted}
              retour={t.retour}
            />
          )}
        </div>
      )}
    </AdministrationFrame>
  );
}

// ── Les colonnes ─────────────────────────────────────────────────────────────

function Status({ statut: status }: { statut: { cle: string; libelle: string } }) {
  return <span className={`inline-flex rounded-full px-2.5 py-0.5 text-xs font-bold ${STATUSES[status.cle] ?? STATUSES.requested}`}>{status.libelle}</span>;
}

function Report({ d }: { d: { report: SubsidyRow["report"] } }) {
  return d.report ? (
    <span className={`text-xs ${REPORTS[d.report.etat]}`} data-condition={d.report.etat}>
      {d.report.libelle}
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
  const editable = editableFields<SubsidyRow>(list.colonnes.libelles, cell);
  const amount = (key: keyof SubsidyRow, accent = false) => ({
    right: true,
    render: (d: SubsidyRow) => (
      <span className={`tabular-nums ${accent && (d[key] as number) > 0 ? "font-bold text-ton-attention" : "text-encre-douce"}`}>{euros(d[key] as number)}</span>
    ),
    total: euros(list.totaux[key as keyof SubsidyList["totaux"]] as number),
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
        (d) => <Status statut={d.status} />,
        (d) => d.status.cle,
        { type: "choix", options: list.options.statuts },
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
      total: euros(list.totaux.granted_cents),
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
  modifier: edit,
  liste: list,
  titre: title,
  go,
  announce,
  onClose,
  onDeleted,
  retour: back,
}: {
  id: number | null;
  modifier: boolean;
  liste: SubsidyList;
  titre: string | null;
  go: Go;
  announce: (text: string) => void;
  onClose: () => void;
  onDeleted: (id: number) => void;
  retour: () => HTMLElement | null;
}) {
  const query = useSubsidy(id);
  const titleId = useId();
  const form = id === null || edit;
  return (
    <SideDrawer titleId={titleId} onClose={onClose} retour={back}>
      {form && (id === null || query.data) ? (
        <Form
          fiche={id === null ? null : query.data!}
          liste={list}
          titleId={titleId}
          onClose={onClose}
          onCancel={() => (id === null ? onClose() : go({ record: String(id) }))}
          onSaved={(record, message) => {
            announce(message);
            go({ record: String(record.id) });
          }}
        />
      ) : query.data ? (
        <RecordView fiche={query.data} titleId={titleId} go={go} announce={announce} onClose={onClose} onDeleted={() => onDeleted(query.data!.id)} />
      ) : (
        <RecordLoading
          titleId={titleId}
          titre={title ?? "Subside"}
          erreur={query.isError ? "Impossible de charger ce subside." : null}
          onClose={onClose}
        />
      )}
    </SideDrawer>
  );
}

function RecordView({
  fiche: record,
  titleId,
  go,
  announce,
  onClose,
  onDeleted,
}: {
  fiche: SubsidyRecord;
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
    ["Structure", record.structure.nom],
  ];
  return (
    <article className="flex flex-col" data-testid="fiche-subside">
      <header className="sticky top-0 z-10 border-b border-encre/7 bg-white px-6 pb-4 pt-[max(1rem,env(safe-area-inset-top))]">
        <div className="flex flex-wrap items-center gap-2 text-xs text-encre-douce">
          <Status statut={record.status} />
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
        <LinkedRecords fiche={record} sorte="installments" announce={announce} />
        <LinkedRecords fiche={record} sorte="expenses" announce={announce} />
        <Deletion
          screen={SCREEN}
          fiche={{ id: record.id, libelle: record.title, suppression: { possible: true, motif_requis: false, refus: null } }}
          supprimer={(id) => deleteSubsidy(id)}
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
function LinkedRecords({ fiche: record, sorte: kind, announce }: { fiche: SubsidyRecord; sorte: SubsidyKind; announce: (text: string) => void }) {
  const client = useQueryClient();
  const s = KINDS[kind];
  const records = record[kind];
  const candidates = record.candidats[kind];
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
    action: () => Promise<{ subside: SubsidyRecord; message: string; refus?: { nom: string; messages: string[] }[] }>,
  ) => {
    if (sending) return;
    setSending(true);
    setError(null);
    try {
      const r = await action();
      client.setQueryData(["administratif", "subside", record.id], r.subside);
      void client.invalidateQueries({ queryKey: ["administratif", "subsides"] });
      void client.invalidateQueries({ queryKey: ["administratif", kind === "installments" ? "recettes" : "depenses"] });
      announce(r.message);
      close(g);
      // En partie relié : l'alerte (qui prend le focus) redit ce qui a abouti
      // avant ce qui a été refusé.
      if (r.refus?.length) refuse(`${r.message} ${r.refus.map((x) => `${x.nom} : ${x.messages.join(" ")}`).join(" ")}`, true);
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
      <span className="tabular-nums text-encre-douce">{day(p.date)}</span> <span className="text-encre">{p.nom}</span>{" "}
      <span className="font-mono text-xs text-texte-discret">{p.reference}</span>
    </>
  );

  return (
    <section aria-labelledby={`${id}-titre`} data-testid={`pieces-${kind}`}>
      <h3 id={`${id}-titre`} ref={title} tabIndex={-1} className="m-0 text-sm font-black text-encre focus:outline-none">
        {s.titre}
      </h3>
      <p className="m-0 mt-1 text-xs text-texte-discret">{s.aide}</p>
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
        <p className="m-0 mt-2 text-sm text-texte-discret">{s.vide}</p>
      ) : (
        <ul className="m-0 mt-2 list-none divide-y divide-encre/7 rounded-2xl border border-encre/10 p-0">
          {records.map((p) => (
            <li key={p.id} className="flex flex-col gap-2 px-3 py-2 text-sm" data-testid="piece-reliee">
              <div className="flex items-start justify-between gap-3">
                <span className="min-w-0">
                  <span className="tabular-nums text-encre-douce">{day(p.date)}</span>{" "}
                  <Link to={`${s.screen}?record=${p.id}`} className={`inline-flex min-h-11 items-center ${linkClass}`}>
                    {p.nom}
                  </Link>{" "}
                  <span className="font-mono text-xs text-texte-discret">{p.reference}</span>
                  {p.recue === false && <span className="ml-1 rounded-full bg-tuile-ble px-2 py-0.5 text-xs font-bold text-ton-attention">annoncée</span>}
                  {p.rubrique_subsides === false && <span className="ml-1 block text-xs text-ton-erreur">rubrique légale autre que « subsides »</span>}
                </span>
                <span className="flex flex-none items-center gap-1">
                  <span className="tabular-nums text-encre">{euros(p.montant_cents)}</span>
                  {gesture !== p.id && (
                    <button
                      type="button"
                      ref={(b) => {
                        buttons.current[String(p.id)] = b;
                      }}
                      aria-label={`Détacher « ${p.nom} » du subside`}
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
                  <p className="m-0 text-sm text-encre">Détacher « {p.nom} » du subside ? La pièce reste en compta.</p>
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
              <legend className="mb-2 text-xs font-bold text-texte-discret">{s.legende}</legend>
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
                        {(p.categorie || p.rubrique_subsides) && (
                          <span className="block text-xs text-texte-discret">
                            {[p.categorie, p.rubrique_subsides ? "rubrique subsides" : null].filter(Boolean).join(" · ")}
                          </span>
                        )}
                      </span>
                      <span className="flex-none tabular-nums text-encre">{euros(p.montant_cents)}</span>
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
  fiche: record,
  liste: list,
  titleId,
  onClose,
  onCancel,
  onSaved,
}: {
  fiche: SubsidyRecord | null;
  liste: SubsidyList;
  titleId: string;
  onClose: () => void;
  onCancel: () => void;
  onSaved: (record: SubsidyRecord, message: string) => void;
}) {
  const client = useQueryClient();
  const title = useRecordTitle();
  const id = useId();
  const structure = list.contexte.structure?.id ?? list.options.structures[0]?.id ?? null;
  const [v, setV] = useState<SubsidyInput>(() => ({
    title: record?.title ?? "",
    structure_id: String(record?.structure.id ?? structure ?? ""),
    funder_id: record?.funder_id ? String(record.funder_id) : "",
    funder_name: record && !record.funder_id ? (record.funder_name ?? "") : "",
    reference: record?.reference ?? "",
    status: record?.status.cle ?? "granted",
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
      client.setQueryData(["administratif", "subside", r.subside.id], r.subside);
      void client.invalidateQueries({ queryKey: ["administratif", "subsides"] });
      onSaved(r.subside, r.message);
    } catch (err) {
      const r = refusalOf(err);
      if (r.code !== "invalid") return refuse({}, refusalMessage(r));
      const byField: Partial<Record<FieldForm, string>> = {};
      const other: string[] = [];
      for (const [key, messages] of Object.entries(r.champs ?? {})) {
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
          valeur={v.funder_id}
          libelle={labels.funder}
          search={searchContacts}
          vide="Aucun contact"
          etiquette="Pouvoir subsidiant"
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
                  {s.nom}
                </option>
              ))}
            </select>
          </label>
        )}
        <label className={labelClass}>
          État
          <select value={v.status} onChange={(e) => set("status", e.target.value)} className={`${fieldClass} border-filet-champ`}>
            {list.options.statuts.map((o) => (
              <option key={o.cle} value={o.cle}>
                {o.libelle}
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
          valeur={v.project_id}
          libelle={labels.project}
          search={(q, signal) => searchProjects(q, signal)}
          vide="Aucun"
          etiquette="Projet financé"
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
            <option key={o.cle} value={o.cle}>
              {o.libelle}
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
