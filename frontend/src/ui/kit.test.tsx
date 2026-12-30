import { act, fireEvent, render, screen, within } from "@testing-library/react";
import { MemoryRouter } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { Avatar, AvatarStack, couleurDe } from "./Avatar";
import { Button, IconButton, PageHeaderActions } from "./Button";
import { HighlightCard, StatTile } from "./Card";
import { SegmentedControl, Switch, TextField } from "./Champs";
import { CountBadge, Dot } from "./Chip";
import { Breadcrumb, DataTable, StackedSectionTabs } from "./Navigation";
import { EmptyState, Skeleton, ToastProvider, useToast } from "./Retours";

afterEach(() => vi.useRealTimers());

describe("Button", () => {
  it("le principal porte la pastille flèche, cachée au lecteur d'écran", () => {
    render(<Button variant="primary">Proposer un carnet</Button>);
    const b = screen.getByRole("button", { name: "Proposer un carnet" });
    expect(b.className).toContain("bg-encre");
    expect(b.querySelector(".bg-bourgeon")?.getAttribute("aria-hidden")).toBe("true");
  });

  it("prend 29 px dans l'en-tête et 38 px ailleurs", () => {
    render(
      <>
        <Button enTete>En-tête</Button>
        <Button>Ligne</Button>
      </>,
    );
    expect(screen.getByRole("button", { name: "En-tête" }).className).toContain("h-[29px]");
    expect(screen.getByRole("button", { name: "Ligne" }).className).toContain("h-[38px]");
  });

  it("un bouton icône a toujours un nom", () => {
    render(<IconButton label="Modifier">✎</IconButton>);
    expect(screen.getByRole("button", { name: "Modifier" })).toBeInTheDocument();
  });
});

describe("Pastilles", () => {
  it("le compteur dit ce qu'il compte, et rien sous 1", () => {
    const { rerender, container } = render(<CountBadge count={4} label="messages non lus" />);
    expect(screen.getByText("4 messages non lus")).toHaveClass("sr-only");
    rerender(<CountBadge count={0} label="messages non lus" />);
    expect(container).toBeEmptyDOMElement();
  });

  it("le point est cerclé d'encre sur fond clair, de blanc sur fond sombre", () => {
    const { container, rerender } = render(<Dot label="Une échéance approche" />);
    expect(container.querySelector('[aria-hidden="true"]')?.className).toContain("var(--color-encre)");
    rerender(<Dot label="Une échéance approche" surFonce />);
    expect(container.querySelector('[aria-hidden="true"]')?.className).toContain("var(--color-surface)");
    expect(screen.getByText("Une échéance approche")).toHaveClass("sr-only");
  });
});

describe("Avatar", () => {
  it("donne toujours la même couleur au même nom", () => {
    expect(couleurDe("Camille Delvaux")).toBe(couleurDe("Camille Delvaux"));
    render(<Avatar name="Camille Delvaux" annoncer />);
    expect(screen.getByRole("img", { name: "Camille Delvaux" }).getAttribute("style")).toContain("var(--color-avatar-");
  });

  it("couvre le disque avec la photo quand src est fourni, et garde les initiales dessous", () => {
    const { container } = render(<Avatar name="Camille Delvaux" src="/rails/active_storage/blobs/avatar.png" />);
    expect(container.querySelector("img")).toHaveAttribute("src", "/rails/active_storage/blobs/avatar.png");
    expect(container.textContent).toContain("CD");
  });

  it("montre trois visages puis +N, et se lit comme la liste des noms", () => {
    render(<AvatarStack names={["Margot Lenoir", "Youssef Benali", "Camille Delvaux", "Léa Martin"]} />);
    expect(screen.getByRole("img", { name: "Margot Lenoir, Youssef Benali, Camille Delvaux, Léa Martin" })).toBeInTheDocument();
    expect(screen.getByText("+1")).toBeInTheDocument();
  });
});

describe("Cartes", () => {
  it("la tuile prend le pastel de son rang, la légende en encre douce", () => {
    const { container } = render(<StatTile rang={2} valeur="12 h 30" legende="ce mois-ci" />);
    expect(container.firstElementChild?.className).toContain("bg-tuile-ble");
    expect(screen.getByText("ce mois-ci").className).toContain("text-encre-douce");
  });

  it("la carte sombre est en encre", () => {
    const { container } = render(<HighlightCard surtitre="Portefeuille" valeur="12 Semos" />);
    expect(container.firstElementChild?.className).toContain("bg-encre");
  });
});

describe("Champs", () => {
  it("relie le libellé et le message d'erreur au champ", () => {
    render(<TextField label="Date" erreur="Cette date n'existe pas." />);
    const champ = screen.getByLabelText("Date");
    expect(champ).toHaveAttribute("aria-invalid", "true");
    expect(champ).toHaveAccessibleDescription("Cette date n'existe pas.");
  });

  it("l'interrupteur dit son état et le bascule", () => {
    const onChange = vi.fn();
    render(<Switch label="Dates réelles" checked={false} onChange={onChange} />);
    const s = screen.getByRole("switch", { name: "Dates réelles" });
    expect(s).toHaveAttribute("aria-checked", "false");
    fireEvent.click(s);
    expect(onChange).toHaveBeenCalledWith(true);
  });

  it("le contrôle segmenté marque le choix actif", () => {
    const onChange = vi.fn();
    render(<SegmentedControl label="Vue" valeur="semaine" onChange={onChange} choix={[{ valeur: "jour", libelle: "Jour" }, { valeur: "semaine", libelle: "Semaine" }]} />);
    const groupe = screen.getByRole("group", { name: "Vue" });
    // Default is content-sized so a flex-col parent does not stretch it full width.
    expect(groupe).toHaveClass("w-fit", "self-start");
    expect(screen.getByRole("button", { name: "Semaine" })).toHaveAttribute("aria-pressed", "true");
    fireEvent.click(screen.getByRole("button", { name: "Jour" }));
    expect(onChange).toHaveBeenCalledWith("jour");
  });

  it("le contrôle segmenté qui déborde fond son bord coupé et montre le choix actif", () => {
    // jsdom has no layout: give the group a 200 px viewport on 400 px of segments, the active one at 300 px.
    const sizes = vi.spyOn(HTMLElement.prototype, "scrollWidth", "get").mockReturnValue(400);
    const client = vi.spyOn(HTMLElement.prototype, "clientWidth", "get").mockReturnValue(200);
    const offset = vi.spyOn(HTMLElement.prototype, "offsetLeft", "get").mockImplementation(function (this: HTMLElement) {
      return this.getAttribute("aria-pressed") === "true" ? 300 : 0;
    });
    const width = vi.spyOn(HTMLElement.prototype, "offsetWidth", "get").mockReturnValue(80);
    try {
      render(<SegmentedControl label="Vues" valeur="c" onChange={() => {}} choix={[{ valeur: "a", libelle: "Un" }, { valeur: "b", libelle: "Deux" }, { valeur: "c", libelle: "Trois" }]} />);
      const groupe = screen.getByRole("group", { name: "Vues" });
      expect(groupe.scrollLeft).toBe(212);
      expect(groupe).toHaveAttribute("data-overflow");
      expect(groupe.style.maskImage).toContain("transparent");
      // A segment reached by keyboard comes out from under the fade too.
      groupe.scrollLeft = 0;
      fireEvent.focus(screen.getByRole("button", { name: "Trois" }));
      expect(groupe.scrollLeft).toBe(212);
    } finally {
      sizes.mockRestore();
      client.mockRestore();
      offset.mockRestore();
      width.mockRestore();
    }
  });
});

describe("Navigation", () => {
  it("le fil d'Ariane marque la page courante", () => {
    render(
      <MemoryRouter>
        <Breadcrumb items={[{ libelle: "Carnets Semisto", to: "/carnets" }, { libelle: "Greffer ses fruitiers" }]} />
      </MemoryRouter>,
    );
    const fil = screen.getByRole("navigation", { name: "Fil d'Ariane" });
    expect(fil).toHaveClass("text-sm", "text-texte-discret");
    expect(screen.getByRole("link", { name: "Carnets Semisto" })).toBeInTheDocument();
    expect(screen.getByText("Greffer ses fruitiers")).toHaveAttribute("aria-current", "page");
  });

  it("n'affiche pas un fil sans parent cliquable", () => {
    const { rerender } = render(
      <MemoryRouter>
        <Breadcrumb items={[{ libelle: "Projets" }]} />
      </MemoryRouter>,
    );
    expect(screen.queryByRole("navigation", { name: "Fil d'Ariane" })).not.toBeInTheDocument();

    rerender(
      <MemoryRouter>
        <Breadcrumb items={[{ libelle: "Compte et réglages" }, { libelle: "Profil" }]} />
      </MemoryRouter>,
    );
    expect(screen.queryByRole("navigation", { name: "Fil d'Ariane" })).not.toBeInTheDocument();
  });

  it("le niveau 1 est une barre soulignée, le niveau 2 une ligne plus calme, et aucun des deux n'est une pilule encre", () => {
    render(
      <MemoryRouter>
        <StackedSectionTabs
          primary={{
            label: "Sections de l'Academy",
            items: [
              { key: "activities", label: "Activités", url: "/app/academy", current: false },
              { key: "settings", label: "Réglages", url: "/app/academy/settings/venues", current: true },
            ],
          }}
          secondary={{
            label: "Réglages",
            items: [
              { key: "locations", label: "Lieux", url: "/app/academy/settings/venues", current: true },
              { key: "codes", label: "Codes promo", url: "/app/academy/settings/promo-codes", current: false },
            ],
          }}
        />
      </MemoryRouter>,
    );
    const sections = screen.getByRole("navigation", { name: "Sections de l'Academy" });
    const reglages = within(sections).getByRole("link", { name: "Réglages" });
    const sous = screen.getByRole("navigation", { name: "Réglages" });
    const lieux = within(sous).getByRole("link", { name: "Lieux" });
    const codes = within(sous).getByRole("link", { name: "Codes promo" });

    expect(sections.className).toContain("border-b");
    expect(reglages).toHaveClass("border-encre", "border-b-[2.5px]", "font-bold", "text-encre", "no-underline");
    expect(reglages).not.toHaveClass("bg-encre");
    expect(reglages).not.toHaveClass("rounded-full");
    expect(reglages).not.toHaveClass("underline");

    expect(sous.className).not.toContain("border-b");
    const lieuxMarque = lieux.querySelector("span");
    const codesMarque = codes.querySelector("span");
    expect(lieux).toHaveClass("no-underline", "min-h-11", "text-secondaire");
    expect(lieux).not.toHaveClass("bg-encre");
    expect(lieux).not.toHaveClass("rounded-full");
    expect(lieux).not.toHaveClass("border-b-[2.5px]");
    expect(lieuxMarque).toHaveClass("bg-tuile-lavande", "rounded-icone", "font-bold", "text-encre");
    expect(lieuxMarque).not.toHaveClass("bg-encre");
    expect(lieuxMarque).not.toHaveClass("rounded-full");
    expect(codes).toHaveClass("no-underline");
    expect(codesMarque).toHaveClass("font-normal", "text-texte-discret");
    expect(codesMarque).not.toHaveClass("bg-tuile-lavande");
    expect(codesMarque).not.toHaveClass("bg-encre");
  });

  it("le tableau a une légende et des en-têtes de colonne", () => {
    render(<DataTable legende="Heures" colonnes={[{ titre: "Projet", cellule: (l: { p: string }) => l.p }]} lignes={[{ p: "Semos" }]} cle={(l) => l.p} />);
    expect(screen.getByRole("table", { name: "Heures" })).toBeInTheDocument();
    expect(screen.getByRole("columnheader", { name: "Projet" })).toBeInTheDocument();
  });
});

function Declencheur({ annuler }: { annuler?: () => void }) {
  const toast = useToast();
  return <button onClick={() => toast("Événement déplacé", annuler)}>Déplacer</button>;
}

function Declencheur2() {
  const toast = useToast();
  return <button onClick={() => toast("Enregistré")}>Enregistrer</button>;
}

describe("Retours", () => {
  it("on the same topic, a new toast replaces the one before, « Annuler » included", () => {
    const Two = () => {
      const toast = useToast();
      return (
        <>
          <button onClick={() => toast("Première traitée", () => {}, "mail")}>Une</button>
          <button onClick={() => toast("Seconde traitée", () => {}, "mail")}>Deux</button>
          <button onClick={() => toast("Enregistré", () => {})}>Autre</button>
        </>
      );
    };
    render(<ToastProvider><Two /></ToastProvider>);
    for (const name of ["Autre", "Une", "Deux"]) fireEvent.click(screen.getByText(name));
    expect(screen.queryByText("Première traitée")).toBeNull();
    expect(screen.getByText("Seconde traitée")).toBeInTheDocument();
    expect(screen.getByText("Enregistré")).toBeInTheDocument();
  });

  it("un toast sans action part après 5 s", () => {
    vi.useFakeTimers();
    render(
      <ToastProvider>
        <Declencheur />
      </ToastProvider>,
    );
    fireEvent.click(screen.getByText("Déplacer"));
    expect(screen.getByRole("status")).toHaveTextContent("Événement déplacé");
    act(() => vi.advanceTimersByTime(5100));
    expect(screen.queryByText("Événement déplacé")).toBeNull();
    vi.useRealTimers();
  });

  it("un toast avec « Annuler » part après 8 s, et attend sous la souris", () => {
    vi.useFakeTimers();
    const annuler = vi.fn();
    render(
      <ToastProvider>
        <Declencheur annuler={annuler} />
      </ToastProvider>,
    );
    fireEvent.click(screen.getByText("Déplacer"));
    act(() => vi.advanceTimersByTime(7900));
    const toast = screen.getByText("Événement déplacé").parentElement!;
    fireEvent.pointerEnter(toast, { pointerType: "mouse" });
    act(() => vi.advanceTimersByTime(30000));
    expect(toast).toBeInTheDocument();
    fireEvent.pointerLeave(toast);
    act(() => vi.advanceTimersByTime(8100));
    expect(screen.queryByText("Événement déplacé")).toBeNull();
    fireEvent.click(screen.getByText("Déplacer"));
    fireEvent.click(screen.getByRole("button", { name: "Annuler" }));
    expect(annuler).toHaveBeenCalled();
    expect(screen.queryByText("Événement déplacé")).toBeNull();
    vi.useRealTimers();
  });

  it("l'état vide invite à agir", () => {
    const onClick = vi.fn();
    render(<EmptyState titre="Pas encore de carnet" phrase="Et si tu écrivais le premier ?" action={{ libelle: "Proposer un carnet", onClick }} />);
    fireEvent.click(screen.getByRole("button", { name: "Proposer un carnet" }));
    expect(onClick).toHaveBeenCalled();
  });

  it("un nouveau toast ne relance pas le minuteur des autres", () => {
    vi.useFakeTimers();
    render(
      <ToastProvider>
        <Declencheur />
      </ToastProvider>,
    );
    fireEvent.click(screen.getByText("Déplacer"));
    act(() => vi.advanceTimersByTime(4000));
    fireEvent.click(screen.getByText("Déplacer"));
    act(() => vi.advanceTimersByTime(1200));
    expect(screen.getAllByText("Événement déplacé")).toHaveLength(1);
  });

  it("un toast avec « Annuler » n'est jamais évincé par les suivants", () => {
    render(
      <ToastProvider>
        <Declencheur annuler={() => {}} />
        <Declencheur2 />
      </ToastProvider>,
    );
    fireEvent.click(screen.getByText("Déplacer"));
    for (let i = 0; i < 4; i++) fireEvent.click(screen.getByText("Enregistrer"));
    expect(screen.getByRole("button", { name: "Annuler" })).toBeInTheDocument();
    expect(screen.getAllByText("Enregistré")).toHaveLength(2);
  });

  it("le squelette se dit au lecteur d'écran, ses barres non, et sa zone est occupée", async () => {
    const { container } = render(<Skeleton label="Chargement des carnets" />);
    expect(await screen.findByText("Chargement des carnets")).toBeInTheDocument();
    expect(screen.getByRole("status")).toHaveTextContent("Chargement des carnets");
    expect(container.querySelector('[aria-busy="true"]')).not.toBeNull();
    expect(container.querySelectorAll('i[aria-hidden="true"]')).toHaveLength(3);
  });
});

describe("Boutons d'en-tête et infobulle", () => {
  it("PageHeaderActions met tout bouton à 29 px", () => {
    render(
      <PageHeaderActions>
        <Button>Ajouter</Button>
      </PageHeaderActions>,
    );
    expect(screen.getByRole("button", { name: "Ajouter" }).className).toContain("h-[29px]");
  });

  it("Échap ferme l'infobulle ; le compteur entre dans le nom", () => {
    render(
      <IconButton label="Messages" compteur={{ nombre: 4, libelle: "non lus" }}>
        ✎
      </IconButton>,
    );
    const bouton = screen.getByRole("button", { name: "Messages, 4 non lus" });
    const bulle = screen.getByText("Messages").parentElement!;
    expect(bulle.className).toContain("group-hover:block");
    fireEvent.keyDown(bouton, { key: "Escape" });
    expect(bulle.className).not.toContain("group-hover:block");
  });
});
