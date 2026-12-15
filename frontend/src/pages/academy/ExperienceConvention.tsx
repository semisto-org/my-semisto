import { useRef, useState } from "react";
import { jourLong } from "../../api/academyExperience";
import { usePageConvention, usePublierConvention, type PageConvention } from "../../api/academyExperienceReglages";
import { useMe } from "../../api/me";
import { EditeurDocument, type EditeurHandle } from "../messagerie/EditeurRiche";
import { texteDe } from "../messagerie/riche";
import { bouton, CadreVolet, carte, focus, messagesErreur, Refus, useFocusApres } from "./ExperienceCommun";

// Semisto Experience, la convention que le ou la formateur·rice accepte en
// proposant, d'après l'écran v1 `/academio/experience/convention` : la version
// en vigueur, son texte dans l'éditeur riche, la publication d'une nouvelle
// version (confirmée), et la liste des versions. Une proposition déjà déposée
// garde la version qu'elle a acceptée.

export function ExperienceConvention() {
  const me = useMe();
  const lentille = me.data ? me.data.grants.includes("academio") : null;
  const page = usePageConvention(lentille === true);
  const titre = useRef<HTMLHeadingElement>(null);
  const [annonce, setAnnonce] = useState("");
  const focaliser = useFocusApres([page.data]);

  return (
    <CadreVolet
      titre="Convention Semisto Experience"
      miette="Convention"
      actif="agreement"
      quoi="de la convention"
      lentille={lentille}
      requete={page}
      annonce={annonce}
      titreRef={titre}
    >
      {page.data && (
        <Convention
          p={page.data}
          publiee={(version) => {
            setAnnonce(`Convention v${version} publiée.`);
            focaliser("convention-en-vigueur");
          }}
        />
      )}
    </CadreVolet>
  );
}

function Convention({ p, publiee }: { p: PageConvention; publiee: (version: number) => void }) {
  const publier = usePublierConvention();
  const editeur = useRef<EditeurHandle>(null);
  const corps = useRef(p.en_vigueur?.corps_html ?? "");
  const question = useRef<HTMLParagraphElement>(null);
  const declencheur = useRef<HTMLButtonElement>(null);
  const [confirmer, setConfirmer] = useState(false);
  const [erreur, setErreur] = useState<string | null>(null);

  const demander = () => {
    setErreur(null);
    if (!texteDe(corps.current)) {
      setErreur("La convention est vide : écris son texte avant de la publier.");
      editeur.current?.focus();
      return;
    }
    setConfirmer(true);
    window.requestAnimationFrame(() => question.current?.focus());
  };

  const lancer = () => {
    if (publier.isPending) return;
    setErreur(null);
    publier.mutate(corps.current, {
      onSuccess: (r) => {
        setConfirmer(false);
        publiee(r.experience_agreement.version);
      },
      onError: (e) => setErreur(`Pas publiée : ${messagesErreur(e, "la convention n'a pas pu être publiée. Réessaie.").join(" ")}`),
    });
  };

  return (
    <div className="grid grid-cols-1 gap-6 lg:grid-cols-[minmax(0,1fr)_16rem]">
      <section aria-labelledby="convention-texte" className={`${carte} flex min-w-0 flex-col gap-4 p-4 sm:p-6`}>
        <h2 id="convention-texte" className="sr-only">
          Texte de la convention
        </h2>
        <p id="convention-en-vigueur" tabIndex={-1} className={`m-0 text-sm focus:outline-none ${p.en_vigueur ? "text-texte-discret" : "font-bold text-ton-attention"}`}>
          {p.en_vigueur
            ? `Version ${p.en_vigueur.version} en vigueur depuis le ${jourLong(p.en_vigueur.depuis)}`
            : "Aucune convention publiée : les formateur·rices ne peuvent pas encore proposer."}
        </p>
        <div className="flex flex-col gap-1">
          <span id="convention-editeur-label" className="text-sm font-bold text-encre">
            Convention
          </span>
          <div className="rounded-xl border border-encre/20 bg-white">
            <EditeurDocument
              ref={editeur}
              id="convention-editeur"
              label="Convention"
              labelledBy="convention-editeur-label"
              describedBy="convention-aide"
              initial={corps.current}
              onChange={(html) => {
                corps.current = html;
              }}
            />
          </div>
          <p id="convention-aide" className="m-0 text-sm text-texte-discret">
            Titres, listes, gras et liens : mets la convention en forme comme sur papier.
          </p>
        </div>
        {confirmer ? (
          <div className="flex flex-wrap items-center gap-3 rounded-2xl border border-encre/14 bg-fond-vide px-4 py-3">
            <p ref={question} tabIndex={-1} className="m-0 font-bold text-encre focus:outline-none">
              Les prochaines propositions accepteront cette nouvelle version. Publier ?
            </p>
            <button type="button" onClick={lancer} aria-disabled={publier.isPending || undefined} className={`${bouton} bg-encre text-white`}>
              {publier.isPending ? "Publication…" : "Publier"}
            </button>
            <button
              type="button"
              onClick={() => {
                setConfirmer(false);
                setErreur(null);
                window.requestAnimationFrame(() => declencheur.current?.focus());
              }}
              className={`inline-flex min-h-11 items-center text-[15px] text-encre-douce underline ${focus}`}
            >
              Annuler
            </button>
            {erreur && <Refus>{erreur}</Refus>}
          </div>
        ) : (
          <div className="flex flex-wrap items-center gap-3">
            <button ref={declencheur} type="button" onClick={demander} className={`${bouton} self-start bg-encre text-white`}>
              Publier une nouvelle version
            </button>
            {erreur && <Refus>{erreur}</Refus>}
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
                <span className="font-bold text-encre">v{v.version}</span> · {jourLong(v.date)}
                {v.par && ` · ${v.par}`}
              </li>
            ))}
          </ul>
        )}
      </aside>
    </div>
  );
}
