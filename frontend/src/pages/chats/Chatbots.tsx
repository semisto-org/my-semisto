import { useId, useRef, useState, type FormEvent } from "react";
import { Link, useParams } from "react-router";
import { useAjouterChatbot, useChatbots, useModifierChatbot, useRegenererChatbot, useSupprimerChatbot, type Chatbot } from "../../api/chatbots";
import { ApiError } from "../../api/client";
import { useAlertText, useAnnouncer } from "../../lib/announce";
import { ConfirmationEnLigne } from "../../ui/ConfirmationEnLigne";
import { bouton, carte, focus } from "../academy/CadreAcademy";
import { useFocusALArrivee } from "../projet/annonceDArrivee";
import { Echec, echecInitial } from "../../ui/Echec";
import { lienAriane, versApp } from "../outils/Sondages";

// Les chatbots d'un chat, d'après l'écran v1 `campfires/:id/chatbots` (#49) :
// un chatbot poste dans le chat par une URL de webhook secrète. On en ajoute
// un (nom, service), on copie son URL, on le renomme, on le met en pause, on
// régénère son jeton (l'ancienne URL cesse de fonctionner) ou on le supprime.

const champ = `mt-1 block min-h-11 w-full rounded-lg border border-filet-champ bg-white px-3 py-2 text-sm text-encre ${focus}`;
const secondaire = `${bouton} border border-encre/20 bg-white text-sm text-encre`;

function phraseDe(err: unknown, repli: string) {
  if (err instanceof ApiError) {
    const e = err.details.error as { message?: unknown; messages?: unknown } | undefined;
    if (Array.isArray(e?.messages) && e.messages.length) return (e.messages as string[]).join(" ");
    if (typeof e?.message === "string") return e.message;
    if (err.status === 403) return "Ce chat est en lecture seule : ses chatbots ne se modifient plus.";
    if (err.status === 404) return "Ce chatbot n'existe plus. Recharge la page.";
  }
  return repli;
}

// Les champs qu'un 422 du serveur nomme (`fields`), parmi ceux de l'écran.
function champsDe(err: unknown, connus: string[]) {
  if (!(err instanceof ApiError) || err.status !== 422) return [];
  const f = (err.details.error as { fields?: unknown } | undefined)?.fields;
  return Array.isArray(f) ? connus.filter((c) => f.includes(c)) : [];
}

export function Chatbots() {
  const { id } = useParams();
  const requete = useChatbots(id);
  const titre = useRef<HTMLHeadingElement>(null);
  const d = requete.data;
  const echec = echecInitial(requete);
  const [annonce, annoncer] = useAnnouncer();
  useFocusALArrivee(d ? `chatbots-${id}` : echec ? "erreur" : null, titre);

  // 404 : le salon n'existe plus pour moi (autre hub, corbeille, outil Chat coupé).
  // Réessayer n'y changerait rien : la page le dit, sans bouton.
  const inaccessible = requete.error instanceof ApiError && requete.error.status === 404 && !d;

  const chat = d?.campfire;
  return (
    <div className="flex min-w-0 max-w-[960px] flex-col gap-6" data-testid="chatbots">
      {chat && (
        <nav aria-label="Fil d'Ariane" className="text-sm text-texte-discret">
          <ol className="m-0 flex list-none flex-wrap items-center gap-x-2 p-0">
            <li>
              <Link to={versApp(chat.project.href)} className={lienAriane}>
                {chat.project.name}
              </Link>
            </li>
            <li aria-hidden="true">›</li>
            <li>
              <a href={chat.href} className={lienAriane}>
                {chat.title}
              </a>
            </li>
            <li aria-hidden="true">›</li>
            <li>
              <span aria-current="page">Chatbots</span>
            </li>
          </ol>
        </nav>
      )}
      <header className="flex flex-col gap-1">
        <h1 ref={titre} tabIndex={-1} className="m-0 text-[clamp(2rem,6vw,2.9rem)] font-black leading-tight text-encre focus:outline-none">
          Chatbots
        </h1>
        <p className="m-0 max-w-2xl text-encre-douce">
          Un chatbot poste des messages dans ce chat via une URL de webhook. Colle cette URL dans le service émetteur (GitHub, Sentry, un script…).
        </p>
      </header>

      {inaccessible ? (
        <p role="alert" className="m-0 text-encre" data-testid="chatbots-inaccessible">
          Ce chat n'est pas accessible.
        </p>
      ) : echec ? (
        <Echec quoi="les chatbots" requete={requete} testId="chatbots-echec" />
      ) : requete.isPending ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement…
        </p>
      ) : d ? (
        <>
          <Ajouter annoncer={annoncer} />
          {d.chatbots.length > 0 ? (
            <ul className="m-0 flex list-none flex-col gap-3 p-0" aria-label="Chatbots de ce chat">
              {d.chatbots.map((bot) => (
                <Ligne key={bot.id} bot={bot} annoncer={annoncer} titre={titre} />
              ))}
            </ul>
          ) : (
            <p className="m-0 text-sm text-texte-discret">Aucun chatbot pour l'instant.</p>
          )}
        </>
      ) : null}
      <p role="status" className="sr-only" data-testid="chatbots-annonce">
        {annonce}
      </p>
    </div>
  );
}

function Ajouter({ annoncer }: { annoncer: (t: string) => void }) {
  const { id } = useParams();
  const uid = useId();
  const nom = useRef<HTMLInputElement>(null);
  const service = useRef<HTMLInputElement>(null);
  const ajouterBouton = useRef<HTMLButtonElement>(null);
  const [v, setV] = useState({ name: "", service: "" });
  const [invalides, setInvalides] = useState<string[]>([]);
  const [erreur, setErreur, erreurN] = useAlertText();
  const ajouter = useAjouterChatbot(id);

  const envoyer = async (ev: FormEvent) => {
    ev.preventDefault();
    if (ajouter.isPending) return;
    const manque = [!v.name.trim() && "name", !v.service.trim() && "service"].filter(Boolean) as string[];
    if (manque.length) {
      setInvalides(manque);
      setErreur(
        [manque.includes("name") && "Donne un nom au chatbot.", manque.includes("service") && "Indique le service émetteur."].filter(Boolean).join(" "),
      );
      (manque.includes("name") ? nom : service).current?.focus();
      return;
    }
    setInvalides([]);
    setErreur(null);
    try {
      await ajouter.mutateAsync({ name: v.name.trim(), service: v.service.trim() });
      setV({ name: "", service: "" });
      annoncer("Chatbot créé.");
      nom.current?.focus();
    } catch (err) {
      setErreur(phraseDe(err, "Le chatbot n'est pas créé : réessaie dans un instant."));
      const fautifs = champsDe(err, ["name", "service"]);
      setInvalides(fautifs);
      if (fautifs.length) (fautifs.includes("name") ? nom : service).current?.focus();
      else ajouterBouton.current?.focus();
    }
  };

  const decrit = (n: string) => (invalides.includes(n) && erreur ? `${uid}-erreur` : undefined);
  return (
    <section className={`${carte} p-5`} aria-labelledby={`${uid}-titre`} data-testid="chatbot-ajouter">
      <h2 id={`${uid}-titre`} className="m-0 text-lg font-black text-encre">
        Ajouter un chatbot
      </h2>
      <form onSubmit={envoyer} noValidate className="mt-3 flex flex-col gap-4">
        <div className="grid gap-4 sm:grid-cols-2">
          <div>
            <label htmlFor={`${uid}-nom`} className="text-sm font-medium text-encre-douce">
              Nom
            </label>
            <input
              ref={nom}
              id={`${uid}-nom`}
              value={v.name}
              onChange={(e) => setV({ ...v, name: e.target.value })}
              placeholder="ex. GitHub"
              required
              aria-invalid={invalides.includes("name") || undefined}
              aria-describedby={decrit("name")}
              className={champ}
            />
          </div>
          <div>
            <label htmlFor={`${uid}-service`} className="text-sm font-medium text-encre-douce">
              Service
            </label>
            <input
              ref={service}
              id={`${uid}-service`}
              value={v.service}
              onChange={(e) => setV({ ...v, service: e.target.value })}
              placeholder="ex. github, sentry, script…"
              required
              aria-invalid={invalides.includes("service") || undefined}
              aria-describedby={[`${uid}-aide`, decrit("service")].filter(Boolean).join(" ")}
              className={champ}
            />
            <p id={`${uid}-aide`} className="m-0 mt-1 text-xs text-texte-discret">
              Le système émetteur, à titre indicatif.
            </p>
          </div>
        </div>
        {erreur && (
          <p key={erreurN} id={`${uid}-erreur`} role="alert" className="m-0 text-sm font-semibold text-alerte">
            {erreur}
          </p>
        )}
        <div>
          <button ref={ajouterBouton} type="submit" aria-disabled={ajouter.isPending || undefined} className={`${bouton} bg-encre text-white`}>
            Ajouter un chatbot
          </button>
        </div>
      </form>
    </section>
  );
}

function Ligne({ bot, annoncer, titre }: { bot: Chatbot; annoncer: (t: string) => void; titre: React.RefObject<HTMLHeadingElement | null> }) {
  const { id } = useParams();
  const uid = useId();
  const [nom, setNom] = useState(bot.name);
  const [ouvert, setOuvert] = useState<"regenerer" | "supprimer" | null>(null);
  const [erreur, setErreur, erreurN] = useAlertText();
  // Une copie répétée se redit : la région reste montée et l'annonceur la vide puis la remplit.
  const [copie, annoncerCopie] = useAnnouncer();
  const [nomInvalide, setNomInvalide] = useState(false);
  const boutons = { regenerer: useRef<HTMLButtonElement>(null), supprimer: useRef<HTMLButtonElement>(null), activer: useRef<HTMLButtonElement>(null) };
  const champNom = useRef<HTMLInputElement>(null);
  const modifier = useModifierChatbot(id);
  const regenerer = useRegenererChatbot(id);
  const supprimer = useSupprimerChatbot(id);

  const geste = async (faire: () => Promise<unknown>, reussi: string, retour: React.RefObject<HTMLElement | null>) => {
    setErreur(null);
    try {
      await faire();
      annoncer(reussi);
      return true;
    } catch (err) {
      setErreur(phraseDe(err, "Ça n'a pas abouti : réessaie dans un instant."));
      retour.current?.focus();
      return false;
    }
  };

  const renommer = async (ev: FormEvent) => {
    ev.preventDefault();
    if (modifier.isPending || nom.trim() === bot.name) return;
    if (!nom.trim()) {
      setNomInvalide(true);
      setErreur("Donne un nom au chatbot.");
      champNom.current?.focus();
      return;
    }
    setNomInvalide(false);
    setErreur(null);
    try {
      await modifier.mutateAsync({ bot: bot.id, name: nom.trim() });
      annoncer("Chatbot renommé.");
    } catch (err) {
      setNomInvalide(champsDe(err, ["name"]).length > 0);
      setErreur(phraseDe(err, "Ça n'a pas abouti : réessaie dans un instant."));
    }
    // « Renommer » disparaît avec le succès : le focus reste au champ du nom.
    champNom.current?.focus();
  };

  const copier = async () => {
    try {
      await navigator.clipboard.writeText(bot.webhook_url ?? "");
      annoncerCopie("URL copiée.");
    } catch {
      annoncerCopie("La copie n'a pas abouti : sélectionne l'URL pour la copier.");
    }
  };

  return (
    <li className={`${carte} flex flex-col gap-3 p-4`} data-testid="chatbot-ligne" aria-labelledby={`${uid}-nom-lu`}>
      <span id={`${uid}-nom-lu`} className="sr-only">
        {bot.name}
      </span>
      <div className="flex flex-wrap items-end justify-between gap-3">
        <form onSubmit={renommer} className="flex min-w-0 flex-1 flex-wrap items-end gap-2">
          <div className="min-w-0 flex-1">
            <label htmlFor={`${uid}-nom`} className="text-xs font-semibold text-texte-discret">
              Nom
            </label>
            <input
              ref={champNom}
              id={`${uid}-nom`}
              value={nom}
              onChange={(e) => setNom(e.target.value)}
              aria-invalid={nomInvalide || undefined}
              aria-describedby={nomInvalide && erreur ? `${uid}-erreur` : undefined}
              className={`${champ} max-w-xs font-semibold`}
            />
          </div>
          {nom.trim() !== bot.name && (
            <button type="submit" aria-disabled={modifier.isPending || undefined} className={secondaire}>
              Renommer
            </button>
          )}
        </form>
        <div className="flex flex-none items-center gap-2">
          <span
            className={`rounded-full px-2 py-0.5 text-xs font-semibold ${bot.active ? "bg-tuile-pousse text-ton-succes" : "bg-encre/7 text-encre-douce"}`}
            data-testid="chatbot-etat"
          >
            {bot.active ? "Actif" : "Inactif"}
          </span>
          <span className="text-xs text-texte-discret">{bot.service}</span>
        </div>
      </div>

      {bot.webhook_url && (
        <div>
          <label htmlFor={`${uid}-url`} className="text-xs font-semibold uppercase tracking-[0.12em] text-texte-discret">
            URL du webhook
          </label>
          <div className="mt-1 flex flex-wrap items-center gap-2">
            <input
              id={`${uid}-url`}
              readOnly
              value={bot.webhook_url}
              onFocus={(e) => e.currentTarget.select()}
              className={`${champ.replace("bg-white px-3 py-2 text-sm text-encre", "bg-fond-vide px-3 py-2 text-sm text-encre-douce")} mt-0 min-w-0 flex-1`}
              data-testid="chatbot-webhook"
            />
            <button type="button" onClick={() => void copier()} className={secondaire} aria-label={`Copier l'URL du webhook de ${bot.name}`}>
              Copier
            </button>
          </div>
          <p role="status" className="m-0 mt-1 text-xs text-encre-douce empty:hidden" data-testid="chatbot-copie">
            {copie}
          </p>
        </div>
      )}

      {erreur && (
        <p key={erreurN} id={`${uid}-erreur`} role="alert" className="m-0 text-sm font-semibold text-alerte">
          {erreur}
        </p>
      )}

      <div className="flex flex-wrap items-center gap-2 border-t border-encre/7 pt-3">
        <button
          ref={boutons.activer}
          type="button"
          aria-disabled={modifier.isPending || undefined}
          onClick={() => {
            if (modifier.isPending) return;
            void geste(() => modifier.mutateAsync({ bot: bot.id, active: !bot.active }), "Chatbot mis à jour.", boutons.activer);
          }}
          className={secondaire}
        >
          {bot.active ? "Désactiver" : "Activer"}
        </button>
        <button
          ref={boutons.regenerer}
          type="button"
          aria-expanded={ouvert === "regenerer"}
          onClick={() => setOuvert(ouvert === "regenerer" ? null : "regenerer")}
          className={secondaire}
        >
          Régénérer le token
        </button>
        <button
          ref={boutons.supprimer}
          type="button"
          aria-expanded={ouvert === "supprimer"}
          onClick={() => setOuvert(ouvert === "supprimer" ? null : "supprimer")}
          className={`${bouton} text-sm text-alerte hover:bg-tuile-rose hover:text-ton-erreur`}
        >
          Supprimer
        </button>
      </div>
      {ouvert === "regenerer" && (
        <ConfirmationEnLigne
          texte="Régénérer le token ? L'ancienne URL de webhook cessera immédiatement de fonctionner."
          libelle="Régénérer le token"
          envoi={regenerer.isPending}
          nommeeParLaQuestion
          onConfirmer={() =>
            void geste(() => regenerer.mutateAsync(bot.id), "Nouveau token généré : l'ancienne URL de webhook ne fonctionne plus.", boutons.regenerer).then(
              () => {
                setOuvert(null);
                boutons.regenerer.current?.focus();
              },
            )
          }
          onAnnuler={() => {
            setOuvert(null);
            boutons.regenerer.current?.focus();
          }}
          testId="chatbot-confirmer-regenerer"
        />
      )}
      {ouvert === "supprimer" && (
        <ConfirmationEnLigne
          texte="Supprimer ce chatbot ? Son URL de webhook cessera de fonctionner."
          libelle="Supprimer"
          danger
          envoi={supprimer.isPending}
          nommeeParLaQuestion
          onConfirmer={() =>
            void geste(() => supprimer.mutateAsync(bot.id), "Chatbot supprimé.", boutons.supprimer).then((ok) => {
              setOuvert(null);
              // La ligne s'en va avec le chatbot : le focus va au titre de la page.
              if (ok) titre.current?.focus();
              else boutons.supprimer.current?.focus();
            })
          }
          onAnnuler={() => {
            setOuvert(null);
            boutons.supprimer.current?.focus();
          }}
          testId="chatbot-confirmer-supprimer"
        />
      )}
    </li>
  );
}
