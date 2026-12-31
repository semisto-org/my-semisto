# v2 : le catalogue des types d'activité de l'Academy
# (`GET /api/v1/my/academy/types`), la liste de l'écran v1 `/academio/types`
# avec ce que montre la maquette du catalogue : le prix de base (le premier
# tarif du gabarit) et son acompte, le nombre d'étapes du workflow et les
# sessions à venir.
class AcademyTypesResource
  include Alba::Resource

  root_key :academy_types

  attribute(:tabs) { |_| AcademyActivitiesResource.tabs }
  attribute(:subtabs) { |_| AcademyActivitiesResource.subtabs }
  attribute(:actions) { |_| { add_type: "/app/academy/types/new" } }

  attribute :types do |c|
    c.types.map do |type|
      self.class.row(type, upcoming: c.upcoming[type.id].to_i, steps: c.steps[type.id].to_i)
    end
  end

  def self.row(type, upcoming:, steps:)
    base = type.default_categories.first
    {
      id: type.id,
      name: type.name,
      color: type.color,
      name_color: name_color(type.color),
      # Des descriptions importées de l'ancienne app contiennent du HTML (v1 : strip_tags).
      description: ActionController::Base.helpers.strip_tags(type.description.to_s).squish,
      digest: digest(type),
      base_price: base && { label: base[:label].to_s, price_cents: base[:price_cents], deposit_cents: base[:deposit_cents] },
      steps: steps,
      upcoming: upcoming,
      url: "/app/academy/types/#{type.id}",
      url_workflow: "/app/academy/types/#{type.id}/workflow",
      activity_url: page(type.id)
    }
  end

  # La page d'une activité du catalogue (v1 `/academio/activities/:id`) : ses sessions.
  def self.page(id) = "/app/academy/types/#{id}/sessions"

  def self.name_color(hex) = AcademioHelper::TRAINING_COLOR_NAMES.fetch(hex.to_s.upcase, hex)

  # Le résumé du gabarit, celui de la liste v1 (`academio_type_template_summary`).
  def self.digest(type)
    counts = { categories: type.default_categories.size, packs: type.default_packs.size, trainers: type.hub_trainer_ids.size }
    parts = AcademioHelper::TYPE_TEMPLATE_PARTS.filter_map do |key|
      I18n.t("academio.types.template.#{key}", count: counts[key]) if counts[key].positive?
    end
    parts.any? ? parts.join(" · ") : I18n.t("academio.types.template.empty")
  end
end
