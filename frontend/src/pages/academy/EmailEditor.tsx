import { useEffect, useId, useRef, useState, type FormEvent } from "react";
import { useNavigate, useParams, useSearchParams } from "react-router";
import { ApiError } from "../../api/client";
import { sendFile, readableSize } from "../../api/directUpload";
import { useWrite, useMessageForm, type MessageForm } from "../../api/academyEmails";
import { DocumentEditor, type EditorHandle } from "../messaging/RichEditor";
import { textOf } from "../messaging/rich";
import { SearchableList } from "../../ui/SearchableList";
import { button as buttonClass, card as cardClass, focus } from "./AcademyLayout";
import { SessionHeader, AppLink } from "./SessionHeader";
import { SessionThread } from "./Attendances";

// « Écrire aux participant·es » (v1 `participant_lists/messages#new`). L'ordre suit
// le geste, comme en v1 : d'où je repars, à qui, comment (Cci ou visibles, qui en
// Cc), quoi, avec quels fichiers, puis Envoyer. L'envoi ne part que de l'écran
// (`POST /participant_lists/:id/messages`, refusé à un jeton) ; l'e-mail s'ouvre
// ensuite tel qu'il part, et se relit seul tant qu'il est en file.

const captionClass = "m-0 p-0 text-[15px] font-extrabold text-encre";
const helpClass = "m-0 text-sm text-texte-discret";
const fieldClass = `min-h-11 w-full rounded-xl border border-filet-champ bg-white px-3 text-[15px] text-encre ${focus}`;
const checkbox = `mt-0.5 size-5 shrink-0 accent-prune ${focus}`;
const checkboxRowClass = "flex min-h-11 items-start gap-3 py-1.5";
const secondaryClass = `${buttonClass} border border-encre/20 bg-white text-encre`;

const withoutAccents = (t: string) =>
  t
    .normalize("NFD")
    .replace(/[̀-ͯ]/g, "")
    .toLowerCase();

export function WriteEmail() {
  const { id } = useParams();
  const [params, setParams] = useSearchParams();
  const from = params.get("from");
  const page = useMessageForm(id, from);
  // Repartir d'un e-mail remonte le formulaire : le focus va alors à ce qui a changé.
  const [resumed, setResumed] = useState(false);
  const forbidden = page.error instanceof ApiError && page.error.status === 403;
  const notFound = page.error instanceof ApiError && page.error.status === 404;

  return (
    <div className="flex max-w-page flex-col gap-6">
      <SessionThread id={id} nom={page.data?.entete.session.nom} parent={{ libelle: "E-mails", to: `/academy/sessions/${id}/emails` }} page="Écrire aux participant·es" />
      {page.isPending && page.fetchStatus !== "idle" ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement du formulaire…
        </p>
      ) : forbidden ? (
        <p className="m-0 text-encre-douce">Tu ne fais que lire cette session : tu ne peux pas y écrire aux participant·es.</p>
      ) : notFound || !page.data ? (
        page.isError && !notFound ? (
          <div role="alert" className="flex flex-wrap items-center gap-3">
            <p className="m-0">Impossible de charger le formulaire.</p>
            <button type="button" onClick={() => void page.refetch()} className={`${buttonClass} bg-encre text-white`}>
              Réessayer
            </button>
          </div>
        ) : (
          <p className="m-0 text-encre-douce">Cette session est introuvable, ou tu n'y as pas accès.</p>
        )
      ) : (
        <>
          <SessionHeader entete={page.data.entete} actif="emails" />
          <p role="status" className={page.isPlaceholderData ? "m-0 text-texte-discret" : "sr-only"}>
            {page.isPlaceholderData ? "Chargement de l'e-mail repris…" : ""}
          </p>
          {/* Repartir d'un autre e-mail recharge un formulaire neuf, prérempli. */}
          <Form
            key={page.data.source?.id ?? "vierge"}
            f={page.data}
            sessionId={Number(id)}
            aimToMount={resumed}
            distribute={(v) => {
              setResumed(true);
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

type Error = { texte: string; cible: "alerte" | "destinataires" | "objet" | "message" | "fichiers"; n: number };

function Form({ f, sessionId, distribute: distribute, aimToMount }: { f: MessageForm; sessionId: number; distribute: (from: string) => void; aimToMount: boolean }) {
  const ids = useId();
  const navigate = useNavigate();
  const write = useWrite(sessionId);
  const [checkmarks, setCheckmarks] = useState<Set<number>>(() => new Set(f.candidates.filter((c) => c.checked).map((c) => c.registration_id)));
  const [searched, setSearched] = useState("");
  const [mode, setMode] = useState<string>(f.source?.recipients_mode ?? "bcc");
  const [cc, setCc] = useState(true);
  const [object, setObject] = useState(f.source?.subject ?? "");
  const [body, setBody] = useState(f.source?.body_html ?? "");
  const [files, setFiles] = useState<File[]>([]);
  const [resumed, setResumed] = useState<Set<number>>(() => new Set((f.source?.files ?? []).map((x) => x.id)));
  const [documents, setDocuments] = useState<Set<number>>(() => new Set());
  const [sending, setSending] = useState(false);
  const [error, setError] = useState<Error | null>(null);
  const [announcement, setAnnouncement] = useState("");
  const editor = useRef<EditorHandle>(null);
  const objectRef = useRef<HTMLInputElement>(null);
  const alert = useRef<HTMLParagraphElement>(null);
  const firstRecipient = useRef<HTMLInputElement>(null);
  const fileChoice = useRef<HTMLInputElement>(null);

  const title = useRef<HTMLHeadingElement>(null);
  const note = useRef<HTMLParagraphElement>(null);
  useEffect(() => {
    if (aimToMount) (note.current ?? title.current)?.focus();
    // Au montage seulement : le formulaire est remonté à chaque e-mail repris.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  // Le focus suit l'erreur, une fois l'alerte posée dans le DOM.
  useEffect(() => {
    if (!error) return;
    if (error.cible === "objet") objectRef.current?.focus();
    else if (error.cible === "message") editor.current?.focus();
    else if (error.cible === "destinataires") (firstRecipient.current ?? alert.current)?.focus();
    else if (error.cible === "fichiers") fileChoice.current?.focus();
    else alert.current?.focus();
  }, [error]);
  const say = (text: string, target: Error["cible"] = "alerte") => setError((x) => ({ texte: text, cible: target, n: (x?.n ?? 0) + 1 }));
  // Le champ fautif le dit, et nomme l'alerte qui explique pourquoi.
  const errorId = `${ids}-erreur`;
  const faulty = (target: Error["cible"]) => error?.cible === target;
  const described = (target: Error["cible"], other?: string) => [other, faulty(target) ? errorId : null].filter(Boolean).join(" ") || undefined;

  const attachable = f.candidates.filter((c) => c.email);
  const visible = searched.trim() ? f.candidates.filter((c) => withoutAccents(`${c.name ?? ""} ${c.email ?? ""}`).includes(withoutAccents(searched.trim()))) : f.candidates;
  // Le focus d'un refus « personne n'est coché » va à la première case cochable affichée.
  const firstReachable = visible.find((c) => c.email);
  const nbCheckmarks = attachable.filter((c) => checkmarks.has(c.registration_id)).length;
  const toggle = <T,>(set: Set<T>, value: T) => {
    const n = new Set(set);
    if (n.has(value)) n.delete(value);
    else n.add(value);
    return n;
  };
  const checkVisible = (yes: boolean) => {
    const n = new Set(checkmarks);
    for (const c of visible) if (c.email) (yes ? n.add(c.registration_id) : n.delete(c.registration_id));
    setCheckmarks(n);
    const n2 = visible.filter((c) => c.email).length;
    setAnnouncement(`${n2} ${n2 > 1 ? "personnes" : "personne"} ${yes ? "cochée" : "décochée"}${n2 > 1 ? "s" : ""}.`);
  };

  const weight =
    files.reduce((t, x) => t + x.size, 0) +
    (f.source?.files ?? []).filter((x) => resumed.has(x.id)).reduce((t, x) => t + x.size, 0) +
    f.documents.filter((d) => documents.has(d.id)).reduce((t, d) => t + d.size, 0);
  const tooHeavy = weight > f.max_bytes;

  const send = async (e: FormEvent) => {
    e.preventDefault();
    if (sending) return;
    setAnnouncement("");
    if (nbCheckmarks === 0) return say("Coche au moins une personne à qui écrire.", "destinataires");
    if (!object.trim()) return say("L'objet manque.", "objet");
    const html = editor.current?.html() ?? body;
    if (!textOf(html).trim()) return say("Le message est vide.", "message");
    if (tooHeavy) return say(`Les pièces jointes dépassent ${readableSize(f.max_bytes)} au total : retire un fichier.`, "fichiers");
    setSending(true);
    try {
      const characters: string[] = [];
      for (const x of files) characters.push(await sendFile(x, { hubId: null }));
      const r = await write.mutateAsync({
        subject: object.trim(),
        body: html,
        recipients_mode: mode,
        participant_ids: attachable.filter((c) => checkmarks.has(c.registration_id)).map((c) => c.registration_id),
        cc_facilitators: f.facilitators.length > 0 && cc,
        files: characters,
        document_ids: [...documents],
        ...(f.source ? { source_message_id: f.source.id } : {}),
        carried_file_ids: [...resumed],
      });
      navigate(`/academy/sessions/${sessionId}/messages/${r.message.id}`, { state: { envoye: true } });
    } catch (x) {
      setSending(false);
      const code = x instanceof ApiError ? x.code : null;
      const messages = x instanceof ApiError ? ((x.details.error as { messages?: string[]; message?: string } | undefined) ?? {}) : {};
      say(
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
    <form onSubmit={(e) => void send(e)} noValidate className="flex max-w-3xl flex-col gap-6" aria-labelledby={`${ids}-titre`} data-testid="message-form">
      <div className="flex flex-col gap-1">
        <h2 id={`${ids}-titre`} ref={title} tabIndex={-1} className="m-0 text-2xl font-extrabold text-encre outline-none">
          Écrire aux participant·es
        </h2>
        <p className={helpClass} data-testid="message-channel">
          {f.channel}
        </p>
      </div>
      <p role="status" className="sr-only" data-testid="ecrire-annonce">
        {announcement}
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
              <SearchableList
                label="Repartir d'un e-mail déjà envoyé"
                options={[
                  { valeur: "", libelle: "Aucun, partir d'une page blanche" },
                  ...(f.source ? [{ valeur: String(f.source.id), libelle: f.source.subject }] : []),
                  ...f.reusable.map((r) => ({ valeur: String(r.id), libelle: r.label })),
                ]}
                valeur={f.source ? String(f.source.id) : ""}
                onChoose={distribute}
                testId="message-reuse-select"
              />
            </div>
          )}
          {f.source && f.reusable.length === 0 && (
            <button type="button" onClick={() => distribute("")} className={`${secondaryClass} self-start`}>
              Repartir d'une page blanche
            </button>
          )}
        </div>
      )}

      {error && (
        <p key={error.n} id={errorId} ref={alert} role="alert" tabIndex={-1} className="m-0 rounded-xl bg-tuile-rose px-4 py-3 font-bold text-ton-erreur focus:outline-none" data-testid="ecrire-erreur">
          {error.texte}
        </p>
      )}

      <fieldset
        className={`${cardClass} m-0 flex min-w-0 flex-col gap-3 border-0 p-5`}
        data-testid="message-recipients"
        aria-describedby={described("destinataires", `${ids}-dest-aide`)}
        aria-invalid={faulty("destinataires") || undefined}
      >
        <legend className={`${captionClass} float-left w-full`}>
          Destinataires · {nbCheckmarks} {nbCheckmarks > 1 ? "personnes" : "personne"}
        </legend>
        <p id={`${ids}-dest-aide`} className={helpClass}>
          {f.recipients_hint}
        </p>
        {f.candidates.length === 0 ? (
          <p className="m-0 rounded-vide bg-fond-vide px-5 py-6 text-center text-secondaire text-texte-discret">Personne n'est inscrit à cette session pour l'instant.</p>
        ) : (
          <>
            <div className="flex flex-wrap items-end gap-3">
              <label className="flex w-full min-w-0 flex-col gap-1 sm:w-auto sm:flex-1">
                <span className="text-sm font-bold text-encre-douce">Chercher une personne</span>
                <input type="search" value={searched} onChange={(e) => setSearched(e.target.value)} className={`${fieldClass} min-w-0`} data-testid="dest-recherche" />
              </label>
              <button type="button" onClick={() => checkVisible(true)} className={secondaryClass}>
                {searched.trim() ? "Cocher celles-ci" : "Tout cocher"}
              </button>
              <button type="button" onClick={() => checkVisible(false)} className={secondaryClass}>
                {searched.trim() ? "Décocher celles-ci" : "Tout décocher"}
              </button>
            </div>
            <p className={searched.trim() ? helpClass : "sr-only"} aria-live="polite">
              {!searched.trim() ? "" : visible.length === 0 ? "Personne ne correspond." : visible.length === 1 ? "1 personne affichée" : `${visible.length} personnes affichées`}
            </p>
            <ul className="m-0 grid list-none gap-x-6 p-0 sm:grid-cols-2">
              {visible.map((c) => (
                <li key={c.registration_id}>
                  <label className={`${checkboxRowClass} ${c.email ? "text-encre" : "text-texte-discret"}`} data-testid="message-recipient">
                    <input
                      ref={c.registration_id === firstReachable?.registration_id ? firstRecipient : undefined}
                      type="checkbox"
                      className={checkbox}
                      checked={Boolean(c.email) && checkmarks.has(c.registration_id)}
                      disabled={!c.email}
                      onChange={() => setCheckmarks((s) => toggle(s, c.registration_id))}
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

      <fieldset className={`${cardClass} m-0 flex min-w-0 flex-col gap-2 border-0 p-5`} data-testid="message-mode">
        <legend className={`${captionClass} float-left w-full`}>Les adresses des destinataires</legend>
        {f.modes.map((m) => (
          <label key={m.value} className={checkboxRowClass}>
            <input type="radio" name={`${ids}-mode`} value={m.value} checked={mode === m.value} onChange={() => setMode(m.value)} className={checkbox} />
            <span className="min-w-0">
              <span className="font-semibold text-encre">{m.label}</span>
              <span className="block text-sm text-texte-discret">{m.hint}</span>
            </span>
          </label>
        ))}
      </fieldset>

      <fieldset className={`${cardClass} m-0 flex min-w-0 flex-col gap-2 border-0 p-5`} data-testid="message-cc">
        <legend className={`${captionClass} float-left w-full`}>En copie</legend>
        {f.facilitators.length > 0 ? (
          <label className={checkboxRowClass}>
            <input type="checkbox" checked={cc} onChange={(e) => setCc(e.target.checked)} className={checkbox} />
            <span className="min-w-0">
              <span className="font-semibold text-encre">Les animateur·rices de la session</span>
              <span className="block text-sm text-texte-discret [overflow-wrap:anywhere]">{f.facilitators.map((x) => `${x.name} (${x.email})`).join(", ")}</span>
            </span>
          </label>
        ) : (
          <p className={helpClass}>Aucun·e animateur·rice avec une adresse e-mail sur cette session.</p>
        )}
      </fieldset>

      <div className={`${cardClass} flex flex-col gap-4 p-5`}>
        <label className="flex flex-col gap-1">
          <span className="text-[15px] font-extrabold text-encre">Objet</span>
          <input
            ref={objectRef}
            value={object}
            onChange={(e) => setObject(e.target.value)}
            maxLength={200}
            required
            aria-invalid={faulty("objet") || undefined}
            aria-describedby={described("objet")}
            placeholder={f.subject_placeholder}
            className={fieldClass}
            data-testid="message-subject"
          />
        </label>
        <div className="flex flex-col gap-1">
          <span id={`${ids}-corps-label`} className="text-[15px] font-extrabold text-encre">
            Message
          </span>
          <div className="rounded-xl border border-encre/20 bg-white" data-testid="message-body">
            <DocumentEditor
              ref={editor}
              id={`${ids}-corps`}
              label="Message"
              labelledBy={`${ids}-corps-label`}
              placeholder={f.body_placeholder}
              initial={f.source?.body_html ?? ""}
              describedBy={described("message", `${ids}-pied`)}
              invalid={faulty("message")}
              onChange={setBody}
            />
          </div>
          <p id={`${ids}-pied`} className={`${helpClass} [overflow-wrap:anywhere]`} data-testid="message-footer-hint">
            {f.footer_hint}
          </p>
        </div>
      </div>

      <fieldset className={`${cardClass} m-0 flex min-w-0 flex-col gap-3 border-0 p-5`} data-testid="message-files" aria-describedby={`${ids}-poids`}>
        <legend className={`${captionClass} float-left w-full`}>Pièces jointes</legend>
        <p id={`${ids}-poids`} className={`${helpClass} ${tooHeavy ? "font-bold text-alerte" : ""}`} aria-live="polite">
          {weight > 0 ? `${readableSize(weight)} sur ${readableSize(f.max_bytes)} au plus.` : f.files_hint}
        </p>
        <label className="flex flex-col gap-1">
          <span className="text-sm font-bold text-encre-douce">Ajouter des fichiers de l'ordinateur</span>
          <input
            ref={fileChoice}
            type="file"
            aria-invalid={faulty("fichiers") || undefined}
            aria-describedby={described("fichiers")}
            multiple
            onChange={(e) => {
              const chosen = Array.from(e.target.files ?? []);
              if (chosen.length) setFiles((l) => [...l, ...chosen]);
              e.target.value = "";
            }}
            className={`min-h-11 text-[15px] text-encre-douce file:mr-3 file:min-h-11 file:rounded-full file:border file:border-encre/20 file:bg-white file:px-4 file:font-bold ${focus}`}
            data-testid="message-files-input"
          />
        </label>
        {files.length > 0 && (
          <ul className="m-0 flex list-none flex-col p-0" data-testid="message-fichiers">
            {files.map((x, i) => (
              <li key={`${x.name}-${i}`} className="flex min-h-11 flex-wrap items-center justify-between gap-2">
                <span className="min-w-0 [overflow-wrap:anywhere]">
                  {x.name} <span className="text-sm text-texte-discret">{readableSize(x.size)}</span>
                </span>
                <button
                  type="button"
                  onClick={() => {
                    setFiles((l) => l.filter((_, j) => j !== i));
                    setAnnouncement(`${x.name} retiré.`);
                    fileChoice.current?.focus();
                  }}
                  className={`${buttonClass} px-3 text-prune underline`}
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
                  <label className={checkboxRowClass}>
                    <input type="checkbox" checked={resumed.has(x.id)} onChange={() => setResumed((s) => toggle(s, x.id))} className={checkbox} />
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
                  <label className={checkboxRowClass}>
                    <input type="checkbox" checked={documents.has(d.id)} onChange={() => setDocuments((s) => toggle(s, d.id))} className={checkbox} />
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
        <button type="submit" aria-disabled={sending || undefined} className={`${buttonClass} bg-encre text-white`} data-testid="message-send">
          {sending ? "Envoi…" : "Envoyer"}
        </button>
        <AppLink url={f.emails_url} className={`${buttonClass} text-encre-douce`}>
          Annuler
        </AppLink>
      </div>
    </form>
  );
}
