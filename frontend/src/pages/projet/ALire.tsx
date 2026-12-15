import { Link } from "react-router";
import { useALire, type ConversationALire, type SalonALire } from "../../api/readingQueue";
import { ilYa } from "../../lib/dates";
import { Avatar } from "../../ui/Avatar";

// « À lire » : ce qui m'attend sur l'accueil des projets (v1 `projects/_a_lire`, juste sous le QG).
// Une file, pas un catalogue : une liste à filets dans une seule carte, huit lignes au plus par
// famille (conversations, puis salons), puis « et N autres ». Pas d'état vide : sans rien à lire,
// la section n'existe pas. Un clic mène dans la Messagerie, sur la conversation ou le salon, dans le
// hub de la file ; c'est cette ouverture qui marque lu (le serveur le sait), la ligne part à la relecture.
// La file est celle de CHAQUE hub allumé (l'écran mêle tous mes hubs) ; `nomDuHub` ne répond que si j'en ai plusieurs.

const focus = "focus-visible:outline-2 focus-visible:-outline-offset-2 focus-visible:outline-prune";
const ligne = `flex min-h-11 items-start gap-3 px-4 py-3 no-underline hover:bg-survol-liste ${focus}`;

export function ALire({ hubs, nomDuHub }: { hubs: { id: number; name: string }[]; nomDuHub: (id: number) => string | null }) {
  return (
    <>
      {hubs.map((h) => (
        <ALireDuHub key={h.id} hubId={h.id} hub={nomDuHub(h.id)} />
      ))}
    </>
  );
}

function ALireDuHub({ hubId, hub }: { hubId: number; hub: string | null }) {
  const requete = useALire(hubId);
  const file = requete.data;
  if (!file || file.total === 0) return null;
  const titre = `t-a-lire-${hubId}`;
  return (
    <section aria-labelledby={titre} data-testid="home-a-lire" data-hub={hubId} className="flex flex-col gap-3">
      <h2 id={titre} className="m-0 flex items-center gap-2 text-xl font-black text-encre">
        À lire
        <span className="text-sm font-normal text-texte-discret">
          ({file.total}){hub ? ` · ${hub}` : ""}
        </span>
      </h2>
      <ul className="m-0 flex list-none flex-col divide-y divide-encre/10 overflow-hidden rounded-xl border border-encre/10 bg-white p-0">
        {file.conversations.map((c) => (
          <li key={`c-${c.id}`}>
            <Conversation c={c} hubId={hubId} />
          </li>
        ))}
        {file.conversations_autres > 0 && (
          <li>
            <Link to={`/messagerie?hub=${hubId}`} data-testid="a-lire-pings-autres" className={`flex min-h-11 items-center px-4 py-2.5 text-sm font-bold text-prune hover:bg-survol-liste hover:text-encre ${focus}`}>
              {file.conversations_autres === 1 ? "et 1 autre conversation" : `et ${file.conversations_autres} autres conversations`}
            </Link>
          </li>
        )}
        {file.salons.map((s) => (
          <li key={`s-${s.id}`}>
            <Salon s={s} hubId={hubId} />
          </li>
        ))}
        {file.salons_autres > 0 && (
          <li data-testid="a-lire-salons-autres" className="px-4 py-2.5 text-sm text-texte-discret">
            {file.salons_autres === 1 ? "et 1 autre salon" : `et ${file.salons_autres} autres salons`}
          </li>
        )}
      </ul>
    </section>
  );
}

function Boule({ n, quoi }: { n: number; quoi: string }) {
  return (
    <span
      aria-hidden="true"
      data-testid={`a-lire-${quoi}-ball`}
      className="absolute -right-1.5 -top-1.5 inline-flex min-w-5 items-center justify-center rounded-full bg-point-miel px-1 text-xs font-bold leading-5 text-encre"
    >
      {n > 99 ? "99+" : n}
    </span>
  );
}

function Resume({ auteur, extrait }: { auteur: string | null; extrait: string | null }) {
  return (
    <p className="m-0 mt-0.5 truncate text-sm text-texte-discret">
      {auteur && <span className="font-medium text-encre-douce">{auteur}</span>}
      {auteur && " · "}
      {extrait || "a partagé un fichier"}
    </p>
  );
}

function Conversation({ c, hubId }: { c: ConversationALire; hubId: number }) {
  const gens = c.participants.length > 0 ? c.participants : [{ id: 0, name: c.nom }];
  return (
    <Link to={`/messagerie/direct/${c.id}?hub=${hubId}`} data-testid="a-lire-ping" className={ligne}>
      <span className="relative flex-none">
        {c.couverture ? (
          <img src={c.couverture} alt="" className="size-9 rounded-full object-cover" />
        ) : (
          <Avatar name={gens[0]!.name} size={36} />
        )}
        <Boule n={c.non_lus} quoi="ping" />
      </span>
      <span className="min-w-0 flex-1">
        <span className="flex items-baseline gap-2">
          <span className="min-w-0 truncate text-sm font-bold text-encre">{c.nom}</span>
          <span className="ml-auto flex-none text-xs text-texte-discret">{ilYa(c.at)}</span>
        </span>
        <Resume auteur={c.auteur} extrait={c.extrait} />
        <span className="sr-only"> ({c.non_lus === 1 ? "1 nouveau message" : `${c.non_lus} nouveaux messages`})</span>
      </span>
    </Link>
  );
}

function Salon({ s, hubId }: { s: SalonALire; hubId: number }) {
  return (
    <Link to={`/messagerie/canal/${s.id}?hub=${hubId}`} title={s.projet.name} data-testid="a-lire-campfire" className={ligne}>
      <span className="relative flex-none">
        <Avatar name={s.projet.name} src={null} size={36} />
        <Boule n={s.non_lus} quoi="campfire" />
      </span>
      <span className="min-w-0 flex-1">
        <span className="flex items-baseline gap-2">
          <span className="min-w-0 truncate text-sm font-bold text-encre">{s.projet.name}</span>
          <span className="flex-none text-xs text-texte-discret">Chat</span>
          <span className="flex-none text-xs font-semibold text-encre-douce" data-testid="a-lire-campfire-count">
            {s.non_lus === 1 ? "1 nouveau" : `${s.non_lus} nouveaux`}
          </span>
          <span className="ml-auto flex-none text-xs text-texte-discret">{ilYa(s.at)}</span>
        </span>
        <Resume auteur={s.auteur} extrait={s.extrait} />
      </span>
    </Link>
  );
}
