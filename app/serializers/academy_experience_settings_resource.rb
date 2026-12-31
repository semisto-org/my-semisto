# v2 : les trois volets de réglage de Semisto Experience dans l'Academy, comme
# les écrans v1 `Academio::ExperienceTrainersController#index`,
# `Academio::ExperienceAgreementsController#show` et
# `Academio::ExperienceShareRulesController#index` : les formateur·rices
# invité·es (`GET /api/v1/my/academy/experience/trainers`), la convention
# versionnée (`…/convention`) et la répartition datée (`…/repartition`). Les
# gestes passent par les routes de la lentille déjà là
# (`/academio/experience_trainers`, `/academio/experience_agreements`,
# `/academio/experience_share_rules`).
module AcademyExperienceSettingsResource
  # Les onglets de l'Academy et les volets d'Experience, communs aux trois pages.
  module Panes
    def self.included(base)
      base.attribute(:tabs) { |_| AcademyActivitiesResource.tabs }
      base.attribute(:subtabs) { |_| AcademyActivitiesResource.subtabs }
      base.attribute(:panes) { |_| AcademyExperienceResource.panes }
    end
  end

  def self.membership(state)
    { key: state.to_s, label: I18n.t("academio.experience.trainers.#{state == :none ? 'not_member' : state}") }
  end

  def self.day(time) = time&.in_time_zone&.to_date&.iso8601

  # `links` : l'URL publique de chaque formateur·rice (id => url), calculée par
  # le contrôleur qui connaît l'hôte de la requête.
  Trainers = Struct.new(:trainers, :candidates, :links, :public_link)
  AgreementDocument = Struct.new(:in_force, :versions)
  Breakdown = Struct.new(:in_force, :rules, :projects)

  class TrainersResource
    include Alba::Resource
    include Panes

    root_key :academy_experience_trainers

    attribute :trainers do |p|
      p.trainers.map do |t|
        live = t.experience_proposals.count { |x| x.status.in?(%w[submitted selected]) }
        {
          id: t.id, name: t.name, email: t.email.presence,
          membership: AcademyExperienceSettingsResource.membership(t.membership_state),
          proposals: live,
          proposals_label: live.positive? ? I18n.t("academio.experience.proposals.count", count: live) : nil,
          invitation_sent_on: AcademyExperienceSettingsResource.day(t.invitation_sent_at),
          link: p.links[t.id]
        }
      end
    end

    attribute(:candidates) { |p| p.candidates.map { |c| { id: c.id, name: c.display_name } } }
    # La page publique à diffuser (2026-12-22) : on y demande son lien personnel.
    attribute(:public_link) { |p| p.public_link }
  end

  class AgreementResource
    include Alba::Resource
    include Panes

    root_key :academy_experience_agreement

    attribute :in_force do |p|
      a = p.in_force
      a && { version: a.version, since: AcademyExperienceSettingsResource.day(a.created_at), body_html: RichHtml.sanitized_html(a.body) } # durcissement : HTML passé au crible
    end

    attribute :versions do |p|
      p.versions.map { |v| { version: v.version, date: AcademyExperienceSettingsResource.day(v.created_at), by: v.published_by&.display_name } }
    end
  end

  class BreakdownResource
    include Alba::Resource
    include Panes

    root_key :academy_experience_breakdown

    attribute :in_force do |p|
      r = p.in_force
      r && { label: r.label, since: r.effective_from.iso8601, pot: r.pot_project&.name || I18n.t("experience_statement.no_pot") }
    end

    # Le formulaire, comme en v1 : aujourd'hui, 70 / 20 / 10, le pot en vigueur.
    attribute :template do |p|
      { since: Date.current.iso8601, trainer: 70, pole: 20, project: 10, pot_id: p.in_force&.pot_project_id }
    end

    attribute(:projects) { |p| p.projects.map { |x| { id: x.id, name: x.name } } }
    attribute(:without_pot) { |_| I18n.t("experience_statement.no_pot") }

    attribute :history do |p|
      p.rules.map { |r| { id: r.id, label: r.label, since: r.effective_from.iso8601, pot: r.pot_project&.name } }
    end
  end
end
