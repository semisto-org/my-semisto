import { useEffect, useRef, useState, type RefObject } from "react";
import { Link, useParams } from "react-router";
import { ApiError } from "../../api/client";
import { useListingStatus, useMarketplaceListing, type ListingPage } from "../../api/myMarketplaceListing";
import { RichText } from "../../components/RichText";
import { useAlertText, useAnnouncer } from "../../lib/announce";
import { ConfirmationEnLigne } from "../../ui/ConfirmationEnLigne";
import { Breadcrumb } from "../../ui/Navigation";
import { ActionsDeModeration } from "./ActionsDeModeration";
import { RequestForm } from "./RequestForm";

// The page of a marketplace listing in v2, after the v1 screen
// (app/views/my_semisto/marketplace/show.html.erb): the moderation notice at
// the top, the photos, the essentials (kind, status, price, place, quantity),
// who offers it, and the description. The author corrects, withdraws and puts
// it back online here; another member asks for it here (« Je prends »).
// A moderator of the hub validates or withdraws it here too, and an admin of
// the hub corrects it.

const button =
  "inline-flex min-h-11 items-center justify-center rounded-full px-4 text-sm font-bold no-underline focus-visible:outline-2 focus-visible:outline-prune";
const card = "rounded-2xl border border-encre/10 bg-white p-5 shadow-sm";
const link = "inline-flex min-h-11 items-center font-bold text-prune underline-offset-2 hover:underline focus-visible:outline-2 focus-visible:outline-prune";
const pill = "rounded-full px-2 py-0.5 text-xs font-bold";

export function MarketplaceListing() {
  const id = Number(useParams().id);
  const query = useMarketplaceListing(id);
  const title = useRef<HTMLHeadingElement>(null);
  // Arriving from the grid or from the form, the focus goes to the title once
  // the listing is there, never left on <body>; the Shell
  // (`MessageDeNavigation`) reads the form's message.
  const focused = useRef(false);
  const data = query.data;
  useEffect(() => {
    if (!data || focused.current) return;
    focused.current = true;
    title.current?.focus();
  }, [data]);

  const notFound = query.error instanceof ApiError && query.error.status === 404;
  const notMember = query.error instanceof ApiError && query.error.code === "not_a_member";

  return (
    <div className="flex max-w-5xl flex-col gap-5 pb-10">
      <Breadcrumb items={[{ libelle: "Marketplace", to: "/marketplace" }, { libelle: data?.title ?? "Annonce" }]} />
      {query.isPending ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement de l'annonce…
        </p>
      ) : notMember ? (
        <p className={`${card} m-0 text-encre-douce`}>La marketplace est réservée aux membres de l'association.</p>
      ) : notFound ? (
        <section className={`${card} flex flex-col gap-2`} data-testid="marketplace-listing-not-found">
          <h1 className="m-0 text-2xl font-black text-prune">Annonce introuvable</h1>
          <p className="m-0 text-encre-douce">Elle a été retirée, ou elle n'est pas d'un hub où tu es membre.</p>
        </section>
      ) : query.isError || !data ? (
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">Impossible de charger l'annonce.</p>
          <button type="button" onClick={() => void query.refetch()} className={`${button} bg-encre text-white`}>
            Réessayer
          </button>
        </div>
      ) : (
        <Listing l={data} titleRef={title} />
      )}
    </div>
  );
}

function StatusPill({ l }: { l: ListingPage }) {
  if (l.status === "withdrawn") return <span className={`${pill} bg-tuile-rose text-ton-erreur`}>Retirée par la modération</span>;
  if (l.status === "archived") return <span className={`${pill} bg-encre/7 text-encre-douce`}>Retirée</span>;
  if (l.validated) return <span className={`${pill} bg-tuile-pousse text-ton-succes`}>Validée</span>;
  return <span className={`${pill} bg-tuile-ble text-ton-attention`}>Pas encore validée</span>;
}

function Notice({ l }: { l: ListingPage }) {
  if (l.status === "withdrawn")
    return (
      <div className="rounded-xl bg-tuile-rose px-4 py-3 text-sm text-ton-erreur" data-testid="marketplace-withdrawn-notice">
        <p className="m-0">
          <strong>Retirée par la modération.</strong>{" "}
          {l.mine
            ? "Elle n'est plus visible des membres. Tu peux la corriger puis la remettre en ligne. Le motif de la modération :"
            : "Elle n'est plus visible des membres. Le motif :"}
        </p>
        <p className="m-0 mt-2 whitespace-pre-line [overflow-wrap:anywhere]" data-testid="marketplace-withdrawal-reason">
          {l.withdrawal_reason}
        </p>
      </div>
    );
  if (l.status === "archived")
    return (
      <p className="m-0 rounded-xl bg-tuile-lavande px-4 py-3 text-sm text-encre-douce" data-testid="marketplace-archived-notice">
        Cette annonce n'est plus sur la marketplace. Toi seul la vois encore.
      </p>
    );
  if (!l.validated)
    return (
      <p className="m-0 rounded-xl bg-tuile-ble px-4 py-3 text-sm text-ton-attention" data-testid="marketplace-pending-notice">
        <strong>Pas encore validée.</strong> Cette annonce est en ligne mais la modération ne l'a pas encore relue. Elle vérifie que l'annonce est bien en lien avec le
        jardin-forêt.
      </p>
    );
  return null;
}

function Listing({ l, titleRef }: { l: ListingPage; titleRef: RefObject<HTMLHeadingElement | null> }) {
  // La phrase de la modération vit ici, pas dans le bloc de modération : un
  // retrait réussi relit l'annonce (modérateur : faux) et démonte ce bloc.
  const [message, announce] = useAnnouncer();
  return (
    <>
      <Notice l={l} />
      <p role="status" className={message ? "m-0 rounded-xl bg-tuile-pousse px-4 py-3 text-sm font-semibold text-ton-succes" : "sr-only"} data-testid="marketplace-moderation-message">
        {message}
      </p>
      <article className="grid gap-6 md:grid-cols-5" data-testid="marketplace-listing">
        <div className="min-w-0 md:col-span-3">
          {l.photos.length > 0 ? (
            <ul className="m-0 flex list-none flex-col gap-3 p-0">
              {l.photos.map((p, i) => (
                <li key={p.id}>
                  <img
                    src={p.url}
                    alt={`Photo ${i + 1} de l'annonce`}
                    loading={i === 0 ? "eager" : "lazy"}
                    className="w-full rounded-xl border border-encre/10 object-cover"
                    data-testid="marketplace-photo"
                  />
                </li>
              ))}
            </ul>
          ) : (
            <div aria-hidden="true" className="flex aspect-[4/3] items-center justify-center rounded-xl bg-tuile-lavande text-5xl text-prune/40">
              ❦
            </div>
          )}
        </div>

        <div className="flex min-w-0 flex-col gap-4 md:order-none md:col-span-2 max-md:order-first">
          <div className="flex flex-col gap-2">
            <p className="m-0 flex flex-wrap items-center gap-2">
              <span className={`${pill} bg-encre/7 text-encre-douce`}>{l.kind_label}</span>
              <StatusPill l={l} />
              {l.hub && <span className={`${pill} bg-tuile-lavande text-prune`}>{l.hub.name}</span>}
            </p>
            <h1 ref={titleRef} tabIndex={-1} className="m-0 text-[clamp(1.8rem,5vw,2.4rem)] font-black leading-tight text-prune [overflow-wrap:anywhere] focus:outline-none">
              {l.title}
            </h1>
          </div>

          <p className="m-0 text-xl font-bold tabular-nums text-prune [overflow-wrap:anywhere]" data-testid="marketplace-price">
            {l.price.semos}
            {l.price.semos && l.price.donation ? (
              <span className="block text-base font-semibold text-encre-douce">ou {l.price.donation}</span>
            ) : (
              l.price.donation
            )}
          </p>

          <ul className="m-0 flex list-none flex-col gap-1 p-0 text-sm text-encre-douce [overflow-wrap:anywhere]" data-testid="marketplace-details">
            <li>{l.location}</li>
            <li>{l.stock}</li>
          </ul>

          <section aria-labelledby="marketplace-author-label" className={card}>
            <h2 id="marketplace-author-label" className="m-0 text-xs font-bold uppercase tracking-wide text-texte-discret">
              Proposé par
            </h2>
            <div className="mt-2 flex items-center gap-3">
              <span aria-hidden="true" className="flex h-10 w-10 flex-none items-center justify-center overflow-hidden rounded-full bg-tuile-lavande text-sm font-bold text-prune">
                {l.author.avatar_url ? <img src={l.author.avatar_url} alt="" className="h-full w-full object-cover" /> : l.author.initials}
              </span>
              <div className="min-w-0">
                <p className="m-0 font-bold text-encre [overflow-wrap:anywhere]" data-testid="marketplace-author">
                  {l.author.name}
                </p>
                {!l.mine && (
                  <a href={l.author.directory_url} className={`${link} -mb-3 -mt-2 text-sm`}>
                    Voir sa fiche dans l'annuaire
                  </a>
                )}
              </div>
            </div>
          </section>

          {l.reward && (
            <p className="m-0 text-sm text-encre-douce" data-testid="marketplace-reward">
              {l.reward}
            </p>
          )}

          {l.moderator && (
            <Moderation
              l={l}
              onFait={(notice) => {
                announce(notice);
                titleRef.current?.focus();
              }}
            />
          )}

          {/* Withdrawn by moderation: nothing left to moderate, an admin can still correct it. */}
          {!l.mine && !l.moderator && l.can_edit && (
            <div data-testid="marketplace-admin-actions">
              <Link to={`/marketplace/${l.id}/edit`} className={`${button} border border-encre/14 bg-white text-encre`}>
                Modifier l'annonce
              </Link>
            </div>
          )}

          {l.request && <RequestForm listingId={l.id} r={l.request} />}

          {l.mine && <OwnerActions l={l} />}
        </div>
      </article>

      {l.description_html && (
        <section aria-labelledby="marketplace-description-label" className={card} data-testid="marketplace-description">
          <h2 id="marketplace-description-label" className="m-0 text-xl font-black text-encre">
            Description
          </h2>
          <RichText html={l.description_html} className="mt-3" />
        </section>
      )}
    </>
  );
}

// Validate or withdraw (with a reason) as a moderator of the hub: the same
// gestures as the « À relire » queue. The listing reloads afterwards; the
// message is said by the page and the focus goes to the title.
function Moderation({ l, onFait }: { l: ListingPage; onFait: (notice: string) => void }) {
  return (
    <div className="flex flex-col gap-2" data-testid="marketplace-moderator">
      <ActionsDeModeration id={l.id} validated={l.validated} modifier={l.can_edit ? `/marketplace/${l.id}/edit` : undefined} onFait={onFait} />
    </div>
  );
}

// Correct, withdraw (with an inline confirmation) or put back online. After a
// gesture the page reloads the listing; the message is said, and the focus
// goes to the button that now stands in place of the one pressed.
function OwnerActions({ l }: { l: ListingPage }) {
  const status = useListingStatus(l.id);
  const [confirming, setConfirming] = useState(false);
  const [message, announce] = useAnnouncer();
  const [error, setError, errorKey] = useAlertText();
  const archiveButton = useRef<HTMLButtonElement>(null);
  const republishButton = useRef<HTMLButtonElement>(null);
  const errorRef = useRef<HTMLParagraphElement>(null);
  const [focusOn, setFocusOn] = useState<{ target: "archive" | "republish" | "error"; n: number } | null>(null);
  const focusN = focusOn?.n ?? 0;
  useEffect(() => {
    if (!focusOn) return;
    const node = { archive: archiveButton, republish: republishButton, error: errorRef }[focusOn.target].current;
    // The new button exists once the reloaded listing is in: until then, wait.
    if (!node) return;
    node.focus();
    setFocusOn(null);
  }, [focusN, l.status]); // eslint-disable-line react-hooks/exhaustive-deps
  const focus = (target: "archive" | "republish" | "error") => setFocusOn((f) => ({ target, n: (f?.n ?? 0) + 1 }));

  const run = (gesture: "archive" | "republish") => {
    if (status.isPending) return;
    setError(null);
    status.mutate(gesture, {
      onSuccess: (r) => {
        setConfirming(false);
        announce(r.message);
        focus(r.status === "published" ? "archive" : "republish");
      },
      onError: (x) => {
        setConfirming(false);
        const detail = x instanceof ApiError ? (x.details.error as { message?: string } | undefined)?.message : undefined;
        setError(detail ?? (gesture === "archive" ? "L'annonce n'a pas pu être retirée. Réessaie." : "L'annonce n'a pas pu être remise en ligne. Réessaie."));
        focus("error");
      },
    });
  };

  return (
    <div className="flex flex-col gap-3" data-testid="marketplace-owner-actions">
      <div className="flex flex-wrap items-center gap-2">
        <Link to={`/marketplace/${l.id}/edit`} className={`${button} bg-encre text-white`}>
          Modifier
        </Link>
        {l.status === "published" ? (
          <button
            ref={archiveButton}
            type="button"
            aria-expanded={confirming}
            onClick={() => setConfirming(true)}
            className={`${button} border border-encre/14 bg-white text-encre`}
          >
            Retirer de la marketplace
          </button>
        ) : (
          <button
            ref={republishButton}
            type="button"
            aria-disabled={status.isPending || undefined}
            onClick={() => run("republish")}
            className={`${button} border border-encre/14 bg-white text-encre aria-disabled:cursor-wait aria-disabled:opacity-60`}
          >
            {status.isPending ? "En cours…" : "Remettre en ligne"}
          </button>
        )}
      </div>
      {confirming && l.status === "published" && (
        <ConfirmationEnLigne
          texte="Retirer cette annonce de la marketplace ? Tu pourras la remettre en ligne."
          libelle="Retirer de la marketplace"
          envoi={status.isPending}
          onConfirmer={() => run("archive")}
          onAnnuler={() => {
            setConfirming(false);
            focus("archive");
          }}
          testId="marketplace-archive-confirm"
        />
      )}
      {error && (
        <p key={errorKey} ref={errorRef} tabIndex={-1} role="alert" className="m-0 text-sm font-semibold text-alerte focus:outline-none">
          {error}
        </p>
      )}
      <p role="status" className={message ? "m-0 text-sm font-semibold text-ton-succes" : "sr-only"} data-testid="marketplace-status-message">
        {message}
      </p>
    </div>
  );
}
