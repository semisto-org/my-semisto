import { useEffect, useRef, useState, type FormEvent } from "react";
import { useNavigate, useSearchParams } from "react-router";
import { useJournal, type EvenementPiece, type VueJournal } from "../../api/administratifReglages";
import { carte, Lien } from "../academy/CadreAcademy";
import { CadreAdministratif, useLentilleAdministratif } from "./CadreAdministratif";
import { avec, lien } from "./PiecesCommunes";
import { boutonPrincipal, boutonSecondaire, champ, etiquette, instant } from "./ReglagesCommuns";

// Administratif › Journal des pièces (audit comptable, priorité 1) : chaque
// geste sur une dépense, une recette, un mouvement, une note de frais, un
// exercice ou une déclaration TVA, dans l'ordre, avec qui, quand, par quel
// chemin et ce qui a changé. En lecture seule : il s'écrit tout seul et ne se
// réécrit jamais ; l'écran dit si la chaîne d'empreintes est intacte.

const BASE = "/administration/journal";

export function Journal() {
  const lentille = useLentilleAdministratif();
  const [params] = useSearchParams();
  const requete = useJournal(params, lentille === true);
  const naviguer = useNavigate();
  const resultats = useRef<HTMLHeadingElement>(null);
  // Après un filtre ou un changement de page, le focus va au titre des
  // résultats, une fois la nouvelle page arrivée.
  const [attente, setAttente] = useState<string | null>(null);
  const cle = params.toString();
  const arrive = !!requete.data && !requete.isPlaceholderData;
  useEffect(() => {
    if (attente !== null && attente === cle && arrive) {
      resultats.current?.focus();
      setAttente(null);
    }
  }, [attente, cle, arrive]);
  const aller = (changements: Record<string, string | null>) => {
    const url = avec(BASE, params, changements);
    setAttente(url.split("?")[1] ?? "");
    naviguer(url);
  };

  return (
    <CadreAdministratif<VueJournal>
      titre="Journal des pièces"
      ecran="journal"
      lentille={lentille}
      requete={requete}
      nonFiltre
      sousTitre={() => "Chaque geste sur une pièce comptable, dans l'ordre : il ne s'efface pas."}
    >
      {(v) => (
        <div className="flex min-w-0 flex-col gap-6" aria-busy={requete.isPlaceholderData || undefined}>
          <p role="status" className="sr-only">
            {requete.isPlaceholderData ? "Mise à jour du journal…" : ""}
          </p>
          <Filtres key={JSON.stringify(v.filtres)} v={v} aller={aller} />
          {v.chaine.intacte ? (
            <p className="m-0 text-sm text-encre-douce" data-testid="chaine">
              Chaîne d'empreintes intacte : aucune ligne n'a été réécrite.
            </p>
          ) : (
            <p className="m-0 rounded-xl bg-tuile-rose px-4 py-3 text-sm font-bold text-ton-erreur" data-testid="chaine">
              La chaîne d'empreintes est rompue à la ligne n° {v.chaine.premiere_rompue} : une ligne du journal a été réécrite hors de My Semisto.
            </p>
          )}
          <section aria-labelledby="journal-resultats" className="flex min-w-0 flex-col gap-3">
            <h2 id="journal-resultats" ref={resultats} tabIndex={-1} className="m-0 text-lg font-black text-encre focus:outline-none">
              {v.total === 0 ? "Aucun geste" : v.total === 1 ? "1 geste" : `${v.total} gestes`}
              {v.total > v.page.par_page && (
                <span className="ml-2 text-sm font-bold text-texte-discret">
                  {" "}
                  {v.page.offset + 1} à {Math.min(v.page.offset + v.page.par_page, v.total)}
                </span>
              )}
            </h2>
            {v.evenements.length === 0 ? (
              <p className={`${carte} m-0 p-4 text-sm text-encre-douce`} data-testid="journal-vide">
                Aucun geste ne correspond à ces filtres.
              </p>
            ) : (
              <ol className="m-0 flex list-none flex-col gap-2 p-0" data-testid="evenements">
                {v.evenements.map((ev) => (
                  <li key={ev.id}>
                    <Evenement ev={ev} />
                  </li>
                ))}
              </ol>
            )}
            {(v.page.precedent !== null || v.page.suivant !== null) && (
              <nav aria-label="Pages du journal" className="flex flex-wrap gap-2">
                {v.page.precedent !== null && (
                  <button type="button" onClick={() => aller({ offset: v.page.precedent ? String(v.page.precedent) : null })} className={boutonSecondaire}>
                    Plus récents
                  </button>
                )}
                {v.page.suivant !== null && (
                  <button type="button" onClick={() => aller({ offset: String(v.page.suivant) })} className={boutonSecondaire}>
                    Plus anciens
                  </button>
                )}
              </nav>
            )}
          </section>
        </div>
      )}
    </CadreAdministratif>
  );
}

function Filtres({ v, aller }: { v: VueJournal; aller: (c: Record<string, string | null>) => void }) {
  const [f, setF] = useState({ type: v.filtres.type ?? "", geste: v.filtres.geste ?? "", du: v.filtres.du ?? "", au: v.filtres.au ?? "" });
  const actifs = Object.values(v.filtres).some(Boolean);
  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    aller({ ...f, offset: null });
  };
  return (
    <form onSubmit={envoyer} className={`${carte} flex flex-col gap-3 p-4`} role="search" aria-label="Filtrer le journal">
      <div className="grid gap-3 sm:grid-cols-2 lg:grid-cols-4">
        <label className={etiquette}>
          Pièce
          <select value={f.type} onChange={(e) => setF({ ...f, type: e.target.value })} className={`${champ} border-filet-champ`}>
            <option value="">Toutes les pièces</option>
            {v.options.types.map((o) => (
              <option key={o.cle} value={o.cle}>
                {o.libelle}
              </option>
            ))}
          </select>
        </label>
        <label className={etiquette}>
          Geste
          <select value={f.geste} onChange={(e) => setF({ ...f, geste: e.target.value })} className={`${champ} border-filet-champ`}>
            <option value="">Tous les gestes</option>
            {v.options.gestes.map((o) => (
              <option key={o.cle} value={o.cle}>
                {o.libelle}
              </option>
            ))}
          </select>
        </label>
        <label className={etiquette}>
          Du
          <input type="date" value={f.du} onChange={(e) => setF({ ...f, du: e.target.value })} className={`${champ} border-filet-champ`} />
        </label>
        <label className={etiquette}>
          Au
          <input type="date" value={f.au} onChange={(e) => setF({ ...f, au: e.target.value })} className={`${champ} border-filet-champ`} />
        </label>
      </div>
      <div className="flex flex-wrap gap-2">
        <button type="submit" className={boutonPrincipal}>
          Filtrer
        </button>
        {actifs && (
          <button
            type="button"
            onClick={() => {
              setF({ type: "", geste: "", du: "", au: "" });
              aller({ type: null, intent: null, since: null, until: null, offset: null });
            }}
            className={boutonSecondaire}
          >
            Réinitialiser
          </button>
        )}
      </div>
    </form>
  );
}

function Evenement({ ev }: { ev: EvenementPiece }) {
  const piece = [ev.piece.type_libelle, ev.piece.reference ?? `n° ${ev.piece.id}`].join(" ");
  return (
    <article className={`${carte} flex flex-col gap-1 p-3 text-sm`} data-testid="evenement" data-action={ev.action}>
      <div className="flex flex-wrap items-baseline justify-between gap-x-3 gap-y-1">
        <h3 className="m-0 flex flex-wrap items-baseline gap-x-2 text-[15px] font-black text-encre">
          <span>{ev.libelle}</span>
          <span className="font-normal text-encre-douce">
            {ev.piece.url ? (
              <Lien url={ev.piece.url} className={`${lien} inline-flex min-h-11 items-center`}>
                {piece}
              </Lien>
            ) : (
              piece
            )}
          </span>
        </h3>
        <span className="text-xs tabular-nums text-texte-discret">n° {ev.sequence}</span>
      </div>
      <p className="m-0 text-xs text-texte-discret">{[instant(ev.quand), ev.qui, ev.source, ev.structure].filter(Boolean).join(" · ")}</p>
      {ev.changements.length > 0 && (
        <ul className="m-0 mt-1 flex list-none flex-col gap-0.5 p-0 text-xs text-encre-douce">
          {ev.changements.map((c, i) => (
            <li key={i}>
              <span className="text-texte-discret">{c.champ} :</span> <del className="decoration-encre/40">{c.avant}</del> <span aria-hidden="true">→ </span>
              <span className="sr-only">devient </span>
              <ins className="font-bold text-encre no-underline">{c.apres}</ins>
            </li>
          ))}
        </ul>
      )}
      {ev.motif && (
        <p className="m-0 mt-1 text-xs text-encre-douce">
          <span className="text-texte-discret">Motif :</span> {ev.motif}
        </p>
      )}
      {ev.documents.map((d, i) =>
        d.url ? (
          <a key={i} href={d.url} target="_blank" rel="noopener" className={`${lien} inline-flex min-h-11 items-center text-xs`}>
            {d.nom}
          </a>
        ) : (
          <span key={i} className="text-xs text-encre-douce">
            {d.nom}
          </span>
        ),
      )}
    </article>
  );
}
