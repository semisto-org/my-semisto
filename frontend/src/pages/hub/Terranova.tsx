import { useRef, useState, type FormEvent } from "react";
import { useConnectTerranova, useDisconnectTerranova, useHubTerranova, type HubTerranova } from "../../api/hubTerranova";
import { ApiError } from "../../api/client";
import { ilYa } from "../../lib/dates";
import { Button } from "../../ui/Button";
import { Card } from "../../ui/Card";
import { TextField } from "../../ui/Champs";
import { Chip } from "../../ui/Chip";
import { ModaleConfirmation } from "../../ui/ModaleConfirmation";
import { CadreReglages, useAdminDuHub } from "./CadreReglages";
import { Announcement, useAnnouncement } from "./SimpleSettings";

// « Terranova » of the hub settings: link the hub to its team in Semisto
// Terranova with the key made over there, so that the discussions of the team's
// maps are read in the Messagerie. The key is never shown again.

type Link = NonNullable<HubTerranova["link"]>;
type Announce = (text: string, refused?: boolean) => void;

const REFUSALS: Record<string, string> = {
  key_required: "Colle la clé avant de relier l'équipe.",
  invalid_key: "Terranova ne reconnaît pas cette clé. Vérifie qu'elle est complète, ou crées-en une nouvelle.",
  terranova_unreachable: "Terranova ne répond pas pour l'instant. Réessaie dans quelques minutes.",
};

export function Terranova() {
  const admin = useAdminDuHub();
  const query = useHubTerranova(admin === true);
  return (
    <CadreReglages titre="Terranova" ecran="terranova" admin={admin} requete={query}>
      {(d) => <Screen link={d.link} />}
    </CadreReglages>
  );
}

function Screen({ link }: { link: HubTerranova["link"] }) {
  const [message, announce, alertRef] = useAnnouncement();
  return (
    <>
      <p className="m-0 max-w-2xl text-corps text-encre-douce">
        {link
          ? "Les discussions des cartes de cette équipe se suivent dans la Messagerie, sous « Projets de design »."
          : "Relie l'équipe du hub dans Semisto Terranova : les discussions de ses cartes se suivent alors dans la Messagerie, sous « Projets de design »."}
      </p>
      <Announcement message={message} alertRef={alertRef} />
      {link ? <LinkedTeam link={link} announce={announce} /> : <Connect announce={announce} />}
      <Card titre="Qui voit quoi">
        <ul className="m-0 flex list-disc flex-col gap-1.5 pl-5 text-courant text-encre-douce">
          <li>Chaque membre ne voit que les cartes auxquelles Terranova lui donne accès.</li>
          <li>Terranova reconnaît les membres à leurs adresses e-mail confirmées dans My Semisto.</li>
          <li>Rien n'est copié : les messages restent dans Terranova. Lus ici, ils sont lus là-bas aussi.</li>
          <li>Un message ne prévient qu'une fois, depuis My Semisto. Chacun règle chaque discussion avec sa cloche.</li>
        </ul>
      </Card>
    </>
  );
}

const STATES: Record<Link["state"], { label: string; tone: "success" | "warning"; says?: string }> = {
  active: { label: "Reliée", tone: "success" },
  refused: { label: "Clé refusée", tone: "warning", says: "La clé a été remplacée ou coupée dans Terranova. Colle la nouvelle pour retrouver les discussions." },
  unreachable: { label: "Ne répond pas", tone: "warning", says: "Terranova ne répond pas pour l'instant. Les discussions reviendront d'elles-mêmes." },
};

function LinkedTeam({ link, announce }: { link: Link; announce: Announce }) {
  const disconnect = useDisconnectTerranova();
  const [replacing, setReplacing] = useState(false);
  const [asking, setAsking] = useState(false);
  const cut = useRef<HTMLButtonElement>(null);
  const replace = useRef<HTMLButtonElement>(null);
  const state = STATES[link.state];
  const close = () => {
    setReplacing(false);
    window.setTimeout(() => replace.current?.focus(), 0);
  };
  return (
    <Card data-testid="terranova-link">
      <div className="flex flex-wrap items-center justify-between gap-x-4 gap-y-3">
        <div className="min-w-0 flex-1 basis-60">
          <h2 className="m-0 break-words text-h3-carte font-black leading-[1.2] text-encre">{link.team}</h2>
          <p className="m-0 mt-0.5 text-courant text-texte-discret">
            {link.connected_by ? `Reliée par ${link.connected_by}, ` : "Reliée "}
            {ilYa(link.connected_at)}
          </p>
        </div>
        <Chip tone={state.tone}>{state.label}</Chip>
      </div>
      {state.says && <p className="mb-0 mt-3 text-courant text-encre-douce">{state.says}</p>}
      {replacing || link.state === "refused" ? (
        <div className="mt-5">
          <KeyForm announce={announce} submit="Enregistrer la clé" onDone={() => setReplacing(false)} onCancel={replacing ? close : undefined} />
        </div>
      ) : null}
      {!replacing && (
        <div className="mt-4 flex flex-wrap gap-2">
          {link.state !== "refused" && (
            <Button ref={replace} onClick={() => setReplacing(true)} className="max-md:h-11">
              Changer la clé
            </Button>
          )}
          <Button ref={cut} onClick={() => setAsking(true)} className="max-md:h-11">
            Couper le lien
          </Button>
        </div>
      )}
      {asking && (
        <ModaleConfirmation
          titre={`Couper le lien avec « ${link.team} » ?`}
          libelle={disconnect.isPending ? "Un instant…" : "Couper le lien"}
          danger
          envoi={disconnect.isPending}
          onAnnuler={() => {
            setAsking(false);
            window.setTimeout(() => cut.current?.focus(), 0);
          }}
          onConfirmer={() =>
            disconnect.mutate(undefined, {
              onSuccess: () => announce("Le lien avec Terranova est coupé."),
              onError: () => {
                setAsking(false);
                announce("Le lien n'a pas été coupé. Réessaie.", true);
              },
            })
          }
        >
          <p className="m-0">Les projets de design quittent la Messagerie de tout le hub. Leurs discussions restent dans Terranova.</p>
        </ModaleConfirmation>
      )}
    </Card>
  );
}

function Connect({ announce }: { announce: Announce }) {
  return (
    <Card titre="Relier l'équipe" data-testid="terranova-connect">
      <ol className="mb-5 mt-0 flex list-decimal flex-col gap-1.5 pl-5 text-courant text-encre-douce">
        <li>Dans Terranova, ouvre Admin, puis Équipes.</li>
        <li>Sur l'équipe du hub, clique sur « Relier à My Semisto » et copie la clé.</li>
        <li>Colle-la ici.</li>
      </ol>
      <KeyForm announce={announce} submit="Relier l'équipe" />
    </Card>
  );
}

function KeyForm({ announce, submit, onDone, onCancel }: { announce: Announce; submit: string; onDone?: () => void; onCancel?: () => void }) {
  const connect = useConnectTerranova();
  const [key, setKey] = useState("");
  const [refusal, setRefusal] = useState<string | undefined>();
  const field = useRef<HTMLFormElement>(null);
  const refuse = (code: string | undefined) => {
    setRefusal(REFUSALS[code ?? ""] ?? "L'équipe n'a pas été reliée. Réessaie.");
    field.current?.querySelector("input")?.focus();
  };
  const send = (e: FormEvent) => {
    e.preventDefault();
    if (connect.isPending) return;
    if (!key.trim()) return refuse("key_required");
    setRefusal(undefined);
    connect.mutate(key.trim(), {
      onSuccess: () => {
        announce("L'équipe est reliée. Ses projets sont dans la Messagerie.");
        onDone?.();
      },
      onError: (x) => refuse(x instanceof ApiError ? x.code : undefined),
    });
  };
  return (
    <form ref={field} onSubmit={send} noValidate className="flex flex-col gap-4">
      <TextField
        label="Clé de l'équipe"
        type="password"
        autoComplete="off"
        value={key}
        onChange={(e) => setKey(e.target.value)}
        erreur={refusal}
        placeholder="thl_…"
        className="max-w-xl"
      />
      <div className="flex flex-wrap gap-2">
        <Button type="submit" variant="primary" aria-disabled={connect.isPending || undefined} className="max-md:h-11">
          {connect.isPending ? "Vérification…" : submit}
        </Button>
        {onCancel && (
          <Button onClick={onCancel} className="max-md:h-11">
            Annuler
          </Button>
        )}
      </div>
    </form>
  );
}
