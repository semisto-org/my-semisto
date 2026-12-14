import { Link } from "react-router";
import { useCollines } from "../../api/rapports";
import { ilYa } from "../../lib/dates";
import { Echec, echecInitial } from "../../ui/Echec";
import { Colline } from "../projet/Colline";
import { carte, CadreRapport, focus } from "./commun";

// « Collines » (la « Hilltop View » de la v1, au bas de `reports#index`) : les Hill
// Charts du hub sur une page, une mini-colline par projet dont un Hill Chart a
// été mis à jour ces 90 derniers jours. Une carte ouvre le Hill Chart du projet.

export function RapportCollines() {
  const requete = useCollines();
  const d = requete.data;
  return (
    <CadreRapport titre="Collines" intro="Voyez où en sont les Hill Charts de vos projets." pret={!!d} cle="collines">
      {echecInitial(requete) ? (
        <Echec quoi="ce rapport" requete={requete} testId="rapports-echec" />
      ) : !d ? null : d.cards.length === 0 ? (
        <p className={`m-0 ${carte} p-5 text-encre-douce`} data-testid="collines-vide">
          Aucune liste suivie sur une colline ces {d.window_days} derniers jours.
        </p>
      ) : (
        <>
          <p className="m-0 text-sm text-texte-discret">Tous les Hill Charts mis à jour ces {d.window_days} derniers jours.</p>
          <ul className="m-0 grid list-none gap-4 p-0 sm:grid-cols-2 lg:grid-cols-3">
            {d.cards.map((c) => (
              <li key={c.project.id} className="min-w-0">
                <Link
                  to={`/projets/${c.project.id}/taches/hill-chart`}
                  className={`block rounded-[22px] bg-white p-4 no-underline shadow-[0_1px_2px_rgba(26,26,26,.04),0_8px_24px_rgba(43,40,64,.06)] hover:ring-1 hover:ring-encre/20 ${focus}`}
                  data-testid="collines-carte"
                >
                  <span className="block font-bold text-encre [overflow-wrap:anywhere]">{c.project.name}</span>
                  <span className="mt-2 block">
                    <Colline compact points={c.lists.map((l) => ({ id: l.id, position: l.position, label: l.title, couleur: l.color }))} />
                  </span>
                  <span className="mt-1 flex flex-wrap gap-x-3 text-xs text-encre-douce" data-testid="collines-listes">
                    {c.lists.map((l) => (
                      <span key={l.id} className="inline-flex items-center gap-1.5 [overflow-wrap:anywhere]">
                        <span aria-hidden="true" className="h-2 w-2 shrink-0 rounded-full" style={{ backgroundColor: l.color }} />
                        {l.title}
                      </span>
                    ))}
                  </span>
                  <span className="mt-1 block text-xs text-texte-discret">Mis à jour {ilYa(c.updated_at)}</span>
                </Link>
              </li>
            ))}
          </ul>
        </>
      )}
    </CadreRapport>
  );
}
