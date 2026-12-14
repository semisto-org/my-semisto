import { useEffect, useId, useRef, useState } from "react";
import { Link, useLocation } from "react-router";
import { tailleLisible } from "../../api/envoiDirect";
import { refusCarnet, useAtelier, useGesteAtelier, type CarteAtelier, type GesteAtelier } from "../../api/notebooks";
import { RichText } from "../../components/RichText";
import { useAlertText } from "../../lib/announce";
import { ConfirmationEnLigne } from "../../ui/ConfirmationEnLigne";
import { echecInitial } from "../../ui/Echec";
import { useFocusALArrivee } from "../projet/annonceDArrivee";
import { CarnetsFermes, carte, champ, erreurDeChamp, lienDiscret, piluleClaire, piluleFeuille, pilulePleine, RetourAuxCarnets, TitreDeCarnets, useFocusApresRendu } from "./carnetsCommun";

// L'atelier des carnets, d'après l'écran My Semisto (my_semisto/carnet_workshop) :
// l'équipe éditoriale y fait avancer les propositions des membres. En tête ce
// qui l'attend (relecture, mise en forme), puis ce qui attend l'auteur, puis
// les dernières issues. Chaque carte n'offre que les gestes du rôle du membre.

const GROUPES = [
  { cle: "review", titre: "À relire" },
  { cle: "design", titre: "À mettre en forme" },
  { cle: "author", titre: "Chez l'auteur" },
] as const;

export function AtelierCarnets() {
  const requete = useAtelier();
  const titre = useRef<HTMLHeadingElement>(null);
  const { lier: lierSucces, focaliser: focusSucces } = useFocusApresRendu<"succes">();
  const [succes, setSucces] = useState<{ texte: string; n: number } | null>(null);
  const d = requete.data;
  useFocusALArrivee(d ? "atelier" : echecInitial(requete) ? "erreur" : null, titre);
  // Arrivé par « Ouvrir l'atelier » des Réglages (#carnet-12) : la carte se montre
  // une fois les données là (le navigateur ne la trouvait pas au chargement).
  const { hash } = useLocation();
  const pret = !!d;
  useEffect(() => {
    if (pret && hash) document.getElementById(decodeURIComponent(hash.slice(1)))?.scrollIntoView?.({ block: "start" });
  }, [pret, hash]);

  // Un geste fait : la carte change de groupe ; la phrase de la v1 prend le focus.
  const fait = (message: string) => {
    setSucces((s) => ({ texte: message, n: (s?.n ?? 0) + 1 }));
    focusSucces("succes");
  };

  return (
    <div className="mx-auto flex max-w-3xl flex-col gap-4 pb-10" data-testid="carnet-workshop">
      <RetourAuxCarnets />
      <TitreDeCarnets
        titre="Atelier des carnets"
        h1={titre}
        intro="Les carnets proposés par les membres, de l'idée à la publication. Les relecteurs valident le sujet, puis le document de l'auteur, ou lui demandent une nouvelle version. Le graphiste met en forme et publie. Chaque geste prévient la personne suivante par email."
      />
      {succes && (
        <p
          key={succes.n}
          ref={lierSucces("succes")}
          tabIndex={-1}
          role="status"
          className="m-0 rounded-xl bg-tuile-pousse px-4 py-3 text-sm font-semibold text-ton-succes focus:outline-none"
          data-testid="workshop-done-message"
        >
          {succes.texte}
        </p>
      )}
      {!d ? (
        echecInitial(requete) ? (
          <CarnetsFermes requete={requete} quoi="l'atelier" />
        ) : (
          <p role="status" className="m-0 text-texte-discret">
            Chargement de l'atelier…
          </p>
        )
      ) : (
        <>
          {GROUPES.map(({ cle, titre: nom }) => (
            <section key={cle} className="mt-4" aria-labelledby={`atelier-${cle}`} data-testid={`workshop-group-${cle}`}>
              <h2 id={`atelier-${cle}`} className="m-0 text-sm font-semibold uppercase tracking-wide text-texte-discret">
                {nom} · {d.groupes[cle].length}
              </h2>
              {d.groupes[cle].length === 0 ? (
                <p className="m-0 mt-2 text-sm text-texte-discret">Rien pour l'instant.</p>
              ) : (
                <ul className="m-0 mt-2 flex list-none flex-col gap-3 p-0">
                  {d.groupes[cle].map((c) => (
                    <Proposition key={c.id} c={c} fait={fait} />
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
                    <span className="font-medium text-encre">{i.titre}</span>
                    <span aria-hidden="true"> · </span>
                    {i.etat}
                    {i.en_ligne && (
                      <>
                        <span aria-hidden="true"> · </span>
                        <Link to={`/member/notebooks/${i.id}`} className="inline-flex min-h-11 items-center text-prune hover:underline">
                          Lire<span className="sr-only"> « {i.titre} »</span>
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

function Proposition({ c, fait }: { c: CarteAtelier; fait: (message: string) => void }) {
  const id = useId();
  const geste = useGesteAtelier();
  const [note, setNote] = useState("");
  const [pdf, setPdf] = useState<File | null>(null);
  const [progres, setProgres] = useState<number | null>(null);
  const [confirmer, setConfirmer] = useState<"decline" | "publish" | null>(null);
  const [erreurPdf, setErreurPdf] = useState<string | null>(null);
  const [alerte, setAlerte, cleAlerte] = useAlertText();
  const { refs, focaliser } = useFocusApresRendu<"decline" | "publish" | "pdf" | "alerte">();
  const titreId = `${id}-titre`;

  const faire = (g: GesteAtelier) => {
    if (geste.isPending) return;
    setAlerte(null);
    setErreurPdf(null);
    if (g === "publish") setProgres(0);
    geste.mutate(
      { id: c.id, geste: g, note, pdf: g === "publish" ? pdf ?? undefined : undefined, progres: g === "publish" ? setProgres : undefined },
      {
        onSuccess: (r) => fait(r.message),
        onError: (e) => {
          setConfirmer(null);
          setProgres(null);
          const refus = refusCarnet(e);
          if (refus.code === "pdf_required" || refus.champs.pdf) {
            setErreurPdf(refus.champs.pdf ?? refus.message);
            focaliser("pdf");
          } else {
            setAlerte(refus.message);
            focaliser("alerte");
          }
        },
      },
    );
  };

  const annuler = (quoi: "decline" | "publish") => {
    setConfirmer(null);
    focaliser(quoi);
  };

  const relire = c.gestes.includes("approve_topic") || c.gestes.includes("approve_manuscript");
  const publier = c.gestes.includes("publish");

  return (
    <li id={`carnet-${c.id}`} className={carte} data-testid="workshop-item" data-stage={c.etape} aria-labelledby={titreId}>
      <div className="flex flex-wrap items-baseline justify-between gap-2">
        <h3 id={titreId} className="m-0 break-words text-base font-semibold text-encre [overflow-wrap:anywhere]">
          {c.titre}
        </h3>
        <span className="rounded-full bg-tuile-lavande px-2 py-0.5 text-xs font-semibold text-prune" data-testid="workshop-stage">
          {c.etat}
        </span>
      </div>
      <p className="m-0 mt-1 flex flex-wrap items-center gap-x-2 text-xs text-texte-discret" data-testid="workshop-author">
        <span>{c.propose}</span>
        {c.auteur?.email && (
          <a href={`mailto:${c.auteur.email}`} className="inline-flex min-h-11 items-center text-prune hover:underline">
            {c.auteur.email}
          </a>
        )}
        {c.auteur?.telephone && (
          <a href={`tel:${c.auteur.telephone.replace(/[^\d+]/g, "")}`} className="inline-flex min-h-11 items-center text-prune hover:underline">
            {c.auteur.telephone}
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
            · {c.manuscrit.version} · {tailleLisible(c.manuscrit.byte_size)}
          </span>
        </p>
      )}
      {c.dernier_mot && (
        <p className="m-0 mt-2 text-xs text-texte-discret">
          <span className="font-semibold">Dernier mot du comité :</span> « {c.dernier_mot} »
        </p>
      )}

      {alerte && (
        <p
          key={cleAlerte}
          ref={(el) => {
            refs.current.alerte = el;
          }}
          tabIndex={-1}
          role="alert"
          className="m-0 mt-3 rounded-xl bg-tuile-rose px-4 py-3 text-sm font-semibold text-ton-erreur focus:outline-none"
        >
          {alerte}
        </p>
      )}

      {relire ? (
        <div className="mt-3 flex flex-col gap-2" data-testid="workshop-review">
          <label htmlFor={`${id}-note`} className="sr-only">
            Un mot pour l'auteur, envoyé par email
          </label>
          <textarea
            id={`${id}-note`}
            rows={2}
            className={champ}
            placeholder="Un mot pour l'auteur, envoyé par email"
            value={note}
            onChange={(e) => setNote(e.target.value)}
            data-testid="workshop-note"
          />
          <div className="flex flex-wrap items-center gap-2">
            <button type="button" className={piluleFeuille} aria-disabled={geste.isPending || undefined} onClick={() => faire(c.gestes.includes("approve_topic") ? "approve_topic" : "approve_manuscript")} data-testid="workshop-approve">
              {c.gestes.includes("approve_topic") ? "Valider le sujet" : "Valider le document"}
              <span className="sr-only"> « {c.titre} »</span>
            </button>
            {c.gestes.includes("request_changes") && (
              <button type="button" className={piluleClaire} aria-disabled={geste.isPending || undefined} onClick={() => faire("request_changes")} data-testid="workshop-request-changes">
                À retravailler<span className="sr-only"> « {c.titre} »</span>
              </button>
            )}
            {c.gestes.includes("decline") && confirmer !== "decline" && (
              <button
                ref={(el) => {
                  refs.current.decline = el;
                }}
                type="button"
                className={lienDiscret}
                onClick={() => setConfirmer("decline")}
                data-testid="workshop-decline"
              >
                Décliner<span className="sr-only"> « {c.titre} »</span>
              </button>
            )}
          </div>
          {confirmer === "decline" && (
            <ConfirmationEnLigne
              texte="Décliner cette proposition ? L'auteur reçoit ton mot par email."
              libelle="Décliner"
              danger
              envoi={geste.isPending}
              testId="workshop-decline-confirm"
              onConfirmer={() => faire("decline")}
              onAnnuler={() => annuler("decline")}
            />
          )}
        </div>
      ) : publier ? (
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
            aria-invalid={erreurPdf ? true : undefined}
            aria-describedby={`${id}-pdf-aide${erreurPdf ? ` ${id}-pdf-erreur` : ""}`}
            className="block min-h-11 text-sm text-encre-douce file:mr-3 file:min-h-11 file:rounded-full file:border-0 file:bg-tuile-lavande file:px-4 file:text-sm file:font-semibold file:text-prune"
            onChange={(e) => {
              setPdf(e.target.files?.[0] ?? null);
              setErreurPdf(null);
            }}
            data-testid="workshop-publish-file"
          />
          <p id={`${id}-pdf-aide`} className="m-0 text-xs text-texte-discret">
            Le carnet mis en forme, en PDF : c'est lui que les membres liront.
          </p>
          {erreurPdf && (
            <p id={`${id}-pdf-erreur`} className={erreurDeChamp}>
              {erreurPdf}
            </p>
          )}
          {confirmer === "publish" ? (
            <ConfirmationEnLigne
              texte="Publier ce carnet ? Tous les membres pourront le lire, et l'auteur est prévenu."
              libelle="Publier le carnet"
              envoi={geste.isPending}
              testId="workshop-publish-confirm"
              onConfirmer={() => faire("publish")}
              onAnnuler={() => annuler("publish")}
            />
          ) : (
            <div>
              <button
                ref={(el) => {
                  refs.current.publish = el;
                }}
                type="button"
                className={pilulePleine}
                onClick={() => setConfirmer("publish")}
                data-testid="workshop-publish-submit"
              >
                Publier le carnet<span className="sr-only"> « {c.titre} »</span>
              </button>
            </div>
          )}
          {pdf && progres !== null && geste.isPending && (
            <p role="status" className="m-0 text-sm text-texte-discret">
              Envoi du PDF : {Math.round(progres * 100)} %
            </p>
          )}
        </div>
      ) : c.attente ? (
        <p className="m-0 mt-3 text-sm italic text-texte-discret">{c.attente}</p>
      ) : null}
    </li>
  );
}
