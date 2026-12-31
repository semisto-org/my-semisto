import { useEffect, useId, useRef, useState, type FormEvent } from "react";
import { useQueryClient } from "@tanstack/react-query";
import { Link, useNavigate, useSearchParams } from "react-router";
import {
  templatePreview,
  saveTemplate,
  resetTemplate,
  refusalText,
  useTemplate,
  useTemplates,
  type Preview,
  type TemplateRecord,
  type TemplateList,
  type TemplateScope,
} from "../../api/administrationInvoices";
import { refusalMessage, refusalOf } from "../../api/administration";
import { RichText } from "../../components/RichText";
import { ConfirmationOnline } from "../../ui/InlineConfirmation";
import { button as buttonClass, card as cardClass, focus } from "../academy/AcademyLayout";
import { DocumentEditor } from "../messaging/RichEditor";
import { AdministrationFrame, useAdministrationLens } from "./AdministrationLayout";
import { Close, OpenDetail, withIt as withBase, link as linkClass } from "./SharedRecords";
import { field as fieldClass, labelClass, secondary as secondaryClass } from "./ExpenseForm";
import { SideDrawer } from "../../ui/Drawer";

// v2 : le message des factures envoyées par courriel (v1 `administratio/invoice-emails`),
// par structure et par pôle. Une ligne par structure (son message général) et
// par pôle actif (son message propre, sinon celui de la structure, sinon le
// texte par défaut). Le message se modifie dans le tiroir (objet, texte riche
// avec des {variables} remplacées à l'envoi, aperçu sur la dernière facture
// émise du périmètre ou une facture fictive) ; « Revenir au message par défaut »
// le supprime.

const BASE = "/administration/invoice-templates";
const withIt = (params: URLSearchParams, changes: Record<string, string | null>) => withBase(BASE, params, changes);

const VARIABLES: Record<string, string> = {
  document: "« Facture 39 » ou « Note de crédit 40 »",
  client: "le nom du client",
  type: "« facture » ou « note de crédit »",
  numero: "le numéro",
  objet: "l'objet de la facture",
  montant: "le total TVAC",
  echeance: "la date d'échéance",
  paiement: "la phrase de paiement (échéance, IBAN, communication), vide pour une note de crédit",
  iban: "l'IBAN de la structure",
  communication: "la communication structurée",
  structure: "le nom de la structure",
  pole: "le pôle de la facture",
};

export function InvoiceTemplates() {
  const [params] = useSearchParams();
  const navigate = useNavigate();
  const lens = useAdministrationLens();
  const query = useTemplates(params, lens === true);
  const structure = Number(params.get("structure")) || null;
  const pole = Number(params.get("pole")) || null;
  const [announcement, setAnnouncement] = useState("");
  const close = () => navigate(withIt(params, { structure: null, pole: null }), { replace: true });

  return (
    <AdministrationFrame
      title="Message des factures"
      screen="structures"
      lens={lens}
      query={query}
      notFilter
      subtitle={() => "Le message qui accompagne une facture envoyée par courriel (client hors Peppol). Un pôle peut avoir le sien ; sinon, celui de la structure ; sinon, le texte par défaut."}
      actions={() => (
        <Link to="/administration/invoices" className={`${buttonClass} border border-encre/10 bg-white text-encre`}>
          Toutes les factures
        </Link>
      )}
    >
      {(l) => (
        <div className="flex min-w-0 flex-col gap-4">
          <p role="status" className="sr-only" data-testid="annonce">
            {announcement}
          </p>
          {l.structures.map((s) => (
            <section key={s.id} aria-labelledby={`structure-${s.id}`} className={`${cardClass} p-4`}>
              <h2 id={`structure-${s.id}`} className="m-0 mb-2 text-base font-black text-encre">
                {s.name}
              </h2>
              <ul className="m-0 flex list-none flex-col divide-y divide-encre/7 p-0">
                <Row label={`Toutes les factures de ${s.name}`} state={s.template ? "Message propre" : "Texte par défaut"} to={withIt(params, { structure: String(s.id), pole: null })} name={s.name} />
                {s.poles.map((p) => (
                  <Row
                    key={p.id}
                    label={`Factures du pôle ${p.name}`}
                    state={p.template ? "Message propre" : s.template ? "Message de la structure" : "Texte par défaut"}
                    to={withIt(params, { structure: String(s.id), pole: String(p.id) })}
                    name={p.name}
                  />
                ))}
              </ul>
            </section>
          ))}
          {structure !== null && (
            <TemplateDrawer
              key={`${structure}-${pole}`}
              list={l}
              structure={structure}
              pole={pole}
              announce={setAnnouncement}
              onClose={close}
            />
          )}
        </div>
      )}
    </AdministrationFrame>
  );
}

function Row({ label: label, state: state, to, name: name }: { label: string; state: string; to: string; name: string }) {
  return (
    <li className="flex flex-wrap items-center justify-between gap-2 py-1">
      <span className="min-w-0 text-[15px] text-encre">{label}</span>
      <span className="flex items-center gap-2">
        <span className="rounded-full bg-fond-vide px-2 py-0.5 text-xs font-bold text-encre-douce">{state}</span>
        <OpenDetail to={to} name={`message de ${name}`} />
      </span>
    </li>
  );
}

function scopeName(list: TemplateList, structure: number, pole: number | null): { name: string; template: TemplateScope["template"] } {
  const s = list.structures.find((x) => x.id === structure);
  const p = pole ? s?.poles.find((x) => x.id === pole) : null;
  return { name: p ? `${s?.name} · ${p.name}` : (s?.name ?? "Message"), template: (p ?? s)?.template ?? null };
}

function TemplateDrawer({ list: list, structure, pole, announce, onClose }: { list: TemplateList; structure: number; pole: number | null; announce: (t: string) => void; onClose: () => void }) {
  const titleId = useId();
  const query = useTemplate(structure, pole);
  const { name: name } = scopeName(list, structure, pole);
  return (
    <SideDrawer titleId={titleId} onClose={onClose}>
      <div className="flex flex-col">
        <header className="sticky top-0 z-10 flex items-center justify-between gap-2 border-b border-encre/7 bg-white px-6 pb-3 pt-[max(1rem,env(safe-area-inset-top))]">
          <h2 id={titleId} tabIndex={-1} className="m-0 text-lg font-black text-encre focus:outline-none">
            Message : {name}
          </h2>
          <Close onClose={onClose} />
        </header>
        {query.data ? (
          <Editor template={query.data} list={list} structure={structure} pole={pole} announce={announce} onClose={onClose} />
        ) : (
          <p role={query.isError ? "alert" : "status"} className="m-0 px-6 py-5 text-texte-discret">
            {query.isError ? "Impossible de charger ce message." : "Chargement…"}
          </p>
        )}
      </div>
    </SideDrawer>
  );
}

function Editor({
  template: template,
  list: list,
  structure,
  pole,
  announce,
  onClose,
}: {
  template: TemplateRecord;
  list: TemplateList;
  structure: number;
  pole: number | null;
  announce: (t: string) => void;
  onClose: () => void;
}) {
  const client = useQueryClient();
  const uid = useId();
  const [object, setObject] = useState(template.subject);
  const body = useRef(template.body);
  const [preview, setPreview] = useState<Preview>(template.preview);
  const [sending, setSending] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [invalid, setInvalid] = useState<Record<string, string[]>>({});
  const [reinit, setReinit] = useState(false);
  const alert = useRef<HTMLDivElement>(null);
  const reinitButton = useRef<HTMLButtonElement>(null);
  useEffect(() => {
    if (error) alert.current?.focus();
  }, [error]);
  const { template: own } = scopeName(list, structure, pole);

  const reread = () => client.invalidateQueries({ queryKey: ["administratif"] });
  const save = (e: FormEvent) => {
    e.preventDefault();
    if (sending) return;
    setSending(true);
    setError(null);
    setInvalid({});
    saveTemplate(structure, pole, object, body.current).then(
      () => {
        announce("Message enregistré.");
        void reread().then(onClose);
      },
      (err) => {
        setSending(false);
        const r = refusalOf(err);
        setInvalid(r.fields ?? {});
        setError(refusalMessage(r, "Le message n'a pas pu être enregistré."));
      },
    );
  };
  const reset = () => {
    setSending(true);
    resetTemplate(structure, pole).then(
      () => {
        announce("Message supprimé : le message plus général s'applique.");
        void reread().then(onClose);
      },
      (err) => {
        setSending(false);
        setReinit(false);
        setError(refusalText(err, "Le message n'a pas pu être supprimé."));
      },
    );
  };
  const refresh = () => {
    templatePreview(structure, pole, object, body.current).then(setPreview, (err) => setError(refusalText(err, "L'aperçu n'a pas pu être calculé.")));
  };

  return (
    <form onSubmit={save} noValidate className="flex flex-col gap-5 px-6 pb-[max(2rem,env(safe-area-inset-bottom))] pt-5" data-testid="edition-modele">
      {error && (
        <div ref={alert} tabIndex={-1} role="alert" className="rounded-xl bg-tuile-rose px-4 py-3 text-sm font-bold text-ton-erreur focus:outline-none">
          {error}
        </div>
      )}
      <label className={labelClass}>
        Objet
        <input
          value={object}
          onChange={(e) => setObject(e.target.value)}
          required
          aria-invalid={invalid.subject?.length ? true : undefined}
          aria-describedby={invalid.subject?.length ? `${uid}-objet-erreur` : undefined}
          className={fieldClass}
        />
        {invalid.subject?.length ? (
          <span id={`${uid}-objet-erreur`} className="font-normal text-alerte">
            {invalid.subject.join(" ")}
          </span>
        ) : null}
      </label>
      <div className="flex flex-col gap-1">
        <span id={`${uid}-corps`} className="text-xs font-bold text-texte-discret">
          Message
        </span>
        <DocumentEditor id={`${uid}-editeur`} label="Message" labelledBy={`${uid}-corps`} initial={template.body} onChange={(html) => (body.current = html)} />
      </div>
      <details className="rounded-xl border border-encre/7 p-3 text-sm">
        <summary className={`inline-flex min-h-11 cursor-pointer items-center font-bold text-encre ${focus}`}>Variables</summary>
        <p className="mb-2 mt-1 text-xs text-encre-douce">Écris-les entre accolades : elles sont remplacées à l'envoi.</p>
        <dl className="m-0 grid grid-cols-[auto_1fr] gap-x-3 gap-y-1">
          {list.variables.map((v) => (
            <div key={v} className="contents">
              <dt className="font-mono text-xs text-encre">{`{${v}}`}</dt>
              <dd className="m-0 text-xs text-encre-douce">{VARIABLES[v] ?? ""}</dd>
            </div>
          ))}
        </dl>
      </details>
      <section aria-labelledby={`${uid}-apercu`} className="flex flex-col gap-2 rounded-xl bg-fond-vide p-4" data-testid="apercu">
        <div className="flex flex-wrap items-center justify-between gap-2">
          <h3 id={`${uid}-apercu`} className="m-0 text-sm font-black text-encre">
            Aperçu
          </h3>
          <button type="button" onClick={refresh} className={secondaryClass}>
            Actualiser l'aperçu
          </button>
        </div>
        <p className="m-0 text-xs text-encre-douce">{preview.invoice ? `Avec ${preview.invoice}.` : "Avec la dernière facture émise de ce périmètre, ou une facture fictive."}</p>
        <p className="m-0 text-sm">
          <strong>Objet : </strong>
          <span data-testid="apercu-objet">{preview.subject}</span>
        </p>
        <RichText html={preview.html} className="text-sm" data-testid="apercu-corps" />
      </section>
      <div className="flex flex-wrap items-center gap-2">
        <button type="submit" aria-disabled={sending || undefined} className={`inline-flex min-h-11 items-center rounded-full bg-encre px-5 text-sm font-bold text-white aria-disabled:opacity-50 ${focus}`}>
          {sending ? "Enregistrement…" : "Enregistrer le message"}
        </button>
        <button type="button" onClick={onClose} className={secondaryClass}>
          Annuler
        </button>
      </div>
      {own &&
        (reinit ? (
          <ConfirmationOnline
            text="Supprimer ce message propre ? Les factures reprendront le message plus général."
            label="Revenir au message par défaut"
            danger
            sending={sending}
            onConfirm={reset}
            onCancel={() => {
              setReinit(false);
              requestAnimationFrame(() => reinitButton.current?.focus());
            }}
            testId="confirmer-reinitialisation"
          />
        ) : (
          <button ref={reinitButton} type="button" onClick={() => setReinit(true)} className={`inline-flex min-h-11 items-center self-start text-sm font-bold text-ton-erreur underline ${focus}`}>
            Revenir au message par défaut
          </button>
        ))}
      <Link to="/administration/invoices" className={`inline-flex min-h-11 items-center self-start text-sm ${linkClass}`}>
        Toutes les factures
      </Link>
    </form>
  );
}
