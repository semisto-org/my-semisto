import { useId, useRef, useState } from "react";
import { ApiError } from "../../api/client";
import { useOrganisationLogo, type CrmContactRecord } from "../../api/contacts";
import { Button, FOCUS } from "../../ui/Button";
import { Icon } from "../../ui/Icon";
import { OrganisationLogo } from "../../ui/OrganisationLogo";
import { SideDrawer } from "../../ui/Drawer";
import { AppLink } from "../academy/directory/Layout";
import { DrawerHead } from "../mail/Drawer";

// The logo of an organisation, on its card: its tile opens a drawer to search it
// on the website, send a picture, or remove it.

const REFUSALS: Record<string, string> = {
  logo_not_found: "Aucun logo trouvé sur le site. Envoie une image à la place.",
  no_website: "Ajoute d'abord le site web de l'organisation.",
  unreadable_image: "Cette image ne convient pas : essaie un PNG, un JPEG ou un SVG d'au moins 24 pixels de large.",
  too_large: "Cette image est trop lourde : 10 Mo au plus.",
  rate_limited: "Trop d'essais d'affilée. Réessaie dans une minute.",
};

export function LogoButton({ c }: { c: CrmContactRecord["contact"] }) {
  const [open, setOpen] = useState(false);
  return (
    <>
      <button
        type="button"
        data-opens-drawer
        onClick={() => setOpen(true)}
        aria-label={c.logo_url ? "Changer le logo" : "Ajouter un logo"}
        title={c.logo_url ? "Changer le logo" : "Ajouter un logo"}
        className={`relative flex-none cursor-pointer rounded-[20px] border-0 bg-transparent p-0 ${FOCUS}`}
        data-testid="logo-button"
      >
        <OrganisationLogo name={c.name} src={c.logo_url} size={80} />
        <span aria-hidden="true" className="absolute -bottom-1.5 -right-1.5 inline-flex size-7 items-center justify-center rounded-full border border-encre/15 bg-white text-encre-douce">
          <Icon name="pencil" size={13} />
        </span>
      </button>
      {open && <LogoDrawer c={c} onClose={() => setOpen(false)} />}
    </>
  );
}

function LogoDrawer({ c, onClose }: { c: CrmContactRecord["contact"]; onClose: () => void }) {
  const titleId = useId();
  const file = useRef<HTMLInputElement>(null);
  const logo = useOrganisationLogo(c.id);
  const [done, setDone] = useState("");
  const doing = logo.isPending ? logo.variables.gesture : null;
  const run = (variables: Parameters<typeof logo.mutate>[0], message: string) => {
    if (logo.isPending) return;
    setDone("");
    logo.mutate(variables, { onSuccess: () => setDone(message) });
  };
  const refusal = logo.error ? ((logo.error instanceof ApiError && REFUSALS[logo.error.code]) || "Le logo n'a pas pu être enregistré. Réessaie.") : null;

  return (
    <SideDrawer titleId={titleId} onClose={onClose}>
      <DrawerHead titleId={titleId} title="Logo" onClose={onClose} />
      <div className="flex flex-col gap-5 px-4 py-5 md:px-7">
        <div className="overflow-hidden rounded-2xl border border-encre/10">
          <OrganisationLogo name={c.name} src={c.logo_url} size={180} shape="banner" />
        </div>
        {/* Always there, so that a screen reader hears the news. */}
        <p role="status" className={`m-0 text-encre-douce ${doing || done ? "" : "sr-only"}`}>
          {doing === "search" ? "Recherche du logo sur le site…" : doing === "send" ? "Envoi de l'image…" : doing === "remove" ? "Un instant…" : done}
        </p>
        {refusal && (
          <p role="alert" className="m-0 font-semibold text-alerte">
            {refusal}
          </p>
        )}
        <div className="flex flex-col gap-2">
          <div className="flex flex-wrap gap-2">
            {c.searchable_logo && (
              <Button onClick={() => run({ gesture: "search" }, "Logo trouvé sur le site.")} aria-disabled={logo.isPending || undefined} icon={<Icon name="search" size={15} />} className="max-sm:h-11">
                Chercher sur le site
              </Button>
            )}
            <Button onClick={() => !logo.isPending && file.current?.click()} aria-disabled={logo.isPending || undefined} icon={<Icon name="image" size={15} />} className="max-sm:h-11">
              Envoyer une image
            </Button>
            {c.logo_url && (
              <Button onClick={() => run({ gesture: "remove" }, "Logo retiré.")} aria-disabled={logo.isPending || undefined} icon={<Icon name="trash" size={15} />} className="max-sm:h-11">
                Retirer
              </Button>
            )}
          </div>
          <input
            ref={file}
            type="file"
            accept="image/png,image/jpeg,image/webp,image/gif,image/svg+xml"
            aria-label="Image du logo"
            className="hidden"
            onChange={(e) => {
              const picture = e.target.files?.[0];
              e.target.value = "";
              if (picture) run({ gesture: "send", file: picture }, "Logo enregistré.");
            }}
          />
        </div>
        <p className="m-0 text-secondaire text-texte-discret">
          {c.searchable_logo ? (
            "Le logo se cherche tout seul quand tu changes le site web de l'organisation. Une image que tu envoies n'est jamais remplacée."
          ) : (
            <>
              Avec le{" "}
              <AppLink url={`/app/contacts/${c.id}/edit`} className={`text-prune underline underline-offset-2 ${FOCUS}`}>
                site web de l'organisation
              </AppLink>
              , le logo se cherche tout seul.
            </>
          )}
        </p>
      </div>
    </SideDrawer>
  );
}
