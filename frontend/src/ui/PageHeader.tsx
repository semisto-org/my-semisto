import type { ReactNode, Ref } from "react";
import { PageHeaderActions } from "./Button";
import { Breadcrumb } from "./Navigation";

// L'en-tête d'une page (DESIGN.md, « Layout ») : fil d'Ariane, h1 à gauche et
// sa phrase, barre d'actions de 29 px à droite, qui passe dessous quand la place
// manque. La page qui le porte est une colonne `max-w-page`, sans marge à elle :
// le Shell pose déjà celles du rail et du haut.
type Props = {
  title: ReactNode;
  titleRef?: Ref<HTMLHeadingElement>;
  breadcrumb?: { libelle: string; to?: string }[];
  lead?: ReactNode;
  // Une ligne discrète sous la phrase : des comptes, une date.
  meta?: ReactNode;
  actions?: ReactNode;
  testId?: string;
};

export function PageHeader({ title, titleRef, breadcrumb = [], lead, meta, actions, testId }: Props) {
  return (
    <header className="flex min-w-0 flex-col" data-testid={testId}>
      <Breadcrumb items={breadcrumb} />
      <div className="flex min-w-0 flex-wrap items-center justify-between gap-x-6 gap-y-3">
        <h1
          ref={titleRef}
          tabIndex={-1}
          className="m-0 min-w-0 text-h1-mobile font-black leading-[1.1] text-encre [overflow-wrap:anywhere] focus:outline-none md:text-h1 md:leading-[1.08] md:tracking-[-.02em]"
        >
          {title}
        </h1>
        {actions && <PageHeaderActions>{actions}</PageHeaderActions>}
      </div>
      {lead && <p className="m-0 mt-2 max-w-[88ch] text-pretty text-corps text-encre-douce">{lead}</p>}
      {meta && <p className="m-0 mt-2 text-secondaire text-texte-discret">{meta}</p>}
    </header>
  );
}
