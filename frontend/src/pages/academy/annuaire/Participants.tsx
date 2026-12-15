import { useAnnuaire, type Participants as DonneesParticipants } from "../../../api/academyAnnuaire";
import { plageCourte } from "../../../lib/dates";
import { ListeCherchable } from "../../../ui/ListeCherchable";
import { Cadre, CelluleContact, Lien, CellulesIndicateurs, euros, focus, ligneTableau, Pagination, pluriel, Tableau, useLentille, Vide } from "./Cadre";
import { BarreFiltres, Recherche, useFiltres } from "./Filtres";

// Annuaire › Participant·es, d'après l'écran v1 `/academio/participants` :
// toutes les personnes inscrites à une activité de l'Academy, une ligne par
// personne, avec les activités suivies, les retours donnés et le solde dû.
// Filtres : recherche, type d'activité, session (listes qu'on cherche en tapant).
export function Participants() {
  const lentille = useLentille();
  const { params, poser } = useFiltres();
  const requete = useAnnuaire("participants", params, lentille === true);

  return (
    <Cadre sousOnglet="participants" lentille={lentille} requete={requete}>
      {(d) => <Contenu d={d} poser={poser} chargement={requete.isPlaceholderData} />}
    </Cadre>
  );
}

function Contenu({ d, poser, chargement }: { d: DonneesParticipants; poser: (cle: string, valeur: string) => void; chargement: boolean }) {
  const f = d.filtres;
  const filtre = Boolean(f.q || f.type_id || f.session_id);
  return (
    <>
      <BarreFiltres actifs={filtre}>
        <Recherche onChercher={(q) => poser("q", q)} testId="participants-q" />
        <ListeCherchable
          etiquette="Filtrer par type d'activité"
          testId="participants-type"
          className="w-full sm:w-64 sm:shrink-0"
          valeur={f.type_id ? String(f.type_id) : ""}
          options={[{ valeur: "", libelle: "Tous les types d'activité" }, ...f.types.map((t) => ({ valeur: String(t.id), libelle: t.nom }))]}
          onChoisir={(v) => poser("type_id", v)}
        />
        <ListeCherchable
          etiquette="Filtrer par session"
          testId="participants-session"
          className="w-full sm:w-auto sm:min-w-56 sm:max-w-80 sm:flex-1"
          valeur={f.session_id ? String(f.session_id) : ""}
          options={[
            { valeur: "", libelle: "Toutes les sessions" },
            ...f.sessions.map((s) => ({ valeur: String(s.id), libelle: [s.nom, plageCourte(s.du, null)].filter(Boolean).join(" · ") })),
          ]}
          onChoisir={(v) => poser("session_id", v)}
        />
      </BarreFiltres>

      <p role="status" className="m-0 text-sm text-texte-discret" aria-busy={chargement} data-testid="participants-compte">
        {pluriel(d.total, "personne", "personnes", "Aucune personne")}
      </p>

      {d.personnes.length > 0 ? (
        <>
          <Tableau
            nom="Participant·es"
            testId="participants-tableau"
            entetes={[
              { libelle: "Contact" },
              { libelle: "Activités suivies" },
              { libelle: "Retours", droite: true },
              { libelle: "Solde dû", droite: true },
              { libelle: "Membre ASBL" },
              { libelle: "My Semisto" },
            ]}
          >
            {d.personnes.map((p) => (
              <tr key={p.contact.id} className={ligneTableau} data-testid="participant">
                <CelluleContact contact={p.contact} />
                <td className="px-3 py-2 align-top" data-testid="participant-activites">
                  <ul className="m-0 flex list-none flex-wrap items-center gap-1 p-0">
                    {p.activites.map((a) => (
                      <li key={a.id}>
                        <Lien url={a.url} className={`inline-flex min-h-11 max-w-[14rem] items-center rounded-full px-2 text-xs text-encre-douce underline-offset-2 hover:underline ${focus}`}>
                          <span className="rounded-full bg-encre/5 px-2 py-0.5">{a.nom}</span>
                        </Lien>
                      </li>
                    ))}
                    {p.activites_en_plus > 0 && (
                      <li className="text-xs text-texte-discret">
                        +{p.activites_en_plus}
                        <span className="sr-only"> autres</span>
                      </li>
                    )}
                  </ul>
                </td>
                <td className="px-3 py-2 text-right align-top tabular-nums text-encre-douce" data-testid="participant-retours">
                  {p.retours}
                </td>
                <td className="whitespace-nowrap px-3 py-2 text-right align-top tabular-nums" data-testid="participant-solde">
                  {p.solde_du_cents > 0 ? <span className="font-semibold text-ton-attention">{euros(p.solde_du_cents)}</span> : <span className="text-texte-discret">Rien</span>}
                </td>
                <CellulesIndicateurs membre={p.membre_asbl} visite={p.derniere_visite} />
              </tr>
            ))}
          </Tableau>
          <Pagination page={d.page} pages={d.pages} />
        </>
      ) : filtre ? (
        <Vide titre="Aucun contact trouvé" texte="Aucun contact ne correspond à ces filtres." />
      ) : (
        <Vide titre="Personne n'est encore inscrit·e" texte="Les inscriptions aux activités apparaîtront ici." />
      )}
    </>
  );
}
