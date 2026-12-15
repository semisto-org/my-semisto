import { useEffect, useId, useRef, useState, type ReactNode } from "react";
import { useNavigate } from "react-router";
import { useRecherche, type Conversation } from "../../api/messagerie";
import { FUSEAU } from "../../lib/dates";
import { lienFil, lienVersMessage } from "./Fil";
import { champ, Dialogue, focus } from "./Gestion";

// Chercher dans une conversation, comme `messagerie/recherche` en v1 : tous
// les mots tapés (accents et casse ignorés), « De : » parmi celles et ceux
// qui ont écrit ici, les 50 plus récents. Un résultat ouvre la conversation
// autour du message (ou son fil), le focus posé sur lui.

const ATTENTE_FRAPPE = 300;
const quand = (iso: string) =>
  new Intl.DateTimeFormat("fr-BE", { timeZone: FUSEAU, day: "numeric", month: "long", year: "numeric", hour: "2-digit", minute: "2-digit" }).format(new Date(iso));

// Surligner les mots cherchés, accents et casse ignorés, en gardant le texte
// tel qu'il est écrit (`highlight_unaccented` en v1). Chaque caractère est
// replié seul et garde son index : « œ » ou un accent ne décalent rien.
// Comme `I18n.transliterate` au serveur : « œ » et « æ » valent « oe » et « ae ».
const plier = (t: string) =>
  t
    .normalize("NFD")
    .replace(/\p{Diacritic}/gu, "")
    .toLowerCase()
    .replace(/œ/g, "oe")
    .replace(/æ/g, "ae");
export function surligner(texte: string, mots: string[]): ReactNode[] {
  const aiguilles = mots.map((m) => plier(m.trim())).filter(Boolean);
  if (aiguilles.length === 0) return [texte];
  const car = [...texte];
  let replie = "";
  const origine: number[] = [];
  car.forEach((c, i) => {
    const p = plier(c) || c.toLowerCase();
    for (const _ of p) origine.push(i);
    replie += p;
  });
  // Les plages trouvées, dans le texte d'origine, fusionnées si elles se touchent.
  const plages: [number, number][] = [];
  for (const a of aiguilles) {
    for (let at = replie.indexOf(a); at !== -1; at = replie.indexOf(a, at + a.length)) plages.push([origine[at]!, origine[at + a.length - 1]! + 1]);
  }
  plages.sort((x, y) => x[0] - y[0]);
  const fusion: [number, number][] = [];
  for (const [d, f] of plages) {
    const der = fusion[fusion.length - 1];
    if (der && d <= der[1]) der[1] = Math.max(der[1], f);
    else fusion.push([d, f]);
  }
  const sortie: ReactNode[] = [];
  let curseur = 0;
  fusion.forEach(([d, f], k) => {
    if (d > curseur) sortie.push(car.slice(curseur, d).join(""));
    sortie.push(
      <mark key={k} className="rounded bg-tuile-ble px-0.5 text-encre">
        {car.slice(d, f).join("")}
      </mark>,
    );
    curseur = f;
  });
  if (curseur < car.length) sortie.push(car.slice(curseur).join(""));
  return sortie;
}

export function RechercheConversation({ hubId, c }: { hubId: number | null; c: Conversation }) {
  const [ouvert, setOuvert] = useState(false);
  const declencheur = useRef<HTMLButtonElement>(null);
  const etiquette = c.lieu === "canal" ? "Rechercher dans ce canal" : "Rechercher dans cette conversation";
  return (
    <>
      <button
        ref={declencheur}
        type="button"
        aria-haspopup="dialog"
        aria-label={etiquette}
        title={etiquette}
        onClick={() => setOuvert(true)}
        className={`inline-flex h-11 w-11 flex-none items-center justify-center rounded-lg text-texte-discret hover:bg-survol-liste md:h-[29px] md:w-[29px] md:rounded-icone md:border md:border-encre/20 md:bg-white md:text-prune md:hover:bg-canevas md:hover:text-encre-douce ${focus}`}
      >
        <svg aria-hidden="true" width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.75" strokeLinecap="round" strokeLinejoin="round">
          <circle cx="11" cy="11" r="7" />
          <path d="m20 20-3.5-3.5" />
        </svg>
      </button>
      {ouvert && <DialogueRecherche hubId={hubId} c={c} titre={etiquette} fermer={() => setOuvert(false)} retour={declencheur} />}
    </>
  );
}

function DialogueRecherche({
  hubId,
  c,
  titre,
  fermer,
  retour,
}: {
  hubId: number | null;
  c: Conversation;
  titre: string;
  fermer: () => void;
  retour: React.RefObject<HTMLElement | null>;
}) {
  const [saisie, setSaisie] = useState("");
  const [mots, setMots] = useState("");
  const [de, setDe] = useState<number | null>(null);
  useEffect(() => {
    const t = window.setTimeout(() => setMots(saisie.trim()), saisie.trim() ? ATTENTE_FRAPPE : 0);
    return () => window.clearTimeout(t);
  }, [saisie]);
  const recherche = useRecherche(hubId, c.lieu, c.id, mots, de);
  const naviguer = useNavigate();
  const sansRetour = useRef(false);
  const idListe = useId();
  const resultats = mots ? (recherche.data?.resultats ?? []) : [];
  const enRoute = recherche.isFetching || mots !== saisie.trim();
  const n = resultats.length;
  const compte = recherche.data?.plafond ? (n > 1 ? `Les ${n} messages les plus récents` : "Le message le plus récent") : `${n} message${n > 1 ? "s" : ""}`;

  const ouvrir = (r: (typeof resultats)[number]) => {
    sansRetour.current = true;
    fermer();
    // Une réponse restée dans son fil ouvre le fil ; une racine, ou une réponse
    // envoyée aussi dans le canal, s'ouvre dans la conversation, au message (v1).
    naviguer(r.fil_racine_id && !r.dans_le_flux ? lienFil(c.lieu, c.id, r.fil_racine_id, hubId, `message=${r.id}`) : lienVersMessage(c.lieu, c.id, r.id, hubId));
  };

  return (
    <Dialogue titre={titre} fermer={fermer} retour={retour} sansRetour={sansRetour}>
      <div className="flex flex-col gap-2">
        <label className="flex flex-col gap-1 text-sm font-bold text-encre-douce">
          Mots à chercher
          <input
            type="search"
            value={saisie}
            onChange={(e) => setSaisie(e.target.value)}
            placeholder={`Rechercher dans ${c.nom}`}
            aria-controls={idListe}
            autoComplete="off"
            className={`${champ} font-normal`}
          />
        </label>
        {(recherche.data?.auteurs.length ?? 0) > 1 && (
          <label className="flex flex-col gap-1 text-sm font-bold text-encre-douce">
            <span className="sr-only">Auteur</span>
            <select value={de ?? ""} onChange={(e) => setDe(e.target.value ? Number(e.target.value) : null)} className={`${champ} font-normal`}>
              <option value="">De : tout le monde</option>
              {recherche.data!.auteurs.map((a) => (
                <option key={a.id} value={a.id}>
                  De : {a.name}
                </option>
              ))}
            </select>
          </label>
        )}
        <p role="status" className="sr-only">
          {!mots || enRoute ? "" : n === 0 ? "Aucun message ne contient ces mots." : `${compte}.`}
        </p>
        {recherche.isError && (
          <p role="alert" className="m-0 text-sm font-bold text-alerte">
            La recherche n'a pas abouti. Réessaie.
          </p>
        )}
        {!mots ? (
          <p className="m-0 text-sm text-texte-discret">Tape un ou plusieurs mots. Les accents et les majuscules ne comptent pas.</p>
        ) : n === 0 ? (
          <p className="m-0 text-sm text-texte-discret">{enRoute ? "Recherche…" : "Aucun message ne contient ces mots."}</p>
        ) : (
          <>
            <p aria-hidden="true" className="m-0 text-sm font-bold text-texte-discret">
              {compte}
            </p>
            <ul id={idListe} aria-label="Résultats" aria-busy={enRoute || undefined} className="m-0 max-h-[min(24rem,50dvh)] list-none overflow-y-auto rounded-lg border border-encre/10 p-1">
              {resultats.map((r) => (
                <li key={r.id}>
                  <button
                    type="button"
                    onClick={() => ouvrir(r)}
                    className={`flex min-h-11 w-full flex-col items-start gap-0.5 rounded-lg px-2 py-2 text-left hover:bg-survol-liste ${focus}`}
                  >
                    <span className="text-sm text-texte-discret">
                      <span className="font-bold text-encre">{r.auteur?.name ?? "Quelqu'un"}</span>, {quand(r.created_at)}
                      {r.fil_racine_id && !r.dans_le_flux ? ", dans un fil" : ""}
                    </span>
                    <span className="line-clamp-3 text-[15px] text-encre [overflow-wrap:anywhere]">{surligner(r.extrait, recherche.data?.mots ?? [])}</span>
                  </button>
                </li>
              ))}
            </ul>
          </>
        )}
      </div>
    </Dialogue>
  );
}
