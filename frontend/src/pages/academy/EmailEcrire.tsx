import { useEffect, useId, useRef, useState, type FormEvent } from "react";
import { useNavigate, useParams, useSearchParams } from "react-router";
import { ApiError } from "../../api/client";
import { envoyerFichier, tailleLisible } from "../../api/envoiDirect";
import { useEcrire, useFormulaireMessage, type FormulaireMessage } from "../../api/academyEmails";
import { EditeurRiche, type EditeurHandle } from "../messagerie/EditeurRiche";
import { texteDe } from "../messagerie/riche";
import { ListeCherchable } from "../../ui/ListeCherchable";
import { bouton, carte, focus } from "./CadreAcademy";
import { EnteteSession, Lien } from "./EnteteSession";
import { FilSession } from "./Presences";

// « Écrire aux participant·es » (v1 `participant_lists/messages#new`). L'ordre suit
// le geste, comme en v1 : d'où je repars, à qui, comment (Cci ou visibles, qui en
// Cc), quoi, avec quels fichiers, puis Envoyer. L'envoi ne part que de l'écran
// (`POST /participant_lists/:id/messages`, refusé à un jeton) ; l'e-mail s'ouvre
// ensuite tel qu'il part, et se relit seul tant qu'il est en file.

const legende = "m-0 p-0 text-[15px] font-extrabold text-encre";
const aide = "m-0 text-sm text-texte-discret";
const champ = `min-h-11 w-full rounded-xl border border-filet-champ bg-white px-3 text-[15px] text-encre ${focus}`;
const caseACocher = `mt-0.5 size-5 shrink-0 accent-brand-700 ${focus}`;
const ligneCase = "flex min-h-11 items-start gap-3 py-1.5";
const secondaire = `${bouton} border border-encre/20 bg-white text-encre`;

const sansAccents = (t: string) =>
  t
    .normalize("NFD")
    .replace(/[̀-ͯ]/g, "")
    .toLowerCase();

export function EmailEcrire() {
  const { id } = useParams();
  const [params, setParams] = useSearchParams();
  const from = params.get("from");
  const page = useFormulaireMessage(id, from);
  // Repartir d'un e-mail remonte le formulaire : le focus va alors à ce qui a changé.
  const [repris, setRepris] = useState(false);
  const interdit = page.error instanceof ApiError && page.error.status === 403;
  const introuvable = page.error instanceof ApiError && page.error.status === 404;

  return (
    <div className="flex max-w-[1280px] flex-col gap-6">
      <FilSession id={id} nom={page.data?.entete.session.nom} parent={{ libelle: "E-mails", vers: `/academy/sessions/${id}/emails` }} page="Écrire aux participant·es" />
      {page.isPending && page.fetchStatus !== "idle" ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement du formulaire…
        </p>
      ) : interdit ? (
        <p className="m-0 text-encre-douce">Tu ne fais que lire cette session : tu ne peux pas y écrire aux participant·es.</p>
      ) : introuvable || !page.data ? (
        page.isError && !introuvable ? (
          <div role="alert" className="flex flex-wrap items-center gap-3">
            <p className="m-0">Impossible de charger le formulaire.</p>
            <button type="button" onClick={() => void page.refetch()} className={`${bouton} bg-encre text-white`}>
              Réessayer
            </button>
          </div>
        ) : (
          <p className="m-0 text-encre-douce">Cette session est introuvable, ou tu n'y as pas accès.</p>
        )
      ) : (
        <>
          <EnteteSession entete={page.data.entete} actif="emails" />
          <p role="status" className={page.isPlaceholderData ? "m-0 text-texte-discret" : "sr-only"}>
            {page.isPlaceholderData ? "Chargement de l'e-mail repris…" : ""}
          </p>
          {/* Repartir d'un autre e-mail recharge un formulaire neuf, prérempli. */}
          <Formulaire
            key={page.data.source?.id ?? "vierge"}
            f={page.data}
            sessionId={Number(id)}
            viserAuMontage={repris}
            repartir={(v) => {
              setRepris(true);
              setParams(
                (p) => {
                  const n = new URLSearchParams(p);
                  if (v) n.set("from", v);
                  else n.delete("from");
                  return n;
                },
                { replace: true },
              );
            }}
          />
        </>
      )}
    </div>
  );
}

type Erreur = { texte: string; cible: "alerte" | "destinataires" | "objet" | "message" | "fichiers"; n: number };

function Formulaire({ f, sessionId, repartir, viserAuMontage }: { f: FormulaireMessage; sessionId: number; repartir: (from: string) => void; viserAuMontage: boolean }) {
  const ids = useId();
  const navigate = useNavigate();
  const ecrire = useEcrire(sessionId);
  const [coches, setCoches] = useState<Set<number>>(() => new Set(f.candidates.filter((c) => c.checked).map((c) => c.registration_id)));
  const [cherche, setCherche] = useState("");
  const [mode, setMode] = useState<string>(f.source?.recipients_mode ?? "bcc");
  const [cc, setCc] = useState(true);
  const [objet, setObjet] = useState(f.source?.subject ?? "");
  const [corps, setCorps] = useState(f.source?.body_html ?? "");
  const [fichiers, setFichiers] = useState<File[]>([]);
  const [repris, setRepris] = useState<Set<number>>(() => new Set((f.source?.files ?? []).map((x) => x.id)));
  const [documents, setDocuments] = useState<Set<number>>(() => new Set());
  const [envoi, setEnvoi] = useState(false);
  const [erreur, setErreur] = useState<Erreur | null>(null);
  const [annonce, setAnnonce] = useState("");
  const editeur = useRef<EditeurHandle>(null);
  const objetRef = useRef<HTMLInputElement>(null);
  const alerte = useRef<HTMLParagraphElement>(null);
  const premierDestinataire = useRef<HTMLInputElement>(null);
  const choixFichiers = useRef<HTMLInputElement>(null);

  const titre = useRef<HTMLHeadingElement>(null);
  const note = useRef<HTMLParagraphElement>(null);
  useEffect(() => {
    if (viserAuMontage) (note.current ?? titre.current)?.focus();
    // Au montage seulement : le formulaire est remonté à chaque e-mail repris.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  // Le focus suit l'erreur, une fois l'alerte posée dans le DOM.
  useEffect(() => {
    if (!erreur) return;
    if (erreur.cible === "objet") objetRef.current?.focus();
    else if (erreur.cible === "message") editeur.current?.focus();
    else if (erreur.cible === "destinataires") (premierDestinataire.current ?? alerte.current)?.focus();
    else if (erreur.cible === "fichiers") choixFichiers.current?.focus();
    else alerte.current?.focus();
  }, [erreur]);
  const dire = (texte: string, cible: Erreur["cible"] = "alerte") => setErreur((x) => ({ texte, cible, n: (x?.n ?? 0) + 1 }));
  // Le champ fautif le dit, et nomme l'alerte qui explique pourquoi.
  const idErreur = `${ids}-erreur`;
  const fautif = (cible: Erreur["cible"]) => erreur?.cible === cible;
  const decrit = (cible: Erreur["cible"], autres?: string) => [autres, fautif(cible) ? idErreur : null].filter(Boolean).join(" ") || undefined;

  const joignables = f.candidates.filter((c) => c.email);
  const visibles = cherche.trim() ? f.candidates.filter((c) => sansAccents(`${c.name ?? ""} ${c.email ?? ""}`).includes(sansAccents(cherche.trim()))) : f.candidates;
  // Le focus d'un refus « personne n'est coché » va à la première case cochable affichée.
  const premierJoignable = visibles.find((c) => c.email);
  const nbCoches = joignables.filter((c) => coches.has(c.registration_id)).length;
  const basculer = <T,>(ensemble: Set<T>, valeur: T) => {
    const n = new Set(ensemble);
    if (n.has(valeur)) n.delete(valeur);
    else n.add(valeur);
    return n;
  };
  const cocherVisibles = (oui: boolean) => {
    const n = new Set(coches);
    for (const c of visibles) if (c.email) (oui ? n.add(c.registration_id) : n.delete(c.registration_id));
    setCoches(n);
    const n2 = visibles.filter((c) => c.email).length;
    setAnnonce(`${n2} ${n2 > 1 ? "personnes" : "personne"} ${oui ? "cochée" : "décochée"}${n2 > 1 ? "s" : ""}.`);
  };

  const poids =
    fichiers.reduce((t, x) => t + x.size, 0) +
    (f.source?.files ?? []).filter((x) => repris.has(x.id)).reduce((t, x) => t + x.size, 0) +
    f.documents.filter((d) => documents.has(d.id)).reduce((t, d) => t + d.size, 0);
  const tropLourd = poids > f.max_bytes;

  const envoyer = async (e: FormEvent) => {
    e.preventDefault();
    if (envoi) return;
    setAnnonce("");
    if (nbCoches === 0) return dire("Coche au moins une personne à qui écrire.", "destinataires");
    if (!objet.trim()) return dire("L'objet manque.", "objet");
    const html = editeur.current?.html() ?? corps;
    if (!texteDe(html).trim()) return dire("Le message est vide.", "message");
    if (tropLourd) return dire(`Les pièces jointes dépassent ${tailleLisible(f.max_bytes)} au total : retire un fichier.`, "fichiers");
    setEnvoi(true);
    try {
      const signes: string[] = [];
      for (const x of fichiers) signes.push(await envoyerFichier(x, { hubId: null }));
      const r = await ecrire.mutateAsync({
        subject: objet.trim(),
        body: html,
        recipients_mode: mode,
        participant_ids: joignables.filter((c) => coches.has(c.registration_id)).map((c) => c.registration_id),
        cc_facilitators: f.facilitators.length > 0 && cc,
        files: signes,
        document_ids: [...documents],
        ...(f.source ? { source_message_id: f.source.id } : {}),
        carried_file_ids: [...repris],
      });
      navigate(`/academy/sessions/${sessionId}/messages/${r.message.id}`, { state: { envoye: true } });
    } catch (x) {
      setEnvoi(false);
      const code = x instanceof ApiError ? x.code : null;
      const messages = x instanceof ApiError ? ((x.details.error as { messages?: string[]; message?: string } | undefined) ?? {}) : {};
      dire(
        code === "invalid" && messages.messages?.length
          ? `L'e-mail n'est pas parti : ${messages.messages.join(" ")}`
          : code === "too_many"
            ? (messages.message ?? "Beaucoup d'e-mails en une heure : réessaie un peu plus tard.")
            : code === "read_only_project"
              ? "Tu ne fais que lire cette session : l'e-mail ne part pas d'ici."
              : code === "too_large"
                ? "Un fichier est trop lourd pour être envoyé."
                : "L'e-mail n'est pas parti. Réessaie dans un instant.",
      );
    }
  };

  return (
    <form onSubmit={(e) => void envoyer(e)} noValidate className="flex max-w-3xl flex-col gap-6" aria-labelledby={`${ids}-titre`} data-testid="message-form">
      <div className="flex flex-col gap-1">
        <h2 id={`${ids}-titre`} ref={titre} tabIndex={-1} className="m-0 text-2xl font-extrabold text-encre outline-none">
          Écrire aux participant·es
        </h2>
        <p className={aide} data-testid="message-channel">
          {f.channel}
        </p>
      </div>
      <p role="status" className="sr-only" data-testid="ecrire-annonce">
        {annonce}
      </p>

      {(f.reusable.length > 0 || f.source) && (
        <div className="flex flex-col gap-3 rounded-2xl border border-encre/10 bg-fond-vide/60 p-4" data-testid="message-reuse">
          {f.source && (
            <p ref={note} tabIndex={-1} className="m-0 text-[15px] text-encre outline-none" data-testid="message-reused-from">
              {f.source.reused_from}
            </p>
          )}
          {f.reusable.length > 0 && (
            <div className="flex min-w-0 flex-col gap-1">
              {/* Le libellé du champ est lu par la liste elle-même ; celui-ci se voit. */}
              <span aria-hidden="true" className="text-sm font-bold text-encre-douce">
                Repartir d'un e-mail déjà envoyé
              </span>
              <ListeCherchable
                etiquette="Repartir d'un e-mail déjà envoyé"
                options={[
                  { valeur: "", libelle: "Aucun, partir d'une page blanche" },
                  ...(f.source ? [{ valeur: String(f.source.id), libelle: f.source.subject }] : []),
                  ...f.reusable.map((r) => ({ valeur: String(r.id), libelle: r.label })),
                ]}
                valeur={f.source ? String(f.source.id) : ""}
                onChoisir={repartir}
                testId="message-reuse-select"
              />
            </div>
          )}
          {f.source && f.reusable.length === 0 && (
            <button type="button" onClick={() => repartir("")} className={`${secondaire} self-start`}>
              Repartir d'une page blanche
            </button>
          )}
        </div>
      )}

      {erreur && (
        <p key={erreur.n} id={idErreur} ref={alerte} role="alert" tabIndex={-1} className="m-0 rounded-xl bg-tuile-rose px-4 py-3 font-bold text-ton-erreur focus:outline-none" data-testid="ecrire-erreur">
          {erreur.texte}
        </p>
      )}

      <fieldset
        className={`${carte} m-0 flex min-w-0 flex-col gap-3 border-0 p-5`}
        data-testid="message-recipients"
        aria-describedby={decrit("destinataires", `${ids}-dest-aide`)}
        aria-invalid={fautif("destinataires") || undefined}
      >
        <legend className={`${legende} float-left w-full`}>
          Destinataires · {nbCoches} {nbCoches > 1 ? "personnes" : "personne"}
        </legend>
        <p id={`${ids}-dest-aide`} className={aide}>
          {f.recipients_hint}
        </p>
        {f.candidates.length === 0 ? (
          <p className="m-0 rounded-xl border border-dashed border-encre/20 px-4 py-4 text-texte-discret">Personne n'est inscrit à cette session pour l'instant.</p>
        ) : (
          <>
            <div className="flex flex-wrap items-end gap-3">
              <label className="flex w-full min-w-0 flex-col gap-1 sm:w-auto sm:flex-1">
                <span className="text-sm font-bold text-encre-douce">Chercher une personne</span>
                <input type="search" value={cherche} onChange={(e) => setCherche(e.target.value)} className={`${champ} min-w-0`} data-testid="dest-recherche" />
              </label>
              <button type="button" onClick={() => cocherVisibles(true)} className={secondaire}>
                {cherche.trim() ? "Cocher celles-ci" : "Tout cocher"}
              </button>
              <button type="button" onClick={() => cocherVisibles(false)} className={secondaire}>
                {cherche.trim() ? "Décocher celles-ci" : "Tout décocher"}
              </button>
            </div>
            <p className={cherche.trim() ? aide : "sr-only"} aria-live="polite">
              {!cherche.trim() ? "" : visibles.length === 0 ? "Personne ne correspond." : visibles.length === 1 ? "1 personne affichée" : `${visibles.length} personnes affichées`}
            </p>
            <ul className="m-0 grid list-none gap-x-6 p-0 sm:grid-cols-2">
              {visibles.map((c) => (
                <li key={c.registration_id}>
                  <label className={`${ligneCase} ${c.email ? "text-encre" : "text-texte-discret"}`} data-testid="message-recipient">
                    <input
                      ref={c.registration_id === premierJoignable?.registration_id ? premierDestinataire : undefined}
                      type="checkbox"
                      className={caseACocher}
                      checked={Boolean(c.email) && coches.has(c.registration_id)}
                      disabled={!c.email}
                      onChange={() => setCoches((s) => basculer(s, c.registration_id))}
                    />
                    <span className="min-w-0">
                      <span className="font-semibold">{c.name}</span>
                      <span className="block text-sm text-texte-discret [overflow-wrap:anywhere]">{c.email ?? "pas d'adresse e-mail"}</span>
                    </span>
                  </label>
                </li>
              ))}
            </ul>
          </>
        )}
      </fieldset>

      <fieldset className={`${carte} m-0 flex min-w-0 flex-col gap-2 border-0 p-5`} data-testid="message-mode">
        <legend className={`${legende} float-left w-full`}>Les adresses des destinataires</legend>
        {f.modes.map((m) => (
          <label key={m.value} className={ligneCase}>
            <input type="radio" name={`${ids}-mode`} value={m.value} checked={mode === m.value} onChange={() => setMode(m.value)} className={caseACocher} />
            <span className="min-w-0">
              <span className="font-semibold text-encre">{m.label}</span>
              <span className="block text-sm text-texte-discret">{m.hint}</span>
            </span>
          </label>
        ))}
      </fieldset>

      <fieldset className={`${carte} m-0 flex min-w-0 flex-col gap-2 border-0 p-5`} data-testid="message-cc">
        <legend className={`${legende} float-left w-full`}>En copie</legend>
        {f.facilitators.length > 0 ? (
          <label className={ligneCase}>
            <input type="checkbox" checked={cc} onChange={(e) => setCc(e.target.checked)} className={caseACocher} />
            <span className="min-w-0">
              <span className="font-semibold text-encre">Les animateur·rices de la session</span>
              <span className="block text-sm text-texte-discret [overflow-wrap:anywhere]">{f.facilitators.map((x) => `${x.name} (${x.email})`).join(", ")}</span>
            </span>
          </label>
        ) : (
          <p className={aide}>Aucun·e animateur·rice avec une adresse e-mail sur cette session.</p>
        )}
      </fieldset>

      <div className={`${carte} flex flex-col gap-4 p-5`}>
        <label className="flex flex-col gap-1">
          <span className="text-[15px] font-extrabold text-encre">Objet</span>
          <input
            ref={objetRef}
            value={objet}
            onChange={(e) => setObjet(e.target.value)}
            maxLength={200}
            required
            aria-invalid={fautif("objet") || undefined}
            aria-describedby={decrit("objet")}
            placeholder={f.subject_placeholder}
            className={champ}
            data-testid="message-subject"
          />
        </label>
        <div className="flex flex-col gap-1">
          <span id={`${ids}-corps-label`} className="text-[15px] font-extrabold text-encre">
            Message
          </span>
          <div className="rounded-xl border border-encre/20 bg-white" data-testid="message-body">
            <EditeurRiche
              ref={editeur}
              id={`${ids}-corps`}
              label="Message"
              labelledBy={`${ids}-corps-label`}
              placeholder={f.body_placeholder}
              initial={f.source?.body_html ?? ""}
              describedBy={decrit("message", `${ids}-pied`)}
              invalid={fautif("message")}
              onChange={setCorps}
            />
          </div>
          <p id={`${ids}-pied`} className={`${aide} [overflow-wrap:anywhere]`} data-testid="message-footer-hint">
            {f.footer_hint}
          </p>
        </div>
      </div>

      <fieldset className={`${carte} m-0 flex min-w-0 flex-col gap-3 border-0 p-5`} data-testid="message-files" aria-describedby={`${ids}-poids`}>
        <legend className={`${legende} float-left w-full`}>Pièces jointes</legend>
        <p id={`${ids}-poids`} className={`${aide} ${tropLourd ? "font-bold text-ton-erreur" : ""}`} aria-live="polite">
          {poids > 0 ? `${tailleLisible(poids)} sur ${tailleLisible(f.max_bytes)} au plus.` : f.files_hint}
        </p>
        <label className="flex flex-col gap-1">
          <span className="text-sm font-bold text-encre-douce">Ajouter des fichiers de l'ordinateur</span>
          <input
            ref={choixFichiers}
            type="file"
            aria-invalid={fautif("fichiers") || undefined}
            aria-describedby={decrit("fichiers")}
            multiple
            onChange={(e) => {
              const choisis = Array.from(e.target.files ?? []);
              if (choisis.length) setFichiers((l) => [...l, ...choisis]);
              e.target.value = "";
            }}
            className={`min-h-11 text-[15px] text-encre-douce file:mr-3 file:min-h-11 file:rounded-full file:border file:border-loam-900/20 file:bg-white file:px-4 file:font-bold ${focus}`}
            data-testid="message-files-input"
          />
        </label>
        {fichiers.length > 0 && (
          <ul className="m-0 flex list-none flex-col p-0" data-testid="message-fichiers">
            {fichiers.map((x, i) => (
              <li key={`${x.name}-${i}`} className="flex min-h-11 flex-wrap items-center justify-between gap-2">
                <span className="min-w-0 [overflow-wrap:anywhere]">
                  {x.name} <span className="text-sm text-texte-discret">{tailleLisible(x.size)}</span>
                </span>
                <button
                  type="button"
                  onClick={() => {
                    setFichiers((l) => l.filter((_, j) => j !== i));
                    setAnnonce(`${x.name} retiré.`);
                    choixFichiers.current?.focus();
                  }}
                  className={`${bouton} px-3 text-prune underline`}
                  aria-label={`Retirer ${x.name}`}
                >
                  Retirer
                </button>
              </li>
            ))}
          </ul>
        )}
        {(f.source?.files ?? []).length > 0 && (
          <div className="flex flex-col">
            <p className="m-0 text-sm font-bold text-encre-douce">Repris de l'e-mail d'origine</p>
            <ul className="m-0 list-none p-0" data-testid="message-carried-files">
              {f.source!.files.map((x) => (
                <li key={x.id}>
                  <label className={ligneCase}>
                    <input type="checkbox" checked={repris.has(x.id)} onChange={() => setRepris((s) => basculer(s, x.id))} className={caseACocher} />
                    <span className="min-w-0 [overflow-wrap:anywhere]">
                      {x.name} <span className="text-sm text-texte-discret">{x.size_label}</span>
                    </span>
                  </label>
                </li>
              ))}
            </ul>
          </div>
        )}
        {f.documents.length > 0 && (
          <div className="flex flex-col">
            <p className="m-0 text-sm font-bold text-encre-douce">Documents de la session</p>
            <ul className="m-0 list-none p-0" data-testid="message-documents">
              {f.documents.map((d) => (
                <li key={d.id}>
                  <label className={ligneCase}>
                    <input type="checkbox" checked={documents.has(d.id)} onChange={() => setDocuments((s) => basculer(s, d.id))} className={caseACocher} />
                    <span className="min-w-0 [overflow-wrap:anywhere]">
                      {d.name} <span className="text-sm text-texte-discret">{d.size_label}</span>
                    </span>
                  </label>
                </li>
              ))}
            </ul>
          </div>
        )}
      </fieldset>

      <div className="flex flex-wrap items-center gap-3">
        <button type="submit" aria-disabled={envoi || undefined} className={`${bouton} bg-encre text-white`} data-testid="message-send">
          {envoi ? "Envoi…" : "Envoyer"}
        </button>
        <Lien url={f.emails_url} className={`${bouton} text-encre-douce`}>
          Annuler
        </Lien>
      </div>
    </form>
  );
}
