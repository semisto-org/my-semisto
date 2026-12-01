# Administratio — les PIÈCES DU TRIMESTRE de la page TVA (2026-10-21) : ce qui
# manque sur chaque pièce, et quelle cellule le porte.
module AdministratioTvaHelper
  # L'encre des intitulés de section de la page TVA (une seule définition pour
  # la vue et ses partials re-rendus par l'édition en ligne).
  def tva_accent = "#234766"

  # Le manque → la cellule à corriger (cerclée de rouge ou d'ocre dans la rangée).
  TVA_CHAMP_DU_MANQUE = {
    undated: %w[invoice_date date], planned: %w[status], draft: %w[status],
    reverse_charge: %w[eu_vat_rate], supplier_vat_number: %w[vat_number],
    client_vat_number: %w[vat_number], zero_rate: %w[vat_rate legal_rubric]
  }.freeze

  # Le repère de tête de rangée : une coche verte quand rien ne manque, sinon un
  # point rouge (bloque la déclaration) ou ocre (à vérifier) avec le nombre de
  # manques ; la liste est dans l'infobulle, et chaque manque cercle sa cellule.
  def tva_repere(issues)
    if issues.empty?
      return tag.span(dash_icon("check", size: 14), class: "inline-flex text-lichen-600",
                      title: t("administratio.tva.pieces.ok"), data: { testid: "tva-piece-ok" })
    end
    bloque = issues.any? { |i| i[:level] == :bloque }
    libelles = issues.map { |i| t("administratio.tva.pieces.manques.#{i[:key]}") }
    tag.span(class: "inline-flex h-5 min-w-5 items-center justify-center rounded-full px-1 text-xs font-bold tabular-nums " +
                    (bloque ? "bg-danger-500 text-white" : "bg-humus-300 text-humus-700"),
             title: libelles.join(" · "), data: { testid: "tva-repere", niveau: (bloque ? :bloque : :a_verifier) }) do
      safe_join([ issues.size.to_s, tag.span(libelles.join(", "), class: "sr-only") ])
    end
  end

  # Le texte d'une cellule vide qui porte un manque (« Manquant », « Sans date »).
  def tva_vide(issues, field, vide)
    issue = issues.find { |i| TVA_CHAMP_DU_MANQUE.fetch(i[:key], []).include?(field) }
    return vide unless issue
    tag.span(t("administratio.tva.pieces.vide_manque.#{field}", default: t("administratio.tva.pieces.vide_manque.defaut")),
             class: "font-sans text-xs font-medium #{issue[:level] == :bloque ? "text-danger-700" : "text-humus-700"}")
  end

  # La classe à ajouter à une cellule dont le champ porte un manque.
  def tva_cellule_alerte(issues, field)
    issue = issues.find { |i| TVA_CHAMP_DU_MANQUE.fetch(i[:key], []).include?(field) }
    return "" unless issue
    issue[:level] == :bloque ? " bg-danger-50 ring-1 ring-inset ring-danger-500/30" : " bg-humus-50 ring-1 ring-inset ring-humus-300/70"
  end

  # Les contacts proposés pour la contrepartie : les organisations du hub et les
  # personnes déjà fournisseur ou client d'une pièce (pas tout l'annuaire Academy).
  def tva_contacts_proposes(hub)
    ids = hub.expenses.where.not(supplier_contact_id: nil).distinct.pluck(:supplier_contact_id) +
          hub.revenues.where.not(contact_id: nil).distinct.pluck(:contact_id)
    hub.contacts.where(kind: "organisation").or(hub.contacts.where(id: ids.uniq))
       .map(&:display_name).compact_blank.uniq.sort_by { |n| I18n.transliterate(n).downcase }
  end

  # Options du taux à autoliquider : vide = « à vérifier », puis les taux du hub.
  def tva_options_autoliquidation(hub)
    [ [ t("administratio.tva.pieces.autoliquidation_vide"), "" ] ] + hub.vat_rates.map { |r| [ "#{r} %", r ] }
  end
end
