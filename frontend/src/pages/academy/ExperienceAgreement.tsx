import { useRef, useState } from "react";
import { longDay } from "../../api/academyExperience";
import { useAgreementPage, usePublishAgreement, type AgreementPage } from "../../api/academyExperienceSettings";
import { useMe } from "../../api/me";
import { DocumentEditor, type EditorHandle } from "../messaging/RichEditor";
import { textOf } from "../messaging/rich";
import { button as buttonClass, PaneFrame, card as cardClass, focus, errorMessages, Refusal, useFocusAfter } from "./ExperienceShared";

// Semisto Experience, la convention que le ou la formateur·rice accepte en
// proposant, d'après l'écran v1 `/academio/experience/convention` : la version
// en vigueur, son texte dans l'éditeur riche, la publication d'une nouvelle
// version (confirmée), et la liste des versions. Une proposition déjà déposée
// garde la version qu'elle a acceptée.

export function ExperienceAgreement() {
  const me = useMe();
  const lens = me.data ? me.data.grants.includes("academio") : null;
  const page = useAgreementPage(lens === true);
  const title = useRef<HTMLHeadingElement>(null);
  const [announcement, setAnnouncement] = useState("");
  const focus = useFocusAfter([page.data]);

  return (
    <PaneFrame
      titre="Convention Semisto Experience"
      breadcrumb="Convention"
      actif="agreement"
      quoi="de la convention"
      lentille={lens}
      query={page}
      annonce={announcement}
      titleRef={title}
    >
      {page.data && (
        <Agreement
          p={page.data}
          published={(version) => {
            setAnnouncement(`Convention v${version} publiée.`);
            focus("convention-en-vigueur");
          }}
        />
      )}
    </PaneFrame>
  );
}

function Agreement({ p, published }: { p: AgreementPage; published: (version: number) => void }) {
  const publish = usePublishAgreement();
  const editor = useRef<EditorHandle>(null);
  const body = useRef(p.en_vigueur?.corps_html ?? "");
  const question = useRef<HTMLParagraphElement>(null);
  const trigger = useRef<HTMLButtonElement>(null);
  const [confirm, setConfirm] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const request = () => {
    setError(null);
    if (!textOf(body.current)) {
      setError("La convention est vide : écris son texte avant de la publier.");
      editor.current?.focus();
      return;
    }
    setConfirm(true);
    window.requestAnimationFrame(() => question.current?.focus());
  };

  const launch = () => {
    if (publish.isPending) return;
    setError(null);
    publish.mutate(body.current, {
      onSuccess: (r) => {
        setConfirm(false);
        published(r.experience_agreement.version);
      },
      onError: (e) => setError(`Pas publiée : ${errorMessages(e, "la convention n'a pas pu être publiée. Réessaie.").join(" ")}`),
    });
  };

  return (
    <div className="grid grid-cols-1 gap-6 lg:grid-cols-[minmax(0,1fr)_16rem]">
      <section aria-labelledby="convention-texte" className={`${cardClass} flex min-w-0 flex-col gap-4 p-4 sm:p-6`}>
        <h2 id="convention-texte" className="sr-only">
          Texte de la convention
        </h2>
        <p id="convention-en-vigueur" tabIndex={-1} className={`m-0 text-sm focus:outline-none ${p.en_vigueur ? "text-texte-discret" : "font-bold text-ton-attention"}`}>
          {p.en_vigueur
            ? `Version ${p.en_vigueur.version} en vigueur depuis le ${longDay(p.en_vigueur.depuis)}`
            : "Aucune convention publiée : les formateur·rices ne peuvent pas encore proposer."}
        </p>
        <div className="flex flex-col gap-1">
          <span id="convention-editeur-label" className="text-sm font-bold text-encre">
            Convention
          </span>
          <div className="rounded-xl border border-encre/20 bg-white">
            <DocumentEditor
              ref={editor}
              id="convention-editeur"
              label="Convention"
              labelledBy="convention-editeur-label"
              describedBy="convention-aide"
              initial={body.current}
              onChange={(html) => {
                body.current = html;
              }}
            />
          </div>
          <p id="convention-aide" className="m-0 text-sm text-texte-discret">
            Titres, listes, gras et liens : mets la convention en forme comme sur papier.
          </p>
        </div>
        {confirm ? (
          <div className="flex flex-wrap items-center gap-3 rounded-2xl border border-encre/14 bg-fond-vide px-4 py-3">
            <p ref={question} tabIndex={-1} className="m-0 font-bold text-encre focus:outline-none">
              Les prochaines propositions accepteront cette nouvelle version. Publier ?
            </p>
            <button type="button" onClick={launch} aria-disabled={publish.isPending || undefined} className={`${buttonClass} bg-encre text-white`}>
              {publish.isPending ? "Publication…" : "Publier"}
            </button>
            <button
              type="button"
              onClick={() => {
                setConfirm(false);
                setError(null);
                window.requestAnimationFrame(() => trigger.current?.focus());
              }}
              className={`inline-flex min-h-11 items-center text-[15px] text-encre-douce underline ${focus}`}
            >
              Annuler
            </button>
            {error && <Refusal>{error}</Refusal>}
          </div>
        ) : (
          <div className="flex flex-wrap items-center gap-3">
            <button ref={trigger} type="button" onClick={request} className={`${buttonClass} self-start bg-encre text-white`}>
              Publier une nouvelle version
            </button>
            {error && <Refusal>{error}</Refusal>}
          </div>
        )}
      </section>
      <aside aria-labelledby="convention-versions" className="min-w-0">
        <h2 id="convention-versions" className="m-0 text-xs font-bold uppercase tracking-[0.13em] text-texte-discret">
          Versions
        </h2>
        {p.versions.length === 0 ? (
          <p className="mb-0 mt-2 text-sm text-texte-discret">Aucune version pour l'instant.</p>
        ) : (
          <ul className="m-0 mt-2 flex list-none flex-col gap-1.5 p-0 text-sm text-encre-douce">
            {p.versions.map((v) => (
              <li key={v.version} className="break-words">
                <span className="font-bold text-encre">v{v.version}</span> · {longDay(v.date)}
                {v.par && ` · ${v.par}`}
              </li>
            ))}
          </ul>
        )}
      </aside>
    </div>
  );
}
