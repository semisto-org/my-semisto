import { useEffect, useId, useRef, useState, type FormEvent, type ReactNode } from "react";
import { useQueryClient } from "@tanstack/react-query";
import { Link, useNavigate, useSearchParams } from "react-router";
import { euros, refusalMessage, refusalOf, type Option } from "../../api/administration";
import {
  addAddress,
  addMember,
  changeType,
  createAccount,
  saveMemberField,
  saveRegistre,
  sendReminder,
  markPaid,
  renderMain,
  resendLink,
  removeAddress,
  useMember,
  useMembers,
  type MemberRecord,
  type MemberRow,
  type MemberList,
} from "../../api/administrationMembers";
import { button as buttonClass, card as cardClass, focus, AppLink } from "../academy/AcademyLayout";
import { AdministrationFrame, useAdministrationLens } from "./AdministrationLayout";
import { field as fieldClass, labelClass, secondary as secondaryClass } from "./ExpenseForm";
import { HeadcountRequests, GroupSendings } from "./MembersBulk";
import {
  RecordLoading,
  Close,
  OpeningLabel,
  OpenDetail,
  withIt as withBase,
  editableFields,
  day,
  useRecordTable,
  type Screen,
} from "./SharedRecords";
import { Table, type DefinitionColumn } from "./Table";
import { SideDrawer } from "../../ui/Drawer";

// v2 (A16) : les Membres de l'ASBL (v1 `administratio/members`). Tous les
// membres du hub, filtrés par type et par cotisation comme en v1, le tableau
// aux colonnes choisies par la personne et les cotisations à régler en pied ;
// la date d'adhésion et le domicile se corrigent sur place. La fiche s'ouvre
// dans le tiroir (`?record=`) : changer le type à une date (une ligne de plus
// au journal, l'histoire ne se réécrit pas : c'est le registre légal de
// l'ASBL), marquer la cotisation payée, envoyer un rappel à CE membre, tenir
// le registre (domicile, sortie datée), créer le compte et gérer ses adresses.
// Au-dessus du tableau (A17, `MembresMasse`) : les demandes « devenir
// effectif » et les envois groupés ; la promotion de contacts et le barème
// ont leur page (`Promote`, `RateScale`).

const SCREEN: Screen = {
  base: "/administration/members",
  singulier: "membre",
  plural: "membres",
  Name: "Membre",
  recherche: "",
  vide: "Ajoute un membre ou promeus des contacts existants pour démarrer le registre.",
  masculin: true,
};
// Le geste d'un lien v1 (`geste=type`) ne vaut que pour la fiche qu'il ouvre : aucun autre lien ne le porte.
const withIt = (params: URLSearchParams, changements: Record<string, string | null>) => withBase(SCREEN.base, params, { intent: null, ...changements });

const MEMBERSHIP_FEE_TONES: Record<string, string> = {
  current: "bg-tuile-pousse text-ton-succes",
  offered: "bg-tuile-lavande text-prune",
  pending: "bg-tuile-ble text-ton-attention",
  overdue: "bg-tuile-rose text-ton-erreur",
  none: "bg-encre/7 text-encre-douce",
};
const TONES_TYPE: Record<string, string> = { effectif: "bg-tuile-pousse text-ton-succes" };
const yourType = (key: string) => TONES_TYPE[key] ?? "bg-encre/7 text-encre-douce";
const yourMembershipFee = (key: string) => MEMBERSHIP_FEE_TONES[key] ?? "bg-encre/7 text-encre-douce";

const RECORD_ADDRESS = "ce domicile tient sur plusieurs lignes, corrige-le dans la fiche";

const today = () => {
  const d = new Date();
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, "0")}-${String(d.getDate()).padStart(2, "0")}`;
};
const members = (n: number) => (n === 0 ? "aucun membre" : n === 1 ? "1 membre" : `${n.toLocaleString("fr-BE")} membres`);

function Badge({ ton: your, children }: { ton: string; children: ReactNode }) {
  return <span className={`inline-block self-start whitespace-nowrap rounded-full px-2 py-0.5 text-xs font-bold ${your}`}>{children}</span>;
}

export function Members() {
  const [params] = useSearchParams();
  const navigate = useNavigate();
  const lens = useAdministrationLens();
  const query = useMembers(params, lens === true);
  const fresh = params.get("record") === "new";
  const record = fresh ? null : Number(params.get("record")) || null;
  const t = useRecordTable<MemberRow>({
    screen: SCREEN,
    liste: query.data,
    cle: "membres",
    recordKey: "membre",
    saveField: saveMemberField,
    nom: (l) => l.member,
  });
  // « Voir tous les membres » disparaît avec la liste vide qu'il remplace : le
  // focus va au filtre « Tous », une fois la navigation posée, jamais au BODY.
  const filters = useRef<HTMLDivElement>(null);
  const reset = useRef(false);
  const search = params.toString();
  useEffect(() => {
    if (!reset.current) return;
    reset.current = false;
    filters.current?.querySelector<HTMLElement>("nav a")?.focus();
  }, [search]);

  return (
    <AdministrationFrame
      titre="Membres"
      screen="members"
      notFilter="exercice"
      lentille={lens}
      query={query}
      subtitle={(l) => `Adhérents et effectifs de l'ASBL · ${members(l.total)}`}
      actions={(l) => (
        <>
          <AppLink url={l.liens.bareme} className={secondaryClass}>
            Barème des cotisations
          </AppLink>
          {l.admin && (
            <AppLink url={l.liens.promouvoir} className={secondaryClass}>
              Promouvoir des contacts
            </AppLink>
          )}
          <Link to={withIt(params, { record: "new" })} className={`${buttonClass.replace("rounded-full", "rounded-icone")} bg-vert-action text-white hover:bg-vert-action-fort`}>
            <span aria-hidden="true">+</span>Nouveau membre
          </Link>
        </>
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
          <HeadcountRequests liste={l} />
          <GroupSendings liste={l} />
          <div ref={filters}>
            <Filters liste={l} />
          </div>
          {l.lignes.length === 0 ? (
            <div className={`${cardClass} p-6`} data-testid="liste-vide">
              {l.aucun ? (
                <>
                  <h2 className="m-0 text-xl font-black text-encre">Aucun membre pour l'instant</h2>
                  <p className="mb-0 mt-2 text-encre-douce">{SCREEN.vide}</p>
                </>
              ) : (
                <p className="m-0 text-encre-douce">
                  Aucun membre ne correspond à ces filtres.{" "}
                  <Link
                    to={withIt(params, { membership_type: null, fee_status: null, record: null })}
                    onClick={() => (reset.current = true)}
                    className={`inline-flex min-h-11 items-center font-bold text-prune underline ${focus}`}
                  >
                    Voir tous les membres
                  </Link>
                </p>
              )}
            </div>
          ) : (
            <Table<MemberRow>
              legende="Membres"
              colonnes={l.colonnes}
              definitions={definitions(l, params, t.cellule)}
              lignes={l.lignes}
              cle={(d) => d.id}
              current={record}
              labelFooter={`Total · ${members(l.total)}`}
              onColumns={t.setColumns}
              onOpen={(d) => navigate(withIt(params, { record: String(d.id) }))}
              ouvrir={(d) => <OpenDetail to={withIt(params, { record: String(d.id) })} nom={d.member} />}
            />
          )}
          {fresh && (
            <NewMemberDrawer
              liste={l}
              onClose={t.closeDrawer}
              retour={t.retour}
              onCreated={(id) => navigate(withIt(params, { record: String(id) }), { replace: true })}
            />
          )}
          {record !== null && (
            <MemberDrawer
              id={record}
              liste={l}
              titre={l.lignes.find((d) => d.id === record)?.member ?? null}
              initialAction={params.get("intent")}
              onUsedAction={() => navigate(withIt(params, {}), { replace: true })}
              onClose={t.closeDrawer}
              retour={t.retour}
            />
          )}
        </div>
      )}
    </AdministrationFrame>
  );
}

// ── Les filtres (v1 : Type et Cotisation, des liens avec leurs comptes) ─────

function Filters({ liste: list }: { liste: MemberList }) {
  const [params] = useSearchParams();
  const allTypes = Object.values(list.compteurs.types).reduce((a, b) => a + b, 0);
  return (
    <div className="flex flex-col gap-2">
      <Filter
        nom="Type"
        cle="membership_type"
        courant={list.filtres.membership_type}
        all={{ libelle: "Tous", nombre: allTypes }}
        options={list.options.types.map((o) => ({ ...o, nombre: list.compteurs.types[o.cle] ?? 0 }))}
        params={params}
      />
      <Filter
        nom="Cotisation"
        cle="fee_status"
        courant={list.filtres.fee_status}
        all={{ libelle: "Toutes", nombre: null }}
        options={list.options.cotisations.map((o) => ({ ...o, nombre: list.compteurs.cotisations[o.cle] ?? 0 }))}
        params={params}
      />
    </div>
  );
}

function Filter({
  nom: name,
  cle: key,
  courant: current,
  all,
  options,
  params,
}: {
  nom: string;
  cle: string;
  courant: string | null;
  all: { libelle: string; nombre: number | null };
  options: (Option & { nombre: number })[];
  params: URLSearchParams;
}) {
  const entries = [{ cle: null as string | null, libelle: all.libelle, nombre: all.nombre }, ...options];
  return (
    <nav aria-label={`Filtrer par ${name.toLowerCase()}`} className="-mx-1 flex min-w-0 items-center gap-2 overflow-x-auto px-1">
      <span className="flex-none text-xs font-bold text-texte-discret">{name}</span>
      <ul className="m-0 flex list-none gap-1 p-0">
        {entries.map((o) => {
          const active = (o.cle ?? null) === (current ?? null);
          return (
            <li key={o.cle ?? "tous"} className="flex-none">
              <Link
                to={withIt(params, { [key]: o.cle, record: null })}
                aria-current={active ? "page" : undefined}
                className={`inline-flex min-h-11 items-center gap-2 whitespace-nowrap rounded-full px-3 text-[15px] no-underline ${focus} ${
                  active ? "bg-encre font-bold text-white" : "text-encre-douce hover:bg-survol-liste"
                }`}
              >
                {o.libelle}
                {o.nombre !== null && o.nombre > 0 && " "}
                {o.nombre !== null && o.nombre > 0 && <span className={`text-xs tabular-nums ${active ? "text-white/80" : "text-texte-discret"}`}>{o.nombre}</span>}
              </Link>
            </li>
          );
        })}
      </ul>
    </nav>
  );
}

// ── Le tableau ───────────────────────────────────────────────────────────────

// Le suivi de la cotisation, comme la v1 : la demande envoyée, sinon le dernier
// paiement, et le rappel.
function followed(f: MemberRow["fee"]): string[] {
  const rows: string[] = [];
  if (f.demande_le) rows.push(`Demande envoyée le ${day(f.demande_le)}`);
  else if (f.payee_le) rows.push(`Payée le ${day(f.payee_le)}`);
  if (f.rappel_le) rows.push(`Rappel envoyé le ${day(f.rappel_le)}`);
  return rows;
}

function definitions(list: MemberList, params: URLSearchParams, cell: ReturnType<typeof useRecordTable<MemberRow>>["cellule"]): Record<string, DefinitionColumn<MemberRow>> {
  const editable = editableFields<MemberRow>(list.colonnes.libelles, cell);
  return {
    member: {
      render: (d) => (
        <span className="flex min-w-0 flex-col">
          <OpeningLabel to={withIt(params, { record: String(d.id) })} nom={d.member} />
          {d.autres_adresses > 0 && (
            <span className="text-xs text-texte-discret">{d.autres_adresses === 1 ? "+ 1 autre adresse" : `+ ${d.autres_adresses} autres adresses`}</span>
          )}
        </span>
      ),
    },
    email: { render: (d) => d.email && <span className="block max-w-64 truncate text-encre-douce">{d.email}</span> },
    type: { render: (d) => <Badge ton={yourType(d.type.cle)}>{d.type.libelle}</Badge> },
    joined_on: { render: editable("joined_on", "joined_on", (d) => day(d.joined_on), (d) => d.valeurs.joined_on ?? "", { type: "date" }) },
    effectif_since: { render: (d) => day(d.effectif_since) },
    fee: {
      render: (d) => (
        <span className="flex min-w-0 flex-col gap-0.5">
          <Badge ton={yourMembershipFee(d.fee.cle)}>{d.fee.libelle}</Badge>
          {followed(d.fee).map((s) => (
            <span key={s} className="whitespace-nowrap text-xs text-texte-discret">
              {s}
            </span>
          ))}
        </span>
      ),
    },
    fee_due: { right: true, render: (d) => (d.fee_due ? <span className="font-bold tabular-nums text-encre">{euros(d.fee_due)}</span> : null), total: euros(list.totaux.fee_due) },
    account: { render: (d) => (d.account ? "Oui" : null) },
    address: {
      render: editable(
        "address",
        "address",
        (d) => d.address && <span className="block max-w-72 truncate">{d.address.replace(/\s*\n\s*/g, " · ")}</span>,
        (d) => d.valeurs.address,
        { type: "texte" },
        { figee: (d) => (d.address_multiligne ? RECORD_ADDRESS : null) },
      ),
    },
    left_on: { render: (d) => day(d.left_on) },
  };
}

// ── Le tiroir ────────────────────────────────────────────────────────────────

function MemberDrawer({
  id,
  liste: list,
  titre: title,
  initialAction,
  onUsedAction,
  onClose,
  retour: back,
}: {
  id: number;
  liste: MemberList;
  titre: string | null;
  initialAction: string | null;
  onUsedAction: () => void;
  onClose: () => void;
  retour: () => HTMLElement | null;
}) {
  const query = useMember(id);
  const titleId = useId();
  return (
    <SideDrawer titleId={titleId} onClose={onClose} retour={back}>
      {query.data ? (
        <RecordView key={query.data.id} membre={query.data} liste={list} titleId={titleId} initialAction={initialAction} onUsedAction={onUsedAction} onClose={onClose} />
      ) : (
        <RecordLoading titleId={titleId} titre={title ?? "Membre"} erreur={query.isError ? "Impossible de charger ce membre." : null} onClose={onClose} />
      )}
    </SideDrawer>
  );
}

// Ajouter un membre (v1 `members#new`) : nom, e-mail, type d'adhésion et date. Le
// membre global est créé ou retrouvé par son e-mail, puis inscrit au hub ; la
// fiche du nouveau membre s'ouvre ensuite dans le même tiroir.
function NewMemberDrawer({
  liste: list,
  onClose,
  retour: back,
  onCreated,
}: {
  liste: MemberList;
  onClose: () => void;
  retour: () => HTMLElement | null;
  onCreated: (id: number) => void;
}) {
  const client = useQueryClient();
  const titleId = useId();
  const uid = useId();
  const [name, setName] = useState("");
  const [email, setEmail] = useState("");
  const [type, setType] = useState(list.options.types.find((o) => o.cle === "adherent")?.cle ?? list.options.types[0]?.cle ?? "adherent");
  const [date, setDate] = useState(today);
  const [sending, setSending] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const alert = useRef<HTMLParagraphElement>(null);
  const first = useRef<HTMLInputElement>(null);
  useEffect(() => first.current?.focus(), []);
  useEffect(() => {
    if (error) alert.current?.focus();
  }, [error]);
  const aria = error ? { "aria-invalid": true as const, "aria-describedby": `${uid}-erreur` } : {};

  const send = async (e: FormEvent) => {
    e.preventDefault();
    if (sending) return;
    if (!name.trim() || !email.trim()) {
      setError("Le nom et l'adresse e-mail sont obligatoires.");
      return;
    }
    setSending(true);
    setError(null);
    try {
      const membership = await addMember({ name: name.trim(), email: email.trim(), membership_type: type, joined_on: date });
      await client.invalidateQueries({ queryKey: ["administratif"] });
      onCreated(membership.id);
    } catch (err) {
      setSending(false);
      setError(refusalMessage(refusalOf(err), "Le membre n'a pas pu être ajouté. Vérifie l'adresse e-mail et réessaie."));
    }
  };

  return (
    <SideDrawer titleId={titleId} onClose={onClose} retour={back}>
      <div className="flex flex-col">
        <header className="sticky top-0 z-10 flex items-center justify-between gap-2 border-b border-encre/7 bg-white px-6 pb-3 pt-[max(1rem,env(safe-area-inset-top))]">
          <h2 id={titleId} tabIndex={-1} className="m-0 text-lg font-black text-encre focus:outline-none">
            Ajouter un membre
          </h2>
          <Close onClose={onClose} />
        </header>
        <form onSubmit={send} aria-labelledby={titleId} className="flex flex-col gap-4 px-6 pb-[max(2rem,env(safe-area-inset-bottom))] pt-5" noValidate data-testid="nouveau-membre">
          {error && (
            <p ref={alert} id={`${uid}-erreur`} role="alert" tabIndex={-1} className="m-0 rounded-xl bg-tuile-rose px-3 py-2 text-sm text-ton-erreur focus:outline-none">
              {error}
            </p>
          )}
          <label className={labelClass}>
            Nom
            <input ref={first} required value={name} onChange={(e) => setName(e.target.value)} autoComplete="off" className={`${fieldClass} border-filet-champ`} {...aria} />
          </label>
          <label className={labelClass}>
            Adresse e-mail
            <input type="email" required value={email} onChange={(e) => setEmail(e.target.value)} autoComplete="off" className={`${fieldClass} border-filet-champ`} {...aria} />
          </label>
          <div className="grid gap-3 sm:grid-cols-2">
            <label className={labelClass}>
              Type d'adhésion
              <select value={type} onChange={(e) => setType(e.target.value)} className={`${fieldClass} border-filet-champ`}>
                {list.options.types.map((o) => (
                  <option key={o.cle} value={o.cle}>
                    {o.libelle}
                  </option>
                ))}
              </select>
            </label>
            <label className={labelClass}>
              Membre depuis le
              <input type="date" value={date} onChange={(e) => setDate(e.target.value)} className={`${fieldClass} border-filet-champ`} />
            </label>
          </div>
          <p className="m-0 text-xs text-texte-discret">Si cette adresse e-mail est déjà connue (un autre hub, un compte), la personne est retrouvée et seule son adhésion à ce hub est créée.</p>
          <Buttons envoi={sending} libelle="Ajouter le membre" onCancel={onClose} />
        </form>
      </div>
    </SideDrawer>
  );
}

type Action = "type" | "pay" | "reminder" | "registry" | "account";

function RecordView({
  membre: m,
  liste: list,
  titleId,
  initialAction,
  onUsedAction,
  onClose,
}: {
  membre: MemberRecord;
  liste: MemberList;
  titleId: string;
  initialAction: string | null;
  onUsedAction: () => void;
  onClose: () => void;
}) {
  const client = useQueryClient();
  // `?intent=type`, `payer`, `registre` ou `adresses` (les anciennes pages « Changer le type », « Marquer payée »,
  // « Domicile et sortie » et « Adresses ») ouvre le formulaire du geste, mais seulement si la fiche l'offre : sans
  // cotisation à régler, « payer » laisse la fiche telle quelle, comme un lien partagé.
  const [gesture, setAction] = useState<Action | null>(() =>
    initialAction === "type" ? "type" : initialAction === "registry" ? "registry" : initialAction === "pay" && m.a_regler ? "pay" : null,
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
  const title = useRef<HTMLHeadingElement>(null);
  const alert = useRef<HTMLParagraphElement>(null);
  // Les boutons des gestes, pour y rendre le focus quand leur formulaire se ferme.
  const buttons = useRef<Partial<Record<Action, HTMLButtonElement | null>>>({});
  // Le geste dont le formulaire vient de se fermer : après le rendu, le focus
  // va à son bouton s'il est encore là, sinon au titre (le geste a abouti et
  // le bouton a disparu). Jamais laissé sur la page.
  const [back, setBack] = useState<Action | null>(null);
  useEffect(() => {
    if (gesture !== null || back === null) return;
    const b = buttons.current[back];
    (b?.isConnected ? b : title.current)?.focus();
    setBack(null);
  }, [gesture, back, m]);
  const [nbRefusal, setNbRefusal] = useState(0);
  useEffect(() => {
    if (nbRefusal) alert.current?.focus();
  }, [nbRefusal]);
  const close = (g: Action) => {
    setAction(null);
    setBack(g);
  };
  // Ouvrir un geste efface l'annonce et l'erreur du précédent.
  const toggle = (g: Action) => (gesture === g ? close(g) : (setError(null), setAnnouncement(""), setAction(g)));

  const reread = () =>
    Promise.all([
      client.invalidateQueries({ queryKey: ["administratif", "membre", m.id] }),
      client.invalidateQueries({ queryKey: ["administratif", "membres"] }),
      client.invalidateQueries({ queryKey: ["administratif", "accueil"] }),
    ]);

  // Après un geste : la fiche et la liste se relisent, le formulaire se ferme.
  const act = async (key: Action, action: () => Promise<unknown>, success: string | ((r: unknown) => string), defaultValue: string) => {
    if (sending) return;
    setSending(true);
    setError(null);
    try {
      const r = await action();
      await reread();
      setAction(null);
      setBack(key);
      setAnnouncement(typeof success === "function" ? success(r) : success);
    } catch (e) {
      setAnnouncement("");
      setError(refusalMessage(refusalOf(e), defaultValue));
      setNbRefusal((n) => n + 1);
    } finally {
      setSending(false);
    }
  };

  const opener = (g: Action, label: string, main = false) => (
    <button
      ref={(b) => {
        buttons.current[g] = b;
      }}
      type="button"
      aria-expanded={gesture === g}
      onClick={() => toggle(g)}
      className={main ? `${buttonClass} bg-encre text-white hover:bg-encre-douce` : secondaryClass}
    >
      {label}
    </button>
  );

  const dt = "text-xs text-texte-discret";
  const r = m.a_regler;
  return (
    <article className="flex flex-col" data-testid="fiche-membre">
      <header className="sticky top-0 z-10 border-b border-encre/7 bg-white px-6 pb-4 pt-[max(1rem,env(safe-area-inset-top))]">
        <div className="flex flex-wrap items-center gap-2">
          <Badge ton={yourType(m.type.cle)}>{m.type.libelle}</Badge>
          <Badge ton={yourMembershipFee(m.cotisation.cle)}>{m.cotisation.libelle}</Badge>
          <span className="ml-auto">
            <Close onClose={onClose} />
          </span>
        </div>
        <h2 id={titleId} ref={title} tabIndex={-1} className="m-0 mt-1 break-words text-lg font-black text-encre focus:outline-none">
          {m.nom}
        </h2>
        {m.email && <p className="m-0 break-all text-sm text-texte-discret">{m.email}</p>}
        <div className="mt-3 flex flex-wrap gap-2">
          {r && opener("pay", "Marquer payée", true)}
          {opener("type", "Changer le type")}
          {opener("registry", "Domicile et sortie")}
          {r?.rappel_possible && opener("reminder", "Envoyer un rappel")}
          {!m.compte && opener("account", "Créer le compte")}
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
        {gesture === "type" && (
          <FormType
            membre={m}
            types={list.options.types}
            envoi={sending}
            errorId={error ? `${titleId}-erreur` : null}
            onCancel={() => close("type")}
            onSend={(type, date) => {
              const label = list.options.types.find((o) => o.cle === type)?.libelle ?? type;
              void act("type", () => changeType(m.id, type, date), `Type changé : ${label} à partir du ${day(date)}.`, "Le type n'a pas pu être changé. Réessaie.");
            }}
          />
        )}
        {gesture === "pay" && r && (
          <PaymentForm
            a_regler={r}
            envoi={sending}
            errorId={error ? `${titleId}-erreur` : null}
            onCancel={() => close("pay")}
            onSend={(date) =>
              void act("pay", () => markPaid(m.id, date), "Cotisation marquée payée : le membre reçoit la confirmation par e-mail.", "La cotisation n'a pas pu être marquée payée. Réessaie.")
            }
          />
        )}
        {gesture === "reminder" && r && (
          <Confirmation
            titre="Envoyer un rappel"
            envoi={sending}
            libelle="Envoyer le rappel"
            onCancel={() => close("reminder")}
            onConfirm={() =>
              void act("reminder", () => sendReminder(m.id), `Rappel envoyé à ${m.email}.`, "Pas de rappel possible : aucune cotisation à régler, montant nul ou membre sans adresse e-mail.")
            }
          >
            {r.rappel_le
              ? `Un rappel a déjà été envoyé le ${day(r.rappel_le)}. En renvoyer un à ${m.email} (cotisation de ${euros(r.montant_cents)}) ?`
              : `Envoyer à ${m.email} un e-mail de rappel avec le lien pour régler sa cotisation de ${euros(r.montant_cents)} ?`}
          </Confirmation>
        )}
        {gesture === "registry" && (
          <FormRegistre
            membre={m}
            sorties={list.options.sorties}
            envoi={sending}
            onCancel={() => close("registry")}
            onSend={(registre) => void act("registry", () => saveRegistre(m.id, registre), "Registre enregistré.", "Le registre n'a pas pu être enregistré. Réessaie.")}
          />
        )}
        {gesture === "account" && (
          <Confirmation
            titre="Créer le compte"
            envoi={sending}
            libelle="Créer le compte"
            onCancel={() => close("account")}
            onConfirm={() =>
              void act(
                "account",
                () => createAccount(m.id),
                (x) =>
                  (x as { email_sent?: boolean }).email_sent === false
                    ? "Compte créé, en silence : aucun e-mail n'a été envoyé (période calme)."
                    : "Compte créé : la personne reçoit un lien de connexion par e-mail.",
                "Le compte n'a pas pu être créé. Réessaie.",
              )
            }
          >
            {m.compte_en_silence
              ? `Créer un compte My Semisto pour ${m.email} ? Aucun e-mail ne partira : le compte est créé en silence.`
              : `Créer un compte My Semisto pour ${m.email} ? La personne recevra un lien de connexion par e-mail.`}
          </Confirmation>
        )}

        <dl className="m-0 grid gap-3 text-sm sm:grid-cols-2" data-testid="faits-membre">
          <Done dt={dt} term="Membre depuis">
            {day(m.joined_on) ?? "Non renseigné"}
          </Done>
          <Done dt={dt} term="Effectif depuis">
            {day(m.effectif_since) ?? "Non effectif"}
          </Done>
          <Done dt={dt} term="Compte My Semisto">
            {m.compte ? "Oui" : "Pas de compte"}
          </Done>
          <Done dt={dt} term="Structure">
            {m.structure ?? "Aucune"}
          </Done>
          <div className="sm:col-span-2">
            <dt className={dt}>Domicile</dt>
            <dd className="m-0 whitespace-pre-line text-encre">{m.registre.address || "Non renseigné"}</dd>
          </div>
          {m.registre.left_on && (
            <div className="sm:col-span-2">
              <dt className={dt}>Date de sortie</dt>
              <dd className="m-0 text-encre">
                {day(m.registre.left_on)}
                {m.registre.raison && ` · ${m.registre.raison}`}
              </dd>
            </div>
          )}
        </dl>

        <section aria-labelledby={`${titleId}-journal`}>
          <h3 id={`${titleId}-journal`} className="m-0 mb-2 text-sm font-black text-encre">
            Journal des types
          </h3>
          {m.journal_types.length === 0 ? (
            <p className="m-0 text-sm text-texte-discret">Aucun changement de type inscrit.</p>
          ) : (
            <ol className="m-0 flex list-none flex-col gap-1 p-0 text-sm" data-testid="journal-types">
              {m.journal_types.map((c, i) => (
                <li key={`${c.effective_on}-${i}`} className="flex flex-wrap gap-x-2">
                  <span className="font-bold text-encre">{c.type}</span>
                  <span className="text-encre-douce">à partir du {day(c.effective_on)}</span>
                </li>
              ))}
            </ol>
          )}
        </section>

        <section aria-labelledby={`${titleId}-cotisations`}>
          <h3 id={`${titleId}-cotisations`} className="m-0 mb-2 text-sm font-black text-encre">
            Cotisations
          </h3>
          {m.cotisations.length === 0 ? (
            <p className="m-0 text-sm text-texte-discret">Aucune cotisation enregistrée.</p>
          ) : (
            <ul className="m-0 flex list-none flex-col divide-y divide-encre/7 p-0 text-sm" data-testid="cotisations">
              {m.cotisations.map((f) => (
                <li key={f.id} className="flex flex-wrap items-baseline justify-between gap-x-3 gap-y-0.5 py-2">
                  <span className="text-encre">
                    Du {day(f.du)} au {day(f.au)}
                  </span>
                  <span className="flex flex-wrap items-baseline gap-x-2">
                    <span className="font-bold tabular-nums text-encre">{euros(f.montant_cents)}</span>
                    <span className="text-encre-douce">
                      {f.statut}
                      {f.payee_le && ` le ${day(f.payee_le)}`}
                    </span>
                  </span>
                </li>
              ))}
            </ul>
          )}
        </section>

        <Addresses membre={m} titleId={titleId} ouvrir={initialAction === "addresses"} />
      </div>
    </article>
  );
}

function Done({ dt, term, children }: { dt: string; term: string; children: ReactNode }) {
  return (
    <div>
      <dt className={dt}>{term}</dt>
      <dd className="m-0 text-encre">{children}</dd>
    </div>
  );
}

// ── Les formulaires du tiroir ────────────────────────────────────────────────

function Buttons({ envoi: sending, libelle: label, onCancel }: { envoi: boolean; libelle: string; onCancel: () => void }) {
  return (
    <div className="flex flex-wrap gap-2">
      <button type="submit" aria-disabled={sending || undefined} className={`${buttonClass} bg-encre text-white aria-disabled:opacity-60`}>
        {sending ? "Enregistrement…" : label}
      </button>
      <button type="button" onClick={onCancel} className={secondaryClass}>
        Annuler
      </button>
    </div>
  );
}

function Form({ titre: title, onSubmit, children }: { titre: string; onSubmit: (e: FormEvent) => void; children: ReactNode }) {
  const ref = useRef<HTMLFormElement>(null);
  // Le formulaire ouvert reçoit le focus sur son premier champ, sinon sur son
  // bouton d'envoi (une simple confirmation).
  useEffect(() => ref.current?.querySelector<HTMLElement>("input, select, textarea, button[type=submit]")?.focus(), []);
  return (
    <form ref={ref} onSubmit={onSubmit} aria-label={title} className="flex flex-col gap-3 rounded-xl border border-encre/10 bg-fond-vide/60 p-4" noValidate>
      <h3 className="m-0 text-sm font-black text-encre">{title}</h3>
      {children}
    </form>
  );
}

function Confirmation({
  titre: title,
  libelle: label,
  envoi: sending,
  onCancel,
  onConfirm,
  children,
}: {
  titre: string;
  libelle: string;
  envoi: boolean;
  onCancel: () => void;
  onConfirm: () => void;
  children: ReactNode;
}) {
  return (
    <Form
      titre={title}
      onSubmit={(e) => {
        e.preventDefault();
        if (!sending) onConfirm();
      }}
    >
      <p className="m-0 text-sm text-encre-douce">{children}</p>
      <div className="flex flex-wrap gap-2">
        <button type="submit" aria-disabled={sending || undefined} className={`${buttonClass} bg-encre text-white aria-disabled:opacity-60`}>
          {sending ? "Envoi…" : label}
        </button>
        <button type="button" onClick={onCancel} className={secondaryClass}>
          Annuler
        </button>
      </div>
    </Form>
  );
}

// Le type change à une date : la v1 `edit_type`. Le changement s'ajoute au
// journal ; les lignes précédentes restent, le type à une date passée se relit.
function FormType({
  membre: member,
  types,
  envoi: sending,
  errorId,
  onCancel,
  onSend,
}: {
  membre: MemberRecord;
  types: Option[];
  envoi: boolean;
  errorId: string | null;
  onCancel: () => void;
  onSend: (type: string, date: string) => void;
}) {
  const other = types.find((o) => o.cle !== member.type.cle)?.cle ?? member.type.cle;
  const [type, setType] = useState(other);
  const [date, setDate] = useState(today);
  const aria = errorId ? { "aria-invalid": true as const, "aria-describedby": errorId } : {};
  return (
    <Form
      titre="Changer le type"
      onSubmit={(e) => {
        e.preventDefault();
        if (!sending) onSend(type, date);
      }}
    >
      <div className="grid gap-3 sm:grid-cols-2">
        <label className={labelClass}>
          Type d'adhésion
          <select value={type} onChange={(e) => setType(e.target.value)} className={`${fieldClass} border-filet-champ`}>
            {types.map((o) => (
              <option key={o.cle} value={o.cle}>
                {o.libelle}
              </option>
            ))}
          </select>
        </label>
        <label className={labelClass}>
          Date effective
          <input type="date" required value={date} onChange={(e) => setDate(e.target.value)} className={`${fieldClass} border-filet-champ`} {...aria} />
        </label>
      </div>
      <p className="m-0 text-xs text-texte-discret">Le changement s'ajoute au journal des types à cette date ; les lignes déjà inscrites restent.</p>
      <Buttons envoi={sending} libelle="Changer le type" onCancel={onCancel} />
    </Form>
  );
}

function PaymentForm({
  a_regler: r,
  envoi: sending,
  errorId,
  onCancel,
  onSend,
}: {
  a_regler: NonNullable<MemberRecord["a_regler"]>;
  envoi: boolean;
  errorId: string | null;
  onCancel: () => void;
  onSend: (date: string) => void;
}) {
  const [date, setDate] = useState(today);
  return (
    <Form
      titre="Marquer la cotisation payée"
      onSubmit={(e) => {
        e.preventDefault();
        if (!sending) onSend(date);
      }}
    >
      <p className="m-0 text-sm text-encre-douce">
        Cotisation de {euros(r.montant_cents)}, période du {day(r.du)} au {day(r.au)}.
      </p>
      <label className={labelClass}>
        Payée le
        <input
          type="date"
          required
          value={date}
          onChange={(e) => setDate(e.target.value)}
          aria-invalid={errorId ? true : undefined}
          aria-describedby={errorId ?? undefined}
          className={`${fieldClass} border-filet-champ`}
        />
      </label>
      <Buttons envoi={sending} libelle="Marquer comme payée" onCancel={onCancel} />
    </Form>
  );
}

// Le registre des membres (v1 `edit_registry`) : le domicile, et la sortie
// datée avec sa décision. Vider la date de sortie efface la décision.
function FormRegistre({
  membre: member,
  sorties: outputs,
  envoi: sending,
  onCancel,
  onSend,
}: {
  membre: MemberRecord;
  sorties: Option[];
  envoi: boolean;
  onCancel: () => void;
  onSend: (registre: { address: string; left_on: string; leave_reason: string }) => void;
}) {
  const id = useId();
  const [v, setV] = useState({ address: member.registre.address, left_on: member.registre.left_on ?? "", leave_reason: member.registre.leave_reason ?? "" });
  const [missing, setMissing] = useState(false);
  // Le focus suit le refus APRÈS le rendu : aria-invalid et le message sont
  // déjà là quand le lecteur d'écran arrive sur la décision.
  const [refusal, setRefusal] = useState(0);
  const decision = useRef<HTMLSelectElement>(null);
  useEffect(() => {
    if (refusal) decision.current?.focus();
  }, [refusal]);
  return (
    <Form
      titre="Domicile et sortie"
      onSubmit={(e) => {
        e.preventDefault();
        if (sending) return;
        if (v.left_on && !v.leave_reason) {
          setMissing(true);
          setRefusal((n) => n + 1);
          return;
        }
        setMissing(false);
        onSend({ address: v.address.trim(), left_on: v.left_on, leave_reason: v.left_on ? v.leave_reason : "" });
      }}
    >
      <label className={labelClass}>
        Domicile
        <textarea
          value={v.address}
          onChange={(e) => setV({ ...v, address: e.target.value })}
          rows={3}
          placeholder={"Rue, numéro\nCode postal et localité"}
          aria-describedby={`${id}-domicile`}
          className={`${fieldClass} border-filet-champ py-2`}
        />
        <span id={`${id}-domicile`} className="font-normal text-texte-discret">
          Le registre des membres garde le domicile de chaque membre effectif (art. 9:3 du Code des sociétés et des associations).
        </span>
      </label>
      <div className="grid gap-3 sm:grid-cols-2">
        <label className={labelClass}>
          Date de sortie
          <input type="date" value={v.left_on} onChange={(e) => setV({ ...v, left_on: e.target.value })} aria-describedby={`${id}-sortie`} className={`${fieldClass} border-filet-champ`} />
        </label>
        <label className={labelClass}>
          Décision
          <select
            ref={decision}
            value={v.leave_reason}
            onChange={(e) => setV({ ...v, leave_reason: e.target.value })}
            aria-invalid={missing || undefined}
            aria-describedby={missing ? `${id}-decision ${id}-sortie` : `${id}-sortie`}
            className={`${fieldClass} border-filet-champ`}
          >
            <option value="">Aucune</option>
            {outputs.map((o) => (
              <option key={o.cle} value={o.cle}>
                {o.libelle}
              </option>
            ))}
          </select>
          <span id={`${id}-decision`} role="alert" className="font-normal text-alerte">
            {missing ? "Indique la décision de sortie : le registre la garde avec sa date." : ""}
          </span>
        </label>
      </div>
      <p id={`${id}-sortie`} className="m-0 text-xs text-texte-discret">
        Laisser vide tant que la personne est membre. La sortie reste inscrite au registre avec sa date.
      </p>
      <Buttons envoi={sending} libelle="Enregistrer" onCancel={onCancel} />
    </Form>
  );
}

// ── Les adresses e-mail (v1 `edit_emails`) ───────────────────────────────────

// Une principale où partent les notifications, des secondaires qui ouvrent la
// même porte une fois confirmées depuis leur boîte : une faute de frappe ne
// doit pas donner l'accès à un inconnu.
function Addresses({ membre: m, titleId, ouvrir: open }: { membre: MemberRecord; titleId: string; ouvrir: boolean }) {
  const client = useQueryClient();
  const uid = useId();
  const [input, setInput] = useState("");
  const [sending, setSending] = useState(false);
  const [announcement, setAnnouncement] = useState("");
  // Un refus de l'ajout marque le champ ; celui d'un retrait ou d'un renvoi ne
  // dit rien du champ, il s'annonce seulement.
  const [refusal, setRefusal] = useState<{ texte: string; champ: boolean } | null>(null);
  const [confirm, setConfirm] = useState<{ id: number; geste: "retirer" | "principale" } | null>(null);
  const title = useRef<HTMLHeadingElement>(null);
  const addressField = useRef<HTMLInputElement>(null);
  const trigger = useRef<HTMLElement | null>(null);
  // Le lien de l'ancienne page « Adresses » (`?intent=addresses`) amène la personne sur la section : titre visible et focalisé.
  useEffect(() => {
    if (!open) return;
    title.current?.scrollIntoView?.({ block: "start" });
    title.current?.focus();
    // Une seule fois, à l'ouverture de la fiche.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);
  // Après un geste qui retire le bouton (retrait, principale), le focus va au
  // titre de la section ; une confirmation annulée le rend à son bouton.
  const [focusAfter, setFocusAfter] = useState<"titre" | "declencheur" | null>(null);
  useEffect(() => {
    if (!focusAfter) return;
    const target = focusAfter === "declencheur" && trigger.current?.isConnected ? trigger.current : title.current;
    target?.focus();
    setFocusAfter(null);
  }, [focusAfter, m]);

  const apply = async (action: () => Promise<MemberRecord>, success: string, after: "titre" | "champ" | null) => {
    if (sending) return;
    setSending(true);
    setRefusal(null);
    try {
      const record = await action();
      client.setQueryData(["administratif", "membre", m.id], record);
      void client.invalidateQueries({ queryKey: ["administratif", "membres"] });
      setConfirm(null);
      setAnnouncement(success);
      if (after === "titre") setFocusAfter("titre");
      if (after === "champ") addressField.current?.focus();
      return true;
    } catch (e) {
      const r = refusalOf(e);
      setAnnouncement("");
      setRefusal({ texte: r.champs?.email?.join(" ") || refusalMessage(r, "Le changement n'a pas abouti. Réessaie."), champ: after === "champ" });
      return false;
    } finally {
      setSending(false);
    }
  };

  const add = async (e: FormEvent) => {
    e.preventDefault();
    const email = input.trim();
    if (!email) {
      setRefusal({ texte: "Indique l'adresse à ajouter.", champ: true });
      addressField.current?.focus();
      return;
    }
    const ok = await apply(() => addAddress(m.id, email), `Lien de confirmation envoyé à ${email}.`, "champ");
    if (ok) setInput("");
    else addressField.current?.focus();
  };

  const request = (id: number, gesture: "retirer" | "principale", button: HTMLElement) => {
    trigger.current = button;
    setRefusal(null);
    setConfirm({ id, geste: gesture });
  };

  return (
    <section aria-labelledby={`${titleId}-adresses`} data-testid="addresses">
      <h3 id={`${titleId}-adresses`} ref={title} tabIndex={-1} className="m-0 mb-2 text-sm font-black text-encre focus:outline-none">
        Adresses e-mail
      </h3>
      <p role="status" className="m-0 mb-2 text-sm text-ton-succes empty:hidden">
        {announcement}
      </p>
      {m.adresses.refus && (
        <p className="m-0 mb-2 text-sm text-encre-douce" data-testid="adresses-refus">
          {m.adresses.refus.message}
        </p>
      )}
      <ul className="m-0 flex list-none flex-col divide-y divide-encre/7 p-0 text-sm">
        {m.adresses.principale && (
          <li className="flex flex-wrap items-center gap-2 py-2">
            <span className="min-w-0 break-all text-encre">{m.adresses.principale}</span>
            <Badge ton="bg-tuile-lavande text-prune">Principale</Badge>
          </li>
        )}
        {m.adresses.secondaires.map((a) => (
          <li key={a.id} className="flex flex-col gap-2 py-2">
            <div className="flex flex-wrap items-center gap-2">
              <span className="min-w-0 break-all text-encre">{a.email}</span>
              {a.confirmee ? <Badge ton="bg-tuile-pousse text-ton-succes">Confirmée</Badge> : <Badge ton="bg-tuile-ble text-ton-attention">En attente de confirmation</Badge>}
            </div>
            {!m.adresses.refus && (
            <div className="flex flex-wrap gap-2">
              {a.confirmee ? (
                <button type="button" aria-expanded={confirm?.id === a.id && confirm.geste === "principale"} onClick={(e) => request(a.id, "principale", e.currentTarget)} className={secondaryClass}>
                  Rendre principale<span className="sr-only"> : {a.email}</span>
                </button>
              ) : (
                <button
                  type="button"
                  aria-disabled={sending || undefined}
                  onClick={() => void apply(() => resendLink(m.id, a.id), `Lien de confirmation renvoyé à ${a.email}.`, null)}
                  className={`${secondaryClass} aria-disabled:opacity-60`}
                >
                  Renvoyer le lien<span className="sr-only"> à {a.email}</span>
                </button>
              )}
              <button
                type="button"
                aria-expanded={confirm?.id === a.id && confirm.geste === "retirer"}
                onClick={(e) => request(a.id, "retirer", e.currentTarget)}
                className={`${secondaryClass} text-ton-erreur`}
              >
                Retirer<span className="sr-only"> {a.email}</span>
              </button>
            </div>
            )}
            {confirm?.id === a.id && (
              <ConfirmationAddress
                texte={
                  confirm.geste === "retirer"
                    ? `Retirer ${a.email} ? Elle ne permettra plus de se connecter.`
                    : `Les notifications partiront désormais à ${a.email}. L'adresse principale actuelle reste une adresse secondaire.`
                }
                libelle={confirm.geste === "retirer" ? "Retirer l'adresse" : "Rendre principale"}
                envoi={sending}
                onCancel={() => {
                  setConfirm(null);
                  setFocusAfter("declencheur");
                }}
                onConfirm={() =>
                  void (confirm.geste === "retirer"
                    ? apply(() => removeAddress(m.id, a.id), `${a.email} est retirée.`, "titre")
                    : apply(() => renderMain(m.id, a.id), `${a.email} est maintenant l'adresse principale.`, "titre"))
                }
              />
            )}
          </li>
        ))}
      </ul>
      {!m.adresses.refus && (
      <form onSubmit={(e) => void add(e)} className="mt-3 flex flex-col gap-2" noValidate aria-label="Ajouter une adresse e-mail">
        <label className={labelClass}>
          Ajouter une adresse
          <input
            ref={addressField}
            type="email"
            autoComplete="off"
            value={input}
            onChange={(e) => setInput(e.target.value)}
            placeholder="autre.adresse@exemple.org"
            aria-invalid={refusal?.champ || undefined}
            aria-describedby={refusal?.champ ? `${uid}-refus ${uid}-aide` : `${uid}-aide`}
            className={`${fieldClass} border-filet-champ`}
          />
        </label>
        {refusal && (
          <p id={`${uid}-refus`} role="alert" className="m-0 text-sm font-bold text-alerte">
            {refusal.texte}
          </p>
        )}
        <p id={`${uid}-aide`} className="m-0 text-xs text-texte-discret">
          Un lien de confirmation part à l'adresse ajoutée ; elle sert dès qu'on l'a suivi.
        </p>
        <div>
          <button type="submit" aria-disabled={sending || undefined} className={`${buttonClass} bg-encre text-white aria-disabled:opacity-60`}>
            Ajouter l'adresse
          </button>
        </div>
      </form>
      )}
    </section>
  );
}

function ConfirmationAddress({ texte: text, libelle: label, envoi: sending, onCancel, onConfirm }: { texte: string; libelle: string; envoi: boolean; onCancel: () => void; onConfirm: () => void }) {
  const ref = useRef<HTMLButtonElement>(null);
  useEffect(() => ref.current?.focus(), []);
  return (
    <div role="group" aria-label={label} className="flex flex-col gap-2 rounded-xl border border-encre/10 bg-fond-vide/60 p-3">
      <p className="m-0 text-sm text-encre-douce">{text}</p>
      <div className="flex flex-wrap gap-2">
        <button ref={ref} type="button" aria-disabled={sending || undefined} onClick={() => !sending && onConfirm()} className={`${buttonClass} bg-encre text-white aria-disabled:opacity-60`}>
          {sending ? "Envoi…" : label}
        </button>
        <button type="button" onClick={onCancel} className={secondaryClass}>
          Annuler
        </button>
      </div>
    </div>
  );
}
