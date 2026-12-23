import { useEffect, useRef, useState, type FormEvent } from "react";
import { Link, useSearchParams } from "react-router";
import {
  useConfirmMailbox,
  useConnectMailbox,
  useDeleteMailbox,
  useDisconnectMailbox,
  useHubMailboxes,
  useUpdateMailbox,
  type HubMailboxes,
  type Mailbox,
} from "../../api/mailboxes";
import { MAILBOX_COLORS, type MailboxColor } from "../../mail/colors";
import { ilYa } from "../../lib/dates";
import { Button } from "../../ui/Button";
import { Card } from "../../ui/Card";
import { TextField } from "../../ui/Champs";
import { Chip } from "../../ui/Chip";
import { ModaleConfirmation } from "../../ui/ModaleConfirmation";
import { CadreReglages, useAdminDuHub } from "./CadreReglages";
import { Announcement, errorReason, useAnnouncement } from "./SimpleSettings";

// « Boîtes mail » of the hub settings (Michael, 2026-12-23): connect a shared
// Google mailbox by signing in with it, without anything to do in the Google
// Cloud console. Google says which address it is; an admin confirms it, gives it
// a name and a colour, and only then are the emails copied.

const GOOGLE = (
  <svg width="16" height="16" viewBox="0 0 24 24" aria-hidden="true">
    <path fill="#4285F4" d="M23 12.3c0-.8-.1-1.6-.2-2.3H12v4.5h6.2a5.3 5.3 0 0 1-2.3 3.5v2.9h3.7c2.2-2 3.4-5 3.4-8.6z" />
    <path fill="#34A853" d="M12 23.5c3.1 0 5.7-1 7.6-2.8l-3.7-2.9c-1 .7-2.3 1.1-3.9 1.1-3 0-5.5-2-6.4-4.7H1.8v3a11.5 11.5 0 0 0 10.2 6.3z" />
    <path fill="#FBBC05" d="M5.6 14.2a6.9 6.9 0 0 1 0-4.4v-3H1.8a11.5 11.5 0 0 0 0 10.4z" />
    <path fill="#EA4335" d="M12 5.1c1.7 0 3.2.6 4.4 1.7l3.3-3.3A11.5 11.5 0 0 0 1.8 6.8l3.8 3C6.5 7.1 9 5.1 12 5.1z" />
  </svg>
);

// What Google, or our own checks, refused on the way back (`?refused=`).
const REFUSALS: Record<string, string> = {
  cancelled: "Connexion annulée : aucune boîte n'a été ajoutée.",
  expired: "La demande de connexion n'est plus valable. Recommence depuis cette page.",
  scope_missing: "Google n'a pas donné le droit de lire et d'envoyer les emails. Recommence en gardant la case cochée.",
  other_address: "Tu t'es connecté·e avec une autre adresse que celle de la boîte à reconnecter. Choisis la bonne adresse chez Google.",
  other_hub: "Cette boîte est déjà connectée dans un autre hub.",
  admin_policy_enforced: "Google Workspace bloque l'application. Un·e admin Google doit l'autoriser une fois dans la console d'administration.",
  org_internal: "Cette adresse n'appartient pas à l'organisation Google de Semisto.",
  google: "Google n'a pas répondu comme prévu. Réessaie dans un instant.",
};

const integer = new Intl.NumberFormat("fr-BE");

export function Mailboxes() {
  const admin = useAdminDuHub();
  const query = useHubMailboxes(admin === true);
  return (
    <CadreReglages titre="Boîtes mail" ecran="mailboxes" admin={admin} requete={query}>
      {(d) => <Screen d={d} />}
    </CadreReglages>
  );
}

function Screen({ d }: { d: HubMailboxes }) {
  const [params, setParams] = useSearchParams();
  const [message, announce, alertRef] = useAnnouncement();
  const connect = useConnectMailbox();

  // Back from Google: said once, then the address is clean again.
  const refused = params.get("refused");
  const connected = params.get("connected");
  useEffect(() => {
    if (!refused && !connected) return;
    if (refused) announce(REFUSALS[refused] ?? REFUSALS.google!, true);
    else {
      const mailbox = d.mailboxes.find((m) => String(m.id) === connected);
      announce(mailbox ? `${mailbox.email_address} est reconnectée.` : "La boîte est reconnectée.");
    }
    setParams({}, { replace: true });
  }, [refused, connected, announce, setParams, d.mailboxes]);

  const goToGoogle = (mailboxId: number | null) => {
    if (connect.isPending) return;
    connect.mutate(mailboxId, {
      onSuccess: (url) => window.location.assign(url),
      onError: (x) => announce(errorReason(x, "Impossible d'ouvrir Google pour l'instant. Réessaie."), true),
    });
  };

  const pending = d.mailboxes.filter((m) => m.status === "pending");
  const mailboxes = d.mailboxes.filter((m) => m.status !== "pending");

  return (
    <>
      <div className="flex flex-wrap items-center justify-between gap-x-6 gap-y-3">
        <p className="m-0 max-w-xl flex-1 basis-72 text-corps text-encre-douce">
          Les boîtes Google que l'équipe traite ensemble dans Mail. Gmail continue de fonctionner comme avant : les deux restent synchronisés.
        </p>
        {d.available && (
          <Button variant="primary" onClick={() => goToGoogle(null)} aria-disabled={connect.isPending || undefined} data-testid="connect-mailbox">
            Connecter une boîte
          </Button>
        )}
      </div>
      <Announcement message={message} alertRef={alertRef} />

      {!d.available && (
        <Card titre="La connexion avec Google n'est pas encore activée" data-testid="mailboxes-unavailable">
          <p className="m-0 text-corps text-encre-douce">
            Il reste une étape à faire une seule fois, sur le serveur. Ensuite, chaque boîte se connecte d'ici, en se connectant à Google.
          </p>
        </Card>
      )}

      {pending.map((m) => (
        <PendingMailbox key={m.id} mailbox={m} colors={d.colors} announce={announce} />
      ))}

      {mailboxes.length > 0 ? (
        <ul className="m-0 flex list-none flex-col gap-3 p-0" aria-label="Boîtes connectées" data-testid="mailboxes">
          {mailboxes.map((m) => (
            <MailboxCard key={m.id} mailbox={m} colors={d.colors} available={d.available} announce={announce} onReconnect={() => goToGoogle(m.id)} />
          ))}
        </ul>
      ) : (
        d.available &&
        pending.length === 0 && (
          <p className="m-0 rounded-vide bg-fond-vide px-5 py-8 text-center text-courant text-texte-discret">
            Aucune boîte pour l'instant. Connecte la première avec son adresse Google, par exemple celle du hub.
          </p>
        )
      )}

      <Card titre="Qui y a accès" compteur={d.people.length || undefined}>
        <p className="m-0 text-courant text-encre-douce" data-testid="mail-people">
          {d.people.length > 0
            ? `${d.people.map((p) => p.name).join(", ")}. Chacune de ces personnes voit toutes les boîtes ci-dessus.`
            : "Personne pour l'instant. Donne l'accès « Mail » aux personnes qui traitent les emails."}
        </p>
        <Link to="/hub/reglages/personnes" className="mt-3 inline-block text-courant font-bold text-prune underline underline-offset-2">
          Gérer les accès
        </Link>
      </Card>
    </>
  );
}

type Announce = (text: string, refused?: boolean) => void;

// « Is it the right one? » : nothing is copied before this yes.
function PendingMailbox({ mailbox, colors, announce }: { mailbox: Mailbox; colors: MailboxColor[]; announce: Announce }) {
  const confirm = useConfirmMailbox();
  const remove = useDeleteMailbox();
  const title = useRef<HTMLHeadingElement>(null);
  useEffect(() => title.current?.focus(), []);
  const titleId = `mailbox-${mailbox.id}-title`;

  return (
    <section aria-labelledby={titleId} className="rounded-carte bg-white px-carte-x py-carte-y shadow-carte-douce outline-2 outline-prune" data-testid="pending-mailbox">
      <h2 id={titleId} ref={title} tabIndex={-1} className="m-0 break-words text-h2 font-black text-encre focus:outline-none">
        Connecter {mailbox.email_address} ?
      </h2>
      <p className="mb-5 mt-1.5 text-courant text-encre-douce">
        C'est l'adresse que Google a reconnue. Tous ses emails seront copiés ici, les plus récents d'abord. Rien ne change dans Gmail.
      </p>
      <LookForm
        mailbox={mailbox}
        colors={colors}
        submitLabel={confirm.isPending ? "Connexion…" : "Oui, connecter cette boîte"}
        cancelLabel="Non, annuler"
        pending={confirm.isPending || remove.isPending}
        onSubmit={(look) =>
          confirm.mutate(look, {
            onSuccess: () => announce(`${mailbox.email_address} est connectée. Les emails arrivent.`),
            onError: (x) => announce(errorReason(x, "La boîte n'a pas été connectée. Réessaie."), true),
          })
        }
        onCancel={() =>
          remove.mutate(mailbox.id, {
            onSuccess: () => announce("Connexion annulée : aucune boîte n'a été ajoutée."),
            onError: () => announce("La connexion n'a pas été annulée. Réessaie.", true),
          })
        }
      />
    </section>
  );
}

function MailboxCard({ mailbox, colors, available, announce, onReconnect }: { mailbox: Mailbox; colors: MailboxColor[]; available: boolean; announce: Announce; onReconnect: () => void }) {
  const [editing, setEditing] = useState(false);
  const [question, setQuestion] = useState<"disconnect" | "delete" | null>(null);
  const update = useUpdateMailbox();
  const disconnect = useDisconnectMailbox();
  const remove = useDeleteMailbox();
  const editButton = useRef<HTMLButtonElement>(null);
  const closeEditing = () => {
    setEditing(false);
    window.setTimeout(() => editButton.current?.focus(), 0);
  };
  const connected = mailbox.status === "active" || mailbox.status === "access_lost";

  return (
    <Card as="li" data-testid="mailbox" data-status={mailbox.status}>
      <div className="flex flex-wrap items-center justify-between gap-x-4 gap-y-3">
        <div className="flex min-w-0 flex-1 basis-60 items-start gap-3">
          <span aria-hidden="true" className={`mt-[7px] h-2.5 w-2.5 flex-none rounded-full ${MAILBOX_COLORS[mailbox.color].dot}`} />
          <div className="min-w-0">
            <h2 className="m-0 break-words text-h3-carte font-black leading-[1.2] text-encre">{mailbox.name}</h2>
            <p className="m-0 mt-0.5 break-words text-courant text-texte-discret">{mailbox.email_address}</p>
          </div>
        </div>
        <State mailbox={mailbox} />
      </div>

      {mailbox.status === "active" && !mailbox.import.finished && <ImportProgress mailbox={mailbox} />}
      {mailbox.status === "access_lost" && (
        <p className="mb-0 mt-3 text-courant text-encre-douce">
          Google ne donne plus accès à cette boîte, souvent parce que son mot de passe a changé. Les nouveaux emails n'arrivent plus.
        </p>
      )}
      {mailbox.status === "disconnected" && (
        <p className="mb-0 mt-3 text-courant text-encre-douce">Les emails déjà copiés restent lisibles dans Mail. Les nouveaux n'arrivent plus.</p>
      )}

      {editing ? (
        <div className="mt-5">
          <LookForm
            mailbox={mailbox}
            colors={colors}
            submitLabel={update.isPending ? "Enregistrement…" : "Enregistrer"}
            cancelLabel="Annuler"
            pending={update.isPending}
            onSubmit={(look) =>
              update.mutate(look, {
                onSuccess: () => {
                  closeEditing();
                  announce(`« ${look.name} » est enregistrée.`);
                },
                onError: (x) => announce(errorReason(x, "La boîte n'a pas été modifiée. Réessaie."), true),
              })
            }
            onCancel={closeEditing}
          />
        </div>
      ) : (
        <div className="mt-4 flex flex-wrap gap-2">
          {mailbox.status !== "active" && available && (
            <Button onClick={onReconnect} icone={GOOGLE} aria-label={`Reconnecter ${mailbox.name}`} className="max-md:h-11">
              Reconnecter
            </Button>
          )}
          <Button ref={editButton} onClick={() => setEditing(true)} aria-label={`Modifier ${mailbox.name}`} className="max-md:h-11">
            Modifier
          </Button>
          <Button onClick={() => setQuestion(connected ? "disconnect" : "delete")} aria-label={`${connected ? "Déconnecter" : "Supprimer"} ${mailbox.name}`} className="max-md:h-11">
            {connected ? "Déconnecter" : "Supprimer"}
          </Button>
        </div>
      )}

      {question === "disconnect" && (
        <ModaleConfirmation
          titre={`Déconnecter « ${mailbox.name} » ?`}
          libelle={disconnect.isPending ? "Déconnexion…" : "Déconnecter"}
          envoi={disconnect.isPending}
          onAnnuler={() => setQuestion(null)}
          onConfirmer={() =>
            disconnect.mutate(mailbox.id, {
              onSuccess: () => announce(`${mailbox.email_address} est déconnectée.`),
              onError: () => announce("La boîte n'a pas été déconnectée. Réessaie.", true),
              onSettled: () => setQuestion(null),
            })
          }
        >
          <p className="m-0 text-courant text-encre-douce">
            Les nouveaux emails n'arriveront plus ici. Ceux déjà copiés restent lisibles, et rien ne change dans Gmail. Tu pourras la reconnecter.
          </p>
        </ModaleConfirmation>
      )}
      {question === "delete" && (
        <ModaleConfirmation
          titre={`Supprimer « ${mailbox.name} » de My Semisto ?`}
          libelle={remove.isPending ? "Suppression…" : "Supprimer"}
          danger
          envoi={remove.isPending}
          onAnnuler={() => setQuestion(null)}
          onConfirmer={() =>
            remove.mutate(mailbox.id, {
              onSuccess: () => announce(`${mailbox.email_address} est supprimée de My Semisto.`),
              onError: () => announce("La boîte n'a pas été supprimée. Réessaie.", true),
              onSettled: () => setQuestion(null),
            })
          }
        >
          <p className="m-0 text-courant text-encre-douce">
            Ses emails copiés, les attributions et les commentaires disparaissent d'ici pour de bon. Les emails restent dans Gmail.
          </p>
        </ModaleConfirmation>
      )}
    </Card>
  );
}

function State({ mailbox }: { mailbox: Mailbox }) {
  if (mailbox.status === "access_lost") return <Chip tone="warning">À reconnecter</Chip>;
  if (mailbox.status === "disconnected") return <Chip>Déconnectée</Chip>;
  return (
    <span className="flex items-center gap-2.5">
      {mailbox.synced_at && <span className="text-secondaire text-texte-discret">mise à jour {ilYa(mailbox.synced_at)}</span>}
      <Chip tone="success">Connectée</Chip>
    </span>
  );
}

function ImportProgress({ mailbox }: { mailbox: Mailbox }) {
  const { count, total } = mailbox.import;
  const share = total ? Math.min(100, Math.round((count / total) * 100)) : null;
  return (
    <div className="mt-4 flex flex-col gap-1.5" data-testid="import-progress">
      <p className="m-0 text-courant text-encre-douce">
        L'historique arrive, les emails récents d'abord : {integer.format(count)}
        {total ? ` conversations sur environ ${integer.format(Math.max(total, count))}` : " conversations"}.
      </p>
      {share !== null && (
        <div role="progressbar" aria-label={`Import de ${mailbox.name}`} aria-valuemin={0} aria-valuemax={100} aria-valuenow={share} className="h-1.5 overflow-hidden rounded-full bg-encre/7">
          <div className="h-full rounded-full bg-prune transition-[width] motion-reduce:transition-none" style={{ width: `${Math.max(share, 2)}%` }} />
        </div>
      )}
    </div>
  );
}

function LookForm({
  mailbox,
  colors,
  submitLabel,
  cancelLabel,
  pending,
  onSubmit,
  onCancel,
}: {
  mailbox: Mailbox;
  colors: MailboxColor[];
  submitLabel: string;
  cancelLabel: string;
  pending: boolean;
  onSubmit: (look: { id: number; name: string; color: MailboxColor }) => void;
  onCancel: () => void;
}) {
  const [name, setName] = useState(mailbox.name);
  const [color, setColor] = useState(mailbox.color);
  const [missing, setMissing] = useState(false);
  const submit = (e: FormEvent) => {
    e.preventDefault();
    if (pending) return;
    if (!name.trim()) return setMissing(true);
    onSubmit({ id: mailbox.id, name: name.trim(), color });
  };
  return (
    <form onSubmit={submit} noValidate className="flex flex-col gap-4">
      <div className="flex flex-wrap items-start gap-x-8 gap-y-4">
        <TextField
          label="Nom dans My Semisto"
          value={name}
          maxLength={40}
          onChange={(e) => {
            setName(e.target.value);
            setMissing(false);
          }}
          erreur={missing ? "Donne un nom à la boîte." : undefined}
          className="min-w-0 flex-1 basis-56"
        />
        <fieldset className="m-0 min-w-0 border-0 p-0">
          <legend className="mb-1.5 p-0 text-libelle font-black text-encre">Couleur</legend>
          <div className="flex flex-wrap gap-1">
            {colors.map((c) => (
              <label key={c} title={MAILBOX_COLORS[c].label} className="group relative inline-flex h-11 w-11 cursor-pointer items-center justify-center rounded-champ has-[:checked]:bg-encre/7 has-[:focus-visible]:outline-2 has-[:focus-visible]:outline-prune md:h-10 md:w-10">
                <input type="radio" name={`mailbox-${mailbox.id}-color`} value={c} checked={color === c} onChange={() => setColor(c)} className="sr-only" aria-label={MAILBOX_COLORS[c].label} />
                <span aria-hidden="true" className={`inline-flex h-6 w-6 items-center justify-center rounded-full ${MAILBOX_COLORS[c].dot}`}>
                  {color === c && (
                    <svg width="13" height="13" viewBox="0 0 24 24" fill="none" stroke="white" strokeWidth={3.5} strokeLinecap="round" strokeLinejoin="round">
                      <path d="m5 12.5 4.5 4.5L19 7.5" />
                    </svg>
                  )}
                </span>
              </label>
            ))}
          </div>
        </fieldset>
      </div>
      <div className="flex flex-wrap gap-2">
        <Button type="submit" variant="primary" aria-disabled={pending || undefined} className="max-md:h-11">
          {submitLabel}
        </Button>
        <Button onClick={onCancel} aria-disabled={pending || undefined} className="max-md:h-11">
          {cancelLabel}
        </Button>
      </div>
    </form>
  );
}
