import { useId, useRef } from "react";
import { Link, useParams } from "react-router";
import { ApiError } from "../../api/client";
import { useAssembleeMembre } from "../../api/memberAssembly";
import { Echec, echecInitial } from "../../ui/Echec";
import { Breadcrumb } from "../../ui/Navigation";
import { Introuvable } from "../Introuvable";
import { useFocusALArrivee } from "../projet/annonceDArrivee";
import { focus, refusMembre } from "./ProfilCommun";

// La fiche d'une Assemblée Générale (v2), d'après la v1 /my/assemblies/:id
// (`my_semisto/assemblies/show`) : la date et le titre, l'ordre du jour (les
// notes) et les documents (convocation, PV, comptes) à télécharger. Réservée
// aux membres effectifs de la période de l'AG ; lecture seule, comme en v1
// (l'inscription, les procurations et les votes se passent en séance).

const carte = "rounded-2xl border border-encre/10 bg-white p-5 shadow-sm";

function taille(octets: number): string {
  if (octets < 1024) return `${octets} o`;
  if (octets < 1024 * 1024) return `${Math.round(octets / 1024)} Ko`;
  return `${(octets / 1024 / 1024).toFixed(1).replace(".", ",")} Mo`;
}

export function AssembleeMembre() {
  const { id = "" } = useParams();
  const requete = useAssembleeMembre(id);
  const h1 = useRef<HTMLHeadingElement>(null);
  const titreDocs = useId();
  const titreNotes = useId();
  const a = requete.data;
  const echec = echecInitial(requete);
  useFocusALArrivee(a ? `assemblee-${id}` : echec ? `assemblee-${id}-echec` : null, h1);
  const code = requete.error instanceof ApiError ? requete.error.code : null;
  if (requete.error instanceof ApiError && requete.error.status === 404 && code !== "no_member" && !a) return <Introuvable />;

  return (
    <div className="mx-auto flex w-full min-w-0 max-w-xl flex-col gap-6 pb-10" data-testid="assemblee-membre">
      <div data-testid="assembly-back">
        <Breadcrumb
          items={[
            { libelle: "Accueil", to: "/" },
            { libelle: "Mon profil", to: "/member/profile" },
            { libelle: "Mon adhésion", to: "/member/membership" },
            { libelle: a?.date ?? "Assemblée Générale" },
          ]}
        />
      </div>
      {echec ? (
        <>
          <h1 ref={h1} tabIndex={-1} className="m-0 font-display text-3xl text-[#1B4332] outline-none">
            Assemblée Générale
          </h1>
          {refusMembre(code, "Les Assemblées Générales vivent dans l'Espace Membre, réservé aux membres de l'association.") ?? (
            <Echec quoi="cette Assemblée Générale" requete={requete} testId="assemblee-echec" />
          )}
        </>
      ) : !a ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement de l'Assemblée Générale…
        </p>
      ) : (
        <>
          <header>
            <p className="m-0 text-xs font-semibold uppercase tracking-[0.14em] text-texte-discret">Assemblée Générale{a.upcoming ? " à venir" : ""}</p>
            <h1 ref={h1} tabIndex={-1} className="m-0 mt-1 font-display text-3xl text-[#1B4332] outline-none first-letter:uppercase" data-testid="assembly-date">
              {a.date}
            </h1>
            {a.title && (
              <p className="m-0 mt-1 text-sm text-texte-discret" data-testid="assembly-title">
                {a.title}
              </p>
            )}
          </header>

          {a.notes && (
            <section className={carte} aria-labelledby={titreNotes} data-testid="assembly-notes">
              <h2 id={titreNotes} className="m-0 text-xs font-semibold uppercase tracking-[0.12em] text-texte-discret">
                Ordre du jour / notes
              </h2>
              <p className="m-0 mt-2 whitespace-pre-line text-sm leading-relaxed text-encre-douce [overflow-wrap:anywhere]">{a.notes}</p>
            </section>
          )}

          <section className={carte} aria-labelledby={titreDocs} data-testid="assembly-documents">
            <h2 id={titreDocs} className="m-0 font-display text-xl text-[#1B4332]">
              Documents
            </h2>
            {a.documents.length > 0 ? (
              <ul className="m-0 mt-3 list-none divide-y divide-encre/10 p-0">
                {a.documents.map((d) => (
                  <li key={d.id}>
                    <a
                      href={d.download_url}
                      download={d.filename}
                      className={`-mx-2 flex min-h-11 items-center gap-3 rounded-xl px-2 py-3 no-underline hover:bg-[#2D6A4F]/[0.04] ${focus}`}
                      data-testid="assembly-doc"
                    >
                      <span className="min-w-0 flex-1 text-sm font-medium text-encre-douce [overflow-wrap:anywhere]">
                        {d.filename}
                        <span className="sr-only">, {taille(d.byte_size)}, télécharger</span>
                      </span>
                      <span aria-hidden="true" className="flex-none text-xs text-texte-discret">
                        {taille(d.byte_size)} ↓
                      </span>
                    </a>
                  </li>
                ))}
              </ul>
            ) : (
              <p className="m-0 mt-2 text-sm text-texte-discret" data-testid="assembly-no-documents">
                Aucun document publié pour cette AG.
              </p>
            )}
          </section>
        </>
      )}
    </div>
  );
}
