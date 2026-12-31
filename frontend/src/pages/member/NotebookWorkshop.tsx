import { useEffect, useId, useRef, useState } from "react";
import { Link, useLocation } from "react-router";
import { readableSize } from "../../api/directUpload";
import { notebookRefusal, useWorkshop, useWorkshopAction, type WorkshopCard, type WorkshopAction } from "../../api/notebooks";
import { RichText } from "../../components/RichText";
import { useAlertText } from "../../lib/announce";
import { ConfirmationOnline } from "../../ui/InlineConfirmation";
import { initialFailure } from "../../ui/Failure";
import { useFocusToArrival } from "../project/arrivalAnnouncement";
import { ClosedNotebooks, card as cardClass, field as fieldClass, fieldError as fieldErrorClass, subtleLink as subtleLinkClass, lightPill as lightPillClass, sheetPill as sheetPillClass, fullPill as fullPillClass, NotebookTitle, useFocusAfterRender } from "./notebooksShared";

// L'atelier des carnets, d'après l'écran My Semisto (my_semisto/notebook_workshop) :
// l'équipe éditoriale y fait avancer les propositions des membres. En tête ce
// qui l'attend (relecture, mise en forme), puis ce qui attend l'auteur, puis
// les dernières issues. Chaque carte n'offre que les gestes du rôle du membre.

const GROUPS = [
  { key: "review", title: "À relire" },
  { key: "design", title: "À mettre en forme" },
  { key: "author", title: "Chez l'auteur" },
] as const;

export function NotebookWorkshop() {
  const query = useWorkshop();
  const title = useRef<HTMLHeadingElement>(null);
  const { link: linkSuccess, focus: focusSuccess } = useFocusAfterRender<"succes">();
  const [success, setSuccess] = useState<{ text: string; n: number } | null>(null);
  const d = query.data;
  useFocusToArrival(d ? "atelier" : initialFailure(query) ? "erreur" : null, title);
  // Arrivé par « Ouvrir l'atelier » des Réglages (#notebook-12) : la carte se montre
  // une fois les données là (le navigateur ne la trouvait pas au chargement).
  const { hash } = useLocation();
  const ready = !!d;
  useEffect(() => {
    if (ready && hash) document.getElementById(decodeURIComponent(hash.slice(1)))?.scrollIntoView?.({ block: "start" });
  }, [ready, hash]);

  // Un geste fait : la carte change de groupe ; la phrase de la v1 prend le focus.
  const done = (message: string) => {
    setSuccess((s) => ({ text: message, n: (s?.n ?? 0) + 1 }));
    focusSuccess("succes");
  };

  return (
    <div className="mx-auto flex max-w-3xl flex-col gap-4 pb-10" data-testid="notebook-workshop">
      <NotebookTitle
        title="Atelier des carnets"
        h1={title}
        intro="Les carnets proposés par les membres, de l'idée à la publication. Les relecteurs valident le sujet, puis le document de l'auteur, ou lui demandent une nouvelle version. Le graphiste met en forme et publie. Chaque geste prévient la personne suivante par email."
      />
      {success && (
        <p
          key={success.n}
          ref={linkSuccess("succes")}
          tabIndex={-1}
          role="status"
          className="m-0 rounded-xl bg-tuile-pousse px-4 py-3 text-sm font-semibold text-ton-succes focus:outline-none"
          data-testid="workshop-done-message"
        >
          {success.text}
        </p>
      )}
      {!d ? (
        initialFailure(query) ? (
          <ClosedNotebooks query={query} what="l'atelier" />
        ) : (
          <p role="status" className="m-0 text-texte-discret">
            Chargement de l'atelier…
          </p>
        )
      ) : (
        <>
          {GROUPS.map(({ key, title: name }) => (
            <section key={key} className="mt-4" aria-labelledby={`atelier-${key}`} data-testid={`workshop-group-${key}`}>
              <h2 id={`atelier-${key}`} className="m-0 text-sm font-semibold uppercase tracking-wide text-texte-discret">
                {name} · {d.groups[key].length}
              </h2>
              {d.groups[key].length === 0 ? (
                <p className="m-0 mt-2 text-sm text-texte-discret">Rien pour l'instant.</p>
              ) : (
                <ul className="m-0 mt-2 flex list-none flex-col gap-3 p-0">
                  {d.groups[key].map((c) => (
                    <Proposal key={c.id} c={c} done={done} />
                  ))}
                </ul>
              )}
            </section>
          ))}
          {d.issues.length > 0 && (
            <section className="mt-6" aria-labelledby="atelier-issues" data-testid="workshop-done">
              <h2 id="atelier-issues" className="m-0 text-sm font-semibold uppercase tracking-wide text-texte-discret">
                Dernières issues
              </h2>
              <ul className="m-0 mt-2 flex list-none flex-col gap-1 p-0 text-sm text-encre-douce">
                {d.issues.map((i) => (
                  <li key={i.id}>
                    <span className="font-medium text-encre">{i.title}</span>
                    <span aria-hidden="true"> · </span>
                    {i.state}
                    {i.online && (
                      <>
                        <span aria-hidden="true"> · </span>
                        <Link to={`/member/notebooks/${i.id}`} className="inline-flex min-h-11 items-center text-prune hover:underline">
                          Lire<span className="sr-only"> « {i.title} »</span>
                        </Link>
                      </>
                    )}
                  </li>
                ))}
              </ul>
            </section>
          )}
        </>
      )}
    </div>
  );
}

function Proposal({ c, done }: { c: WorkshopCard; done: (message: string) => void }) {
  const id = useId();
  const action = useWorkshopAction();
  const [note, setNote] = useState("");
  const [pdf, setPdf] = useState<File | null>(null);
  const [progress, setProgress] = useState<number | null>(null);
  const [confirm, setConfirm] = useState<"decline" | "publish" | null>(null);
  const [pdfError, setPdfError] = useState<string | null>(null);
  const [alert, setAlert, alertKey] = useAlertText();
  const { refs, focus } = useFocusAfterRender<"decline" | "publish" | "pdf" | "alerte">();
  const titleId = `${id}-titre`;

  const perform = (g: WorkshopAction) => {
    if (action.isPending) return;
    setAlert(null);
    setPdfError(null);
    if (g === "publish") setProgress(0);
    action.mutate(
      { id: c.id, gesture: g, note, pdf: g === "publish" ? pdf ?? undefined : undefined, progress: g === "publish" ? setProgress : undefined },
      {
        onSuccess: (r) => done(r.message),
        onError: (e) => {
          setConfirm(null);
          setProgress(null);
          const refusal = notebookRefusal(e);
          if (refusal.code === "pdf_required" || refusal.fields.pdf) {
            setPdfError(refusal.fields.pdf ?? refusal.message);
            focus("pdf");
          } else {
            setAlert(refusal.message);
            focus("alerte");
          }
        },
      },
    );
  };

  const cancel = (what: "decline" | "publish") => {
    setConfirm(null);
    focus(what);
  };

  const reread = c.gestures.includes("approve_topic") || c.gestures.includes("approve_manuscript");
  const publish = c.gestures.includes("publish");

  return (
    <li id={`notebook-${c.id}`} className={cardClass} data-testid="workshop-item" data-stage={c.step} aria-labelledby={titleId}>
      <div className="flex flex-wrap items-baseline justify-between gap-2">
        <h3 id={titleId} className="m-0 break-words text-base font-semibold text-encre [overflow-wrap:anywhere]">
          {c.title}
        </h3>
        <span className="rounded-full bg-tuile-lavande px-2 py-0.5 text-xs font-semibold text-prune" data-testid="workshop-stage">
          {c.state}
        </span>
      </div>
      <p className="m-0 mt-1 flex flex-wrap items-center gap-x-2 text-xs text-texte-discret" data-testid="workshop-author">
        <span>{c.propose}</span>
        {c.author?.email && (
          <a href={`mailto:${c.author.email}`} className="inline-flex min-h-11 items-center text-prune hover:underline">
            {c.author.email}
          </a>
        )}
        {c.author?.phone && (
          <a href={`tel:${c.author.phone.replace(/[^\d+]/g, "")}`} className="inline-flex min-h-11 items-center text-prune hover:underline">
            {c.author.phone}
          </a>
        )}
      </p>
      {c.description_html && <RichText html={c.description_html} className="mt-2 text-sm text-encre-douce" />}
      {c.manuscrit && (
        <p className="m-0 mt-2 text-sm" data-testid="workshop-manuscript">
          <a href={c.manuscrit.download_url} className="inline-flex min-h-11 items-center gap-1.5 font-medium text-prune hover:underline">
            <span className="sr-only">Télécharger le document </span>
            {c.manuscrit.filename}
          </a>
          <span className="text-xs text-texte-discret">
            {" "}
            · {c.manuscrit.version} · {readableSize(c.manuscrit.byte_size)}
          </span>
        </p>
      )}
      {c.last_word && (
        <p className="m-0 mt-2 text-xs text-texte-discret">
          <span className="font-semibold">Dernier mot du comité :</span> « {c.last_word} »
        </p>
      )}

      {alert && (
        <p
          key={alertKey}
          ref={(el) => {
            refs.current.alerte = el;
          }}
          tabIndex={-1}
          role="alert"
          className="m-0 mt-3 rounded-xl bg-tuile-rose px-4 py-3 text-sm font-semibold text-ton-erreur focus:outline-none"
        >
          {alert}
        </p>
      )}

      {reread ? (
        <div className="mt-3 flex flex-col gap-2" data-testid="workshop-review">
          <label htmlFor={`${id}-note`} className="sr-only">
            Un mot pour l'auteur, envoyé par email
          </label>
          <textarea
            id={`${id}-note`}
            rows={2}
            className={fieldClass}
            placeholder="Un mot pour l'auteur, envoyé par email"
            value={note}
            onChange={(e) => setNote(e.target.value)}
            data-testid="workshop-note"
          />
          <div className="flex flex-wrap items-center gap-2">
            <button type="button" className={sheetPillClass} aria-disabled={action.isPending || undefined} onClick={() => perform(c.gestures.includes("approve_topic") ? "approve_topic" : "approve_manuscript")} data-testid="workshop-approve">
              {c.gestures.includes("approve_topic") ? "Valider le sujet" : "Valider le document"}
              <span className="sr-only"> « {c.title} »</span>
            </button>
            {c.gestures.includes("request_changes") && (
              <button type="button" className={lightPillClass} aria-disabled={action.isPending || undefined} onClick={() => perform("request_changes")} data-testid="workshop-request-changes">
                À retravailler<span className="sr-only"> « {c.title} »</span>
              </button>
            )}
            {c.gestures.includes("decline") && confirm !== "decline" && (
              <button
                ref={(el) => {
                  refs.current.decline = el;
                }}
                type="button"
                className={subtleLinkClass}
                onClick={() => setConfirm("decline")}
                data-testid="workshop-decline"
              >
                Décliner<span className="sr-only"> « {c.title} »</span>
              </button>
            )}
          </div>
          {confirm === "decline" && (
            <ConfirmationOnline
              text="Décliner cette proposition ? L'auteur reçoit ton mot par email."
              label="Décliner"
              danger
              sending={action.isPending}
              testId="workshop-decline-confirm"
              onConfirm={() => perform("decline")}
              onCancel={() => cancel("decline")}
            />
          )}
        </div>
      ) : publish ? (
        <div className="mt-3 flex flex-col gap-2" data-testid="workshop-publish">
          <label htmlFor={`${id}-pdf`} className="text-sm font-semibold text-encre">
            Le carnet mis en forme (PDF)
          </label>
          <input
            id={`${id}-pdf`}
            ref={(el) => {
              refs.current.pdf = el;
            }}
            type="file"
            accept="application/pdf"
            aria-invalid={pdfError ? true : undefined}
            aria-describedby={`${id}-pdf-aide${pdfError ? ` ${id}-pdf-erreur` : ""}`}
            className="block min-h-11 text-sm text-encre-douce file:mr-3 file:min-h-11 file:rounded-full file:border-0 file:bg-tuile-lavande file:px-4 file:text-sm file:font-semibold file:text-prune"
            onChange={(e) => {
              setPdf(e.target.files?.[0] ?? null);
              setPdfError(null);
            }}
            data-testid="workshop-publish-file"
          />
          <p id={`${id}-pdf-aide`} className="m-0 text-xs text-texte-discret">
            Le carnet mis en forme, en PDF : c'est lui que les membres liront.
          </p>
          {pdfError && (
            <p id={`${id}-pdf-erreur`} className={fieldErrorClass}>
              {pdfError}
            </p>
          )}
          {confirm === "publish" ? (
            <ConfirmationOnline
              text="Publier ce carnet ? Tous les membres pourront le lire, et l'auteur est prévenu."
              label="Publier le carnet"
              sending={action.isPending}
              testId="workshop-publish-confirm"
              onConfirm={() => perform("publish")}
              onCancel={() => cancel("publish")}
            />
          ) : (
            <div>
              <button
                ref={(el) => {
                  refs.current.publish = el;
                }}
                type="button"
                className={fullPillClass}
                onClick={() => setConfirm("publish")}
                data-testid="workshop-publish-submit"
              >
                Publier le carnet<span className="sr-only"> « {c.title} »</span>
              </button>
            </div>
          )}
          {pdf && progress !== null && action.isPending && (
            <p role="status" className="m-0 text-sm text-texte-discret">
              Envoi du PDF : {Math.round(progress * 100)} %
            </p>
          )}
        </div>
      ) : c.waiting ? (
        <p className="m-0 mt-3 text-sm italic text-texte-discret">{c.waiting}</p>
      ) : null}
    </li>
  );
}
