import { useEffect, useRef, useState } from "react";
import { useAjouterAuReseau, useAnnuaire, type HorsAnnuaire, type Reseau as DonneesReseau } from "../../../api/academyAnnuaire";
import { ListeCherchable } from "../../../ui/ListeCherchable";
import { boutonCreer } from "../CadreAcademy";
import { bouton, Cadre, carte, CelluleContact, CellulesIndicateurs, Lien, ligneTableau, Pagination, pluriel, Tableau, useLentille, Vide } from "./Cadre";
import { BarreFiltres, Recherche, useFiltres } from "./Filtres";

// Annuaire › Réseau Academy, d'après l'écran v1 `/academio/contacts` : les
// contacts du CRM du hub étiquetés « academy » (formateur·rices, lieux,
// partenaires), avec leurs étiquettes, membre de l'ASBL, dernière visite et
// nombre de commentaires. Une recherche cherche AUSSI dans les autres contacts
// du hub : « Ajouter à Academy » range la personne dans le Réseau sans créer de
// doublon. La fiche et la création d'un contact sont en React ; l'édition aussi.
export function Reseau() {
  const lentille = useLentille();
  const { params, poser } = useFiltres();
  const requete = useAnnuaire("reseau", params, lentille === true);

  return (
    <Cadre
      sousOnglet="directory"
      lentille={lentille}
      requete={requete}
      actions={(d) => (
        <Lien url={d.actions.ajouter} className={boutonCreer}>
          <span aria-hidden="true">+</span>Nouveau contact
        </Lien>
      )}
    >
      {(d) => <Contenu d={d} poser={poser} chargement={requete.isPlaceholderData} />}
    </Cadre>
  );
}

function Contenu({ d, poser, chargement }: { d: DonneesReseau; poser: (cle: string, valeur: string) => void; chargement: boolean }) {
  const f = d.filtres;
  const filtre = Boolean(f.q || f.tag_id);
  const ajouter = useAjouterAuReseau();
  const [annonce, setAnnonce] = useState("");
  // La personne ajoutée, et la liste telle qu'elle était avant l'ajout : on
  // attend la liste relue pour y chercher la personne.
  const [ajoute, setAjoute] = useState<{ id: number; avant: DonneesReseau } | null>(null);
  const statut = useRef<HTMLParagraphElement>(null);

  // Après « Ajouter à Academy », le focus va sur la personne, désormais dans
  // la liste du Réseau (sinon sur l'annonce) : jamais perdu sur la page.
  useEffect(() => {
    if (ajoute === null || chargement || d === ajoute.avant) return;
    const lien = document.querySelector<HTMLElement>(`[data-contact-id="${ajoute.id}"] [data-testid=contact-nom]`);
    (lien ?? statut.current)?.focus();
    setAjoute(null);
  }, [ajoute, chargement, d]);

  return (
    <>
      <BarreFiltres actifs={filtre}>
        <Recherche onChercher={(q) => poser("q", q)} testId="reseau-q" />
        <ListeCherchable
          etiquette="Filtrer par étiquette"
          testId="reseau-etiquette"
          className="w-full sm:w-64"
          valeur={f.tag_id ? String(f.tag_id) : ""}
          options={[{ valeur: "", libelle: "Toutes les étiquettes" }, ...f.etiquettes.map((t) => ({ valeur: String(t.id), libelle: t.nom }))]}
          onChoisir={(v) => poser("tag_id", v)}
        />
      </BarreFiltres>

      <p role="status" className="m-0 text-sm text-texte-discret" aria-busy={chargement} data-testid="reseau-compte">
        {pluriel(d.total, "contact", "contacts", "Aucun contact")}
      </p>
      <p ref={statut} tabIndex={-1} role="status" className={`m-0 text-sm font-semibold text-ton-succes focus:outline-none ${annonce ? "" : "sr-only"}`} data-testid="reseau-annonce">
        {annonce}
      </p>

      {d.contacts.length > 0 ? (
        <>
          <Tableau
            nom="Réseau Academy"
            testId="reseau-tableau"
            entetes={[
              { libelle: "Contact" },
              { libelle: "Étiquettes" },
              { libelle: "Membre ASBL" },
              { libelle: "My Semisto" },
              { libelle: "Commentaires", droite: true },
            ]}
          >
            {d.contacts.map((c) => (
              <tr key={c.contact.id} className={ligneTableau} data-testid="reseau-contact" data-contact-id={c.contact.id}>
                <CelluleContact contact={c.contact} />
                <td className="px-3 py-2 align-top">
                  {c.etiquettes.length > 0 ? (
                    <ul className="m-0 flex list-none flex-wrap gap-1 p-0">
                      {c.etiquettes.map((e) => (
                        <li key={e} className="rounded-full bg-encre/5 px-2 py-0.5 text-xs text-encre-douce">
                          {e}
                        </li>
                      ))}
                    </ul>
                  ) : (
                    <span className="text-xs text-texte-discret">Aucune</span>
                  )}
                </td>
                <CellulesIndicateurs membre={c.membre_asbl} visite={c.derniere_visite} />
                <td className={`whitespace-nowrap px-3 py-2 text-right align-top text-xs tabular-nums ${c.commentaires > 0 ? "font-semibold text-encre" : "text-texte-discret"}`} data-testid="contact-commentaires">
                  {c.commentaires}
                </td>
              </tr>
            ))}
          </Tableau>
          <Pagination page={d.page} pages={d.pages} />
        </>
      ) : f.q && !f.tag_id ? (
        // La recherche continue juste en dessous, dans tout le CRM : une ligne suffit.
        <p className="m-0 text-sm text-encre-douce" data-testid="reseau-aucun">
          Personne dans le Réseau Academy ne correspond à « {f.q} ».
        </p>
      ) : f.tag_id ? (
        <Vide titre="Aucun contact trouvé" texte="Aucun contact ne correspond à ces filtres." />
      ) : (
        <Vide titre="L'annuaire est vide" texte="Ajoute un contact, ou pose l'étiquette « academy » sur un contact existant." />
      )}

      {d.hors_annuaire && (
        <Ailleurs
          q={f.q}
          ailleurs={d.hors_annuaire}
          enCours={ajouter.isPending ? ajouter.variables : null}
          erreur={ajouter.isError}
          onAjouter={(id) =>
            ajouter.mutate(id, {
              onSuccess: (r) => {
                setAnnonce(r.message);
                setAjoute({ id: r.contact.id, avant: d });
              },
            })
          }
        />
      )}
    </>
  );
}

function Ailleurs({
  q,
  ailleurs,
  enCours,
  erreur,
  onAjouter,
}: {
  q: string;
  ailleurs: HorsAnnuaire;
  enCours: number | null | undefined;
  erreur: boolean;
  onAjouter: (id: number) => void;
}) {
  return (
    <section aria-labelledby="hors-annuaire" className="flex flex-col gap-2" data-testid="hors-annuaire">
      <div>
        <h2 id="hors-annuaire" className="m-0 text-base font-bold text-encre">
          Dans les autres contacts du hub
        </h2>
        <p className="m-0 mt-0.5 text-sm text-encre-douce">Pas encore dans le Réseau Academy. Vérifie ici avant de créer un nouveau contact.</p>
      </div>
      {erreur && (
        <p role="alert" className="m-0 text-sm font-semibold text-encre">
          L'ajout n'a pas abouti. Réessaie.
        </p>
      )}
      {ailleurs.contacts.length > 0 ? (
        <ul className={`${carte} m-0 list-none divide-y divide-encre/7 p-0`}>
          {ailleurs.contacts.map((c) => {
            const pendant = enCours === c.id;
            return (
              <li key={c.id} className="flex flex-wrap items-center gap-3 px-3 py-2" data-testid="hors-annuaire-contact">
                <span
                  aria-hidden="true"
                  className={`flex h-9 w-9 flex-none items-center justify-center rounded-xl text-xs font-bold text-white ${c.organisation ? "bg-prune" : "bg-encre"}`}
                >
                  {c.initiales}
                </span>
                <span className="min-w-0 flex-1 basis-48">
                  <span className="block break-words font-bold text-encre">{c.nom}</span>
                  {(c.email || c.telephone) && <span className="block break-all text-xs text-texte-discret">{[c.email, c.telephone].filter(Boolean).join(" · ")}</span>}
                  {c.etiquettes.length > 0 && (
                    <span className="mt-0.5 flex flex-wrap gap-1">
                      {c.etiquettes.map((e) => (
                        <span key={e} className="rounded-full bg-encre/5 px-2 py-0.5 text-xs text-encre-douce">
                          {e}
                        </span>
                      ))}
                    </span>
                  )}
                </span>
                <button
                  type="button"
                  aria-disabled={enCours != null}
                  onClick={() => {
                    if (enCours == null) onAjouter(c.id);
                  }}
                  className={`${bouton} border border-encre/20 text-encre aria-disabled:opacity-60`}
                >
                  {pendant ? "Ajout…" : "Ajouter à Academy"}
                  <span className="sr-only"> : {c.nom}</span>
                </button>
              </li>
            );
          })}
        </ul>
      ) : (
        <p className="m-0 rounded-[22px] border border-dashed border-encre/20 bg-white px-3 py-3 text-sm text-encre-douce" data-testid="hors-annuaire-aucun">
          Personne d'autre ne correspond à « {q} » dans les contacts du hub.
        </p>
      )}
      {ailleurs.total > ailleurs.contacts.length && (
        <p className="m-0 text-xs text-texte-discret">
          {ailleurs.total - ailleurs.contacts.length === 1 ? "Et 1 autre : précise la recherche." : `Et ${ailleurs.total - ailleurs.contacts.length} autres : précise la recherche.`}
        </p>
      )}
      <div>
        <Lien url={ailleurs.creer_url} className={`${bouton} bg-encre text-white`} data-testid="creer-depuis-recherche">
          Créer « {q} »
        </Lien>
      </div>
    </section>
  );
}

