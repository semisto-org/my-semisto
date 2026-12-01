# Phase 7 — présentation des tableurs Planto : rendu lisible d'une valeur de
# cellule selon le type de colonne + libellés FR (i18n) des valeurs de vocabulaire.
module PlantoHelper
  EMPTY = "—".freeze

  # L'accent vert de Planto, sorti des vues (ratchet « aucune couleur en dur
  # dans une vue de plus qu'hier ») — les vues existantes migreront ici au fil
  # des passes.
  ACCENT = "#3d7d42".freeze

  def planto_accent = ACCENT

  # Libellé FR d'un champ de fiche, où qu'il soit défini : critères de
  # conception (planto.fields), colonnes communes, sinon le nom humanisé.
  def planto_field_label(field) = Plant::Knowledge.field_label(field)

  # Le chemin de la fiche d'un objet du catalogue (cible polymorphe d'un Event).
  def planto_target_path(target)
    case target
    when Plant::Species then planto_species_path(target)
    when Plant::Genus   then planto_genera_path(target)
    when Plant::Variety then planto_variety_path(target)
    end
  end

  # Affichage en LECTURE d'une cellule (valeur formatée par type).
  def planto_cell_display(record, column)
    case column[:type]
    when :assoc
      column[:display].call(record).presence || EMPTY
    when :boolean
      record.public_send(column[:key]) ? tag.span("oui", class: "font-medium text-feuille-600") : tag.span(EMPTY, class: "text-loam-300")
    when :rating
      planto_rating(record.public_send(column[:key]))
    when :select
      val = record.public_send(column[:key])
      val.present? ? planto_value_label(column[:scope], val) : EMPTY
    else
      val = record.public_send(column[:key]).to_s
      val.present? ? truncate(val, length: column[:type] == :textarea ? 60 : 40) : EMPTY
    end
  end

  # Note gustative / comestibilité en pastilles (●●●○○).
  def planto_rating(n)
    return tag.span(EMPTY, class: "text-loam-300") if n.blank?
    n = n.to_i
    tag.span(class: "inline-flex items-center gap-0.5", title: "#{n}/5") do
      safe_join(1.upto(5).map { |i|
        tag.span("", class: "inline-block h-2 w-2 rounded-full #{i <= n ? 'bg-humus-400' : 'bg-loam-200'}")
      })
    end
  end

  # Libellé FR d'une valeur de vocabulaire (fallback = humanize).
  def planto_value_label(scope, value)
    t("planto.values.#{scope}.#{value}", default: value.to_s.humanize)
  end

  # Libellé FR d'une colonne (en-tête).
  def planto_column_label(resource_key, column)
    t("planto.columns.#{resource_key}.#{column[:key]}",
      default: t("planto.columns.common.#{column[:key]}", default: column[:key].to_s.humanize))
  end

  # Lien de tri d'en-tête : bascule asc/desc en conservant les filtres.
  def planto_sort_link(resource_key, column, label)
    return label unless column[:sort]
    current = params[:sort] == column[:sort].to_s
    next_dir = (current && params[:dir] != "desc") ? "desc" : "asc"
    arrow = current ? (params[:dir] == "desc" ? "▾" : "▴") : ""
    link_to grid_index_path(safe_filter_params.merge(sort: column[:sort], dir: next_dir)),
            class: "inline-flex items-center gap-1 hover:text-brand-700" do
      safe_join([ label, tag.span(arrow, class: "text-brand-500") ])
    end
  end
end
