# v2 : le catalogue des types d'activité de l'Academy
# (`GET /api/v1/my/academy/types`), la liste de l'écran v1 `/academio/types`
# avec ce que montre la maquette du catalogue : le prix de base (le premier
# tarif du gabarit) et son acompte, le nombre d'étapes du workflow et les
# sessions à venir.
class AcademyTypesResource
  include Alba::Resource

  root_key :academy_types

  attribute(:onglets) { |_| AcademyActivitiesResource.onglets }
  attribute(:sous_onglets) { |_| AcademyActivitiesResource.sous_onglets }
  attribute(:actions) { |_| { ajouter_type: "/app/academy/types/new" } }

  attribute :types do |c|
    c.types.map do |type|
      self.class.ligne(type, a_venir: c.a_venir[type.id].to_i, etapes: c.etapes[type.id].to_i)
    end
  end

  def self.ligne(type, a_venir:, etapes:)
    base = type.default_categories.first
    {
      id: type.id,
      nom: type.name,
      couleur: type.color,
      couleur_nom: couleur_nom(type.color),
      # Des descriptions importées de l'ancienne app contiennent du HTML (v1 : strip_tags).
      description: ActionController::Base.helpers.strip_tags(type.description.to_s).squish,
      resume: resume(type),
      prix_base: base && { libelle: base[:label].to_s, prix_cents: base[:price_cents], acompte_cents: base[:deposit_cents] },
      etapes: etapes,
      a_venir: a_venir,
      url: "/app/academy/types/#{type.id}",
      url_workflow: "/app/academy/types/#{type.id}/workflow",
      url_activite: page(type.id)
    }
  end

  # La page d'une activité du catalogue (v1 `/academio/activities/:id`) : ses sessions.
  def self.page(id) = "/app/academy/types/#{id}/sessions"

  def self.couleur_nom(hex) = AcademioHelper::TRAINING_COLOR_NAMES.fetch(hex.to_s.upcase, hex)

  # Le résumé du gabarit, celui de la liste v1 (`academio_type_template_summary`).
  def self.resume(type)
    counts = { categories: type.default_categories.size, packs: type.default_packs.size, trainers: type.trainer_ids_du_hub.size }
    parts = AcademioHelper::TYPE_TEMPLATE_PARTS.filter_map do |cle|
      I18n.t("academio.types.template.#{cle}", count: counts[cle]) if counts[cle].positive?
    end
    parts.any? ? parts.join(" · ") : I18n.t("academio.types.template.empty")
  end
end
