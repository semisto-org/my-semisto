# v2 : le calendrier Semisto Experience de l'Academy
# (`GET /api/v1/my/academy/experience`), lu dans `Academio::ExperienceCalendrier`,
# comme l'écran v1 `Academio::ExperienceSlotsController#index`. Chaque volet
# (dates, formateur·rices, convention, répartition, messages) a son écran React.
class AcademyExperienceResource
  include Alba::Resource

  RACINE = "/app/academy/experience".freeze

  root_key :academy_experience

  attribute(:onglets) { |_| AcademyActivitiesResource.onglets }
  attribute(:sous_onglets) { |_| AcademyActivitiesResource.sous_onglets }
  attribute(:volets) { |_| self.class.volets }
  attribute(:annee, &:annee)
  attribute(:annees, &:annees)
  attribute(:types) { |c| c.types.map { |t| { id: t.id, nom: t.name } } }
  attribute(:lieux) { |c| self.class.lieux(c) }
  attribute(:liens) { |_| { types: Academio::LiensReact.types } }
  attribute(:deuxiemes_samedis, &:deuxiemes_samedis?)

  # Le modèle d'une date à ouvrir : le prochain deuxième samedi libre, le lieu
  # d'office, les heures et le type de la dernière date ouverte.
  attribute :modele do |c|
    m = c.modele
    { date: m.date&.iso8601, debut: m.start_time, fin: m.end_time, type_id: m.training_type_id, lieu_id: m.training_location_id }
  end

  attribute :dates do |c|
    c.dates.map do |slot|
      state = slot.state
      {
        id: slot.id, date: slot.date.iso8601, debut: slot.start_time, fin: slot.end_time,
        etat: state.to_s, etat_libelle: I18n.t("academio.experience.states.#{state}"),
        theme: slot.theme.presence, lieu: slot.training_location&.name,
        propositions: slot.assigned? ? 0 : c.propositions[slot.id].to_i,
        session: slot.assigned? && slot.project ? { nom: slot.project.name } : nil,
        date_limite: state.in?(%i[open deadline_passed]) ? slot.proposals_deadline.iso8601 : nil,
        url: "#{RACINE}/#{slot.id}"
      }
    end
  end

  # Les volets de Semisto Experience, comme `academio/experience_slots/_subnav`.
  def self.volets
    [
      [ :dates, RACINE ],
      [ :trainers, "#{RACINE}/trainers" ],
      [ :agreement, "#{RACINE}/convention" ],
      [ :shares, "#{RACINE}/share-rules" ],
      [ :conversations, "#{RACINE}/messages" ]
    ].map { |key, url| { cle: key.to_s, libelle: I18n.t("academio.experience.subnav.#{key}"), url: url } }
  end

  def self.lieux(calendar) = calendar.lieux.map { |l| { id: l.id, nom: l.name } }
end
