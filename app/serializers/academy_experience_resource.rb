# v2 : le calendrier Semisto Experience de l'Academy
# (`GET /api/v1/my/academy/experience`), lu dans `Academio::ExperienceCalendrier`,
# comme l'écran v1 `Academio::ExperienceSlotsController#index`. Le volet qui
# n'a pas encore son écran React (messages) mène à la v1.
class AcademyExperienceResource
  include Alba::Resource

  CHEMINS = Rails.application.routes.url_helpers
  RACINE = "/app/academy/experience".freeze

  root_key :academy_experience

  attribute(:onglets) { |_| AcademyActivitiesResource.onglets }
  attribute(:sous_onglets) { |_| AcademyActivitiesResource.sous_onglets }
  attribute(:volets) { |_| self.class.volets }
  attribute(:annee, &:annee)
  attribute(:annees, &:annees)
  attribute(:types) { |c| c.types.map { |t| { id: t.id, nom: t.name } } }
  attribute(:lieux) { |c| self.class.lieux(c) }
  attribute(:liens) { |_| { types: CHEMINS.academio_types_path } }
  attribute(:deuxiemes_samedis, &:deuxiemes_samedis?)

  # Le modèle d'une date à ouvrir : le prochain deuxième samedi libre, le lieu
  # d'office, les heures et le type de la dernière date ouverte.
  attribute :modele do |c|
    m = c.modele
    { date: m.date&.iso8601, debut: m.start_time, fin: m.end_time, type_id: m.training_type_id, lieu_id: m.training_location_id }
  end

  attribute :dates do |c|
    c.dates.map do |slot|
      etat = slot.state
      {
        id: slot.id, date: slot.date.iso8601, debut: slot.start_time, fin: slot.end_time,
        etat: etat.to_s, etat_libelle: I18n.t("academio.experience.states.#{etat}"),
        theme: slot.theme.presence, lieu: slot.training_location&.name,
        propositions: slot.assigned? ? 0 : c.propositions[slot.id].to_i,
        session: slot.assigned? && slot.project ? { nom: slot.project.name } : nil,
        date_limite: etat.in?(%i[open deadline_passed]) ? slot.proposals_deadline.iso8601 : nil,
        url: "#{RACINE}/#{slot.id}"
      }
    end
  end

  # Les volets de Semisto Experience, comme `academio/experience_slots/_subnav`.
  def self.volets
    [
      [ :dates, RACINE ],
      [ :trainers, "#{RACINE}/formateurs" ],
      [ :agreement, "#{RACINE}/convention" ],
      [ :shares, "#{RACINE}/repartition" ],
      [ :conversations, CHEMINS.academio_experience_conversations_path ]
    ].map { |cle, url| { cle: cle.to_s, libelle: I18n.t("academio.experience.subnav.#{cle}"), url: url } }
  end

  def self.lieux(calendrier) = calendrier.lieux.map { |l| { id: l.id, nom: l.name } }
end
